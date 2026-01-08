import 'dart:async';
import 'dart:math';
import 'package:flutter/services.dart';
import '../models/step_features.dart';
import '../models/processed_sample.dart';
import '../models/baseline_data.dart';
import '../models/cue_event.dart';
import '../models/step_event.dart';
import '../models/trust_status.dart';
import '../models/haptic_settings.dart';

/// Configuration for cue engine parameters.
class CueEngineConfig {
  /// Minimum gap between cues (seconds)
  /// Default: 40.0 (coaching-friendly cooldown)
  final double minCueGapSeconds;
  
  /// Post-cue monitoring window (seconds)
  /// Watch for improvement after a cue
  /// Default: 45.0
  final double postCueMonitoringSeconds;
  
  /// Maximum cues per 10 minutes
  /// Default: 6 (prevents nagging)
  final int maxCuesPer10Minutes;
  
  /// Window for checking step intervals (seconds)
  /// Default: 10.0
  final double intervalCheckWindowSeconds;
  
  /// Minimum step interval (seconds) - intervals below this are considered wild
  /// Default: 0.25
  final double minPlausibleIntervalSeconds;
  
  /// Maximum step interval (seconds) - intervals above this are considered wild
  /// Default: 2.0 (more lenient for variable walking)
  final double maxPlausibleIntervalSeconds;
  
  /// Maximum gyro magnitude threshold (rad/s) - above this is considered chaotic
  /// Default: 5.0 (tune based on testing)
  final double maxGyroMagnitudeThreshold;
  
  /// Minimum cadence for plausible step detection (steps per minute)
  /// Default: 40.0
  final double minPlausibleCadenceSpm;
  
  /// Maximum cadence for plausible step detection (steps per minute)
  /// Default: 250.0
  final double maxPlausibleCadenceSpm;
  
  /// Impact persistence: require issue true for at least N of last M steps
  /// Default: 8 of last 12
  final int impactPersistenceRequired;
  final int impactPersistenceWindow;
  
  /// Steadiness persistence: require issue true for at least N seconds OR N of last M steps
  /// Default: 10 seconds OR 10 of last 15 steps
  final double steadinessPersistenceSeconds;
  final int steadinessPersistenceRequired;
  final int steadinessPersistenceWindow;
  
  /// Impact threshold multiplier
  /// impact_issue = impact_med > impact_base * multiplier
  /// Default: 1.25
  final double impactThresholdMultiplier;
  
  /// Steadiness threshold multiplier
  /// steady_issue = steadiness > steadiness_base * multiplier
  /// Default: 1.30
  final double steadinessThresholdMultiplier;
  
  const CueEngineConfig({
    this.minCueGapSeconds = 40.0,
    this.postCueMonitoringSeconds = 45.0,
    this.maxCuesPer10Minutes = 6,
    this.intervalCheckWindowSeconds = 10.0,
    this.minPlausibleIntervalSeconds = 0.25,
    this.maxPlausibleIntervalSeconds = 2.0,
    this.maxGyroMagnitudeThreshold = 5.0,
    this.minPlausibleCadenceSpm = 40.0,
    this.maxPlausibleCadenceSpm = 250.0,
    this.impactPersistenceRequired = 8,
    this.impactPersistenceWindow = 12,
    this.steadinessPersistenceSeconds = 10.0,
    this.steadinessPersistenceRequired = 10,
    this.steadinessPersistenceWindow = 15,
    this.impactThresholdMultiplier = 1.25,
    this.steadinessThresholdMultiplier = 1.30,
  });
}

/// Cue engine that decides when to provide haptic feedback based on step analysis.
/// 
/// Features:
/// - Confidence gate: checks signal quality before cuing
/// - Persistence: requires sustained issues before cuing
/// - Cooldown: prevents annoying users with too frequent cues
/// - Priority: Impact cues take priority over steadiness cues
class CueEngine {
  final CueEngineConfig config;
  
  /// Haptic settings
  HapticSettings _hapticSettings = HapticSettings();
  
  /// Baseline data for comparison
  BaselineData? _baseline;
  
  /// Last cue timestamp (monotonic, microseconds)
  int _lastCueTime = 0;
  
  /// Last cue type (for priority handling)
  CueType? _lastCueType;
  
  /// Post-cue monitoring: track improvement after last cue
  int? _lastCueTimestamp;
  CueType? _lastCueTypeForMonitoring;
  double? _preCueImpactMed;
  double? _preCueSteadiness;
  
  /// Cue history for rate limiting (last 10 minutes)
  final List<int> _cueTimestamps = [];
  
  /// History of step features for persistence checking
  final List<StepFeatures> _stepHistory = [];
  
  /// History of step intervals for confidence checking
  final List<double> _intervalHistory = [];
  
  /// History of gyro magnitudes for confidence checking
  final List<double> _gyroHistory = [];
  
  /// Timestamps for steadiness issue tracking
  final List<int> _steadinessIssueTimestamps = [];
  
  /// Output stream controller for cue events
  final StreamController<CueEvent> _cueController = StreamController<CueEvent>.broadcast();
  
  /// Trust status stream controller
  final StreamController<TrustStatus> _trustController = StreamController<TrustStatus>.broadcast();
  
  /// Public stream of cue events
  Stream<CueEvent> get stream => _cueController.stream;
  
  /// Public stream of trust status updates
  Stream<TrustStatus> get trustStream => _trustController.stream;
  
  /// Current trust status
  final TrustStatus _trustStatus = TrustStatus();
  
  /// Reusable CueEvent for output
  final CueEvent _outputCue = CueEvent();
  
  /// Creates a cue engine with the specified configuration.
  CueEngine({CueEngineConfig? config})
      : config = config ?? const CueEngineConfig();
  
  /// Sets the baseline data for comparison.
  void setBaseline(BaselineData baseline) {
    _baseline = baseline;
  }
  
  /// Sets haptic settings.
  void setHapticSettings(HapticSettings settings) {
    _hapticSettings = settings;
  }
  
  /// Gets current haptic settings.
  HapticSettings getHapticSettings() {
    return _hapticSettings.copy();
  }
  
  /// Marks that user has seen teaching overlay for a cue type.
  void markTeachingSeen(CueType type) {
    if (type == CueType.impact) {
      _hapticSettings.hasSeenImpactTeaching = true;
    } else {
      _hapticSettings.hasSeenSteadyTeaching = true;
    }
  }
  
  /// Checks if user needs to see teaching overlay for a cue type.
  bool needsTeaching(CueType type) {
    if (type == CueType.impact) {
      return !_hapticSettings.hasSeenImpactTeaching;
    } else {
      return !_hapticSettings.hasSeenSteadyTeaching;
    }
  }
  
  /// Processes step features and decides if a cue should be triggered.
  /// 
  /// Also needs access to processed samples for gyro magnitude and step events for intervals.
  /// [isCalibrationActive] - If false, don't cue (still in calibration phase)
  /// Returns true if a cue was triggered, false otherwise.
  Future<bool> process(
    StepFeatures features,
    ProcessedSample? latestProcessedSample,
    StepEvent? latestStepEvent, {
    bool isCalibrationActive = true,
  }) async {
    // ALWAYS update history first, even if we return early
    // This ensures confidence calculation has data
    _updateHistory(features, latestProcessedSample, latestStepEvent);
    
    // Phase 2: Don't cue during calibration
    if (!isCalibrationActive) {
      _updateTrustStatus(features, latestProcessedSample);
      return false;
    }
    
    // Need baseline to make decisions
    if (_baseline == null || !_baseline!.isValid) {
      _updateTrustStatus(features, latestProcessedSample);
      return false;
    }
    
    // Update trust status (must happen before confidence check)
    _updateTrustStatus(features, latestProcessedSample);
    
    // Check trust level - don't cue if trust is too low
    if (!_trustStatus.isCoachingActive) {
      // Trust too low - don't cue
      return false;
    }
    
    // Check confidence gate (additional check)
    if (!_checkConfidence()) {
      // Low confidence - don't cue but still record metrics
      return false;
    }
    
    // Check cooldown
    if (!_checkCooldown(features.tStep)) {
      return false;
    }
    
    // Check rate limiting (max 6 cues per 10 minutes)
    if (!_checkRateLimit(features.tStep)) {
      return false;
    }
    
    // Check if we're in post-cue monitoring window (don't buzz if monitoring improvement)
    if (_isInPostCueMonitoring(features.tStep)) {
      return false;
    }
    
    // Check for issues with persistence
    final impactIssue = _checkImpactIssue(features);
    final steadinessIssue = _checkSteadinessIssue(features);
    
    // Priority: Impact first (comfort/safety)
    if (impactIssue && _checkImpactPersistence()) {
      return await _triggerCue(CueType.impact, features.tStep, 'High impact detected', features);
    }
    
    // Then steadiness (after cooldown if impact was just cued)
    if (steadinessIssue && _checkSteadinessPersistence(features.tStep)) {
      // Check if we just cued impact - need additional cooldown
      if (_lastCueType == CueType.impact) {
        final timeSinceLastCue = (features.tStep - _lastCueTime) / 1000000.0;
        if (timeSinceLastCue < config.minCueGapSeconds) {
          return false;
        }
      }
      return await _triggerCue(CueType.steadiness, features.tStep, 'Bad steadiness detected', features);
    }
    
    return false;
  }
  
  /// Updates history buffers.
  void _updateHistory(
    StepFeatures features,
    ProcessedSample? processedSample,
    StepEvent? stepEvent,
  ) {
    // Add to step history
    _stepHistory.add(features.copy());
    
    // Keep only recent history (last 20 steps for persistence)
    if (_stepHistory.length > 20) {
      _stepHistory.removeAt(0);
    }
    
    // Add interval if available
    if (stepEvent?.dt != null) {
      final dtSeconds = stepEvent!.dt! / 1000000.0;
      _intervalHistory.add(dtSeconds);
      
      // Keep last 10 seconds worth (roughly 50-100 intervals at 50-100 Hz)
      final maxIntervals = (config.intervalCheckWindowSeconds * 2).round();
      if (_intervalHistory.length > maxIntervals) {
        _intervalHistory.removeAt(0);
      }
    }
    
    // Add gyro magnitude if available
    if (processedSample != null) {
      _gyroHistory.add(processedSample.gyrMag);
      
      // Keep last 10 seconds worth
      final maxGyroSamples = (config.intervalCheckWindowSeconds * 100).round();
      if (_gyroHistory.length > maxGyroSamples) {
        _gyroHistory.removeAt(0);
      }
    }
  }
  
  /// Updates trust status based on current signal quality.
  void _updateTrustStatus(StepFeatures features, ProcessedSample? processedSample) {
    // Start with high trust
    double trustScore = 1.0;
    bool phoneStable = true;
    bool stepDetectionReliable = true;
    bool signalQualityGood = true;
    String reason = '';
    
    // Check phone placement stability (gyro magnitude)
    // More lenient: if we're detecting steps reliably, allow more movement
    final hasReliableSteps = _stepHistory.length >= 5 && 
                             features.cadenceSpm != null &&
                             features.cadenceSpm! >= config.minPlausibleCadenceSpm &&
                             features.cadenceSpm! <= config.maxPlausibleCadenceSpm;
    
    if (processedSample != null && _gyroHistory.isNotEmpty) {
      final avgGyro = _gyroHistory.reduce((a, b) => a + b) / _gyroHistory.length;
      final variance = _gyroHistory
          .map((g) => (g - avgGyro) * (g - avgGyro))
          .reduce((a, b) => a + b) / _gyroHistory.length;
      final stdGyro = sqrt(variance);
      
      // More lenient thresholds if we have reliable step detection
      final bouncingThreshold = hasReliableSteps ? 5.0 : 3.0; // Higher threshold if steps are reliable
      final chaoticThreshold = hasReliableSteps ? 1.8 : 1.2; // Higher variance allowed if steps are reliable
      final currentGyroThreshold = hasReliableSteps ? 12.0 : 8.0; // Higher current gyro allowed
      
      // Phone is bouncing if:
      // 1. Average gyro is very high (> 5 rad/s if steps reliable, > 3 otherwise)
      // 2. High variance (std/mean > 1.8 if steps reliable, > 1.2 otherwise)
      // 3. Current gyro is extremely high (> 12 rad/s if steps reliable, > 8 otherwise)
      if (avgGyro > bouncingThreshold || 
          (avgGyro > 0.5 && stdGyro / avgGyro > chaoticThreshold) || 
          processedSample.gyrMag > currentGyroThreshold) {
        phoneStable = false;
        trustScore *= 0.3; // Severe penalty for bouncing phone
        reason = 'Phone is bouncing in pocket/bag';
      } else if (avgGyro > 2.5 || processedSample.gyrMag > 7.0) {
        // Moderate movement - still stable but warn
        phoneStable = true;
        trustScore *= 0.8; // Minor penalty
        if (reason.isEmpty && !hasReliableSteps) {
          reason = 'Phone movement detected';
        }
      } else {
        // Normal movement - phone is stable
        phoneStable = true;
      }
    }
    
    // Check step detection reliability
    if (_stepHistory.length >= 5) {
      // Check if step intervals are too wild
      if (_intervalHistory.length >= 5) {
        final wildIntervals = _intervalHistory.where((dt) =>
          dt < config.minPlausibleIntervalSeconds ||
          dt > config.maxPlausibleIntervalSeconds
        ).length;
        
        final wildRatio = wildIntervals / _intervalHistory.length;
        if (wildRatio > 0.4) {
          stepDetectionReliable = false;
          trustScore *= 0.4; // Severe penalty for unreliable detection
          if (reason.isEmpty) reason = 'Step detection unreliable';
        } else if (wildRatio > 0.25) {
          stepDetectionReliable = true; // Still reliable but getting worse
          trustScore *= 0.8; // Minor penalty
          if (reason.isEmpty) reason = 'Step intervals inconsistent';
        }
      }
      
      // Check if cadence is plausible
      if (features.cadenceSpm != null) {
        if (features.cadenceSpm! < config.minPlausibleCadenceSpm || 
            features.cadenceSpm! > config.maxPlausibleCadenceSpm) {
          stepDetectionReliable = false;
          trustScore *= 0.3; // Severe penalty
          if (reason.isEmpty) reason = 'Cadence out of range';
        }
      }
    }
    
    // Simplified: If we're detecting steps, signal quality is good
    // Only check for obvious problems (phone bouncing, no steps)
    final hasSteps = _stepHistory.length >= 3;
    final hasReasonableCadence = features.cadenceSpm != null && 
                                  features.cadenceSpm! >= config.minPlausibleCadenceSpm &&
                                  features.cadenceSpm! <= config.maxPlausibleCadenceSpm;
    
    // If we have steps with reasonable cadence, signal is definitely good
    if (hasSteps && hasReasonableCadence) {
      signalQualityGood = true;
      // Boost trust - we're clearly detecting steps
      trustScore *= 1.2;
    } else if (hasSteps) {
      // We have steps but cadence might be unusual - still good signal
      signalQualityGood = true;
      trustScore *= 1.1;
    } else {
      // No steps yet - signal quality is unknown, but don't block coaching
      signalQualityGood = true; // Assume good until proven otherwise
    }
    
    // Determine trust level
    TrustLevel level;
    String message;
    
    // Simplified: Only pause coaching for obvious problems (phone bouncing, no step detection)
    // If we have steps being detected, allow coaching even with some phone movement
    final hasGoodStepData = hasSteps && hasReasonableCadence;
    
    // If we have reliable step detection, be more lenient with phone stability
    // Allow coaching even if phone has moderate movement, as long as steps are being detected
    final allowCoachingWithMovement = hasGoodStepData && stepDetectionReliable;
    
    if (trustScore >= 0.8 && phoneStable && stepDetectionReliable && signalQualityGood) {
      level = TrustLevel.high;
      message = 'Coaching active';
    } else if (hasGoodStepData && stepDetectionReliable) {
      // If we have good step data, allow coaching even with some phone movement
      // Only require phoneStable if movement is extreme
      if (phoneStable || allowCoachingWithMovement) {
        level = TrustLevel.medium;
        message = 'Coaching active';
        // Boost trust score to reflect that we have good data
        trustScore = trustScore.clamp(0.6, 1.0);
      } else {
        // Phone is bouncing too much even with good step data
        level = TrustLevel.low;
        message = _getPauseReason(phoneStable, stepDetectionReliable, signalQualityGood);
        if (message.isEmpty) message = 'Coaching paused — phone bouncing';
      }
    } else if (trustScore >= 0.6 && phoneStable && stepDetectionReliable) {
      level = TrustLevel.medium;
      message = 'Coaching active (monitoring quality)';
    } else if (trustScore >= 0.4 || allowCoachingWithMovement) {
      // Allow coaching if we have good step data, even with lower trust score
      if (allowCoachingWithMovement) {
        level = TrustLevel.medium;
        message = 'Coaching active (monitoring quality)';
        trustScore = trustScore.clamp(0.5, 1.0);
      } else {
        level = TrustLevel.low;
        message = _getPauseReason(phoneStable, stepDetectionReliable, signalQualityGood);
        if (message.isEmpty) message = 'Coaching paused — quality too low';
      }
    } else {
      level = TrustLevel.veryLow;
      message = _getPauseReason(phoneStable, stepDetectionReliable, signalQualityGood);
      if (message.isEmpty) message = 'Coaching disabled — unreliable data';
    }
    
    // Update trust status
    _trustStatus.level = level;
    _trustStatus.score = trustScore;
    _trustStatus.message = message;
    _trustStatus.reason = reason;
    _trustStatus.isPhoneStable = phoneStable;
    _trustStatus.isStepDetectionReliable = stepDetectionReliable;
    _trustStatus.isSignalQualityGood = signalQualityGood;
    
    // Emit trust status update
    _trustController.add(_trustStatus.copy());
  }
  
  /// Gets a user-friendly reason for why coaching is paused.
  String _getPauseReason(bool phoneStable, bool stepDetectionReliable, bool signalQualityGood) {
    if (!phoneStable) {
      return 'Phone is bouncing — secure it in your pocket';
    }
    
    if (!stepDetectionReliable) {
      return 'Step detection unreliable — try a tighter pocket';
    }
    
    if (!signalQualityGood) {
      return 'Signal quality too low — check phone placement';
    }
    
    return '';
  }
  
  /// Gets current trust status.
  TrustStatus getTrustStatus() {
    return _trustStatus.copy();
  }
  
  /// Checks signal quality confidence.
  bool _checkConfidence() {
    // Check step detection success rate
    if (_stepHistory.length < 5) {
      // Not enough data yet
      return false;
    }
    
    // Check if detected steps count is plausible
    // Count steps in last 10 seconds
    final now = _stepHistory.last.tStep;
    final windowStart = now - (config.intervalCheckWindowSeconds * 1000000).round();
    final stepsInWindow = _stepHistory.where((s) => s.tStep >= windowStart).length;
    
    // Estimate expected steps based on cadence
    if (_stepHistory.last.cadenceSpm != null) {
      final expectedSteps = (config.intervalCheckWindowSeconds * _stepHistory.last.cadenceSpm! / 60.0).round();
      final minExpected = (expectedSteps * 0.7).round(); // Allow 30% variance
      final maxExpected = (expectedSteps * 1.3).round();
      
      if (stepsInWindow < minExpected || stepsInWindow > maxExpected) {
        return false; // Step count not plausible
      }
    }
    
    // Check intervals aren't wildly jumping
    if (_intervalHistory.length >= 5) {
      final wildIntervals = _intervalHistory.where((dt) =>
        dt < config.minPlausibleIntervalSeconds ||
        dt > config.maxPlausibleIntervalSeconds
      ).length;
      
      final wildRatio = wildIntervals / _intervalHistory.length;
      if (wildRatio > 0.35) {
        // More than 35% of intervals are wild (more lenient threshold)
        return false;
      }
    }
    
    // Check gyro magnitude isn't chaotic
    if (_gyroHistory.isNotEmpty) {
      final avgGyro = _gyroHistory.reduce((a, b) => a + b) / _gyroHistory.length;
      if (avgGyro > config.maxGyroMagnitudeThreshold) {
        return false; // Gyro too chaotic
      }
    }
    
    return true;
  }
  
  /// Checks if cooldown period has passed.
  bool _checkCooldown(int currentTimestamp) {
    if (_lastCueTime == 0) {
      return true; // No previous cue
    }
    
    final timeSinceLastCue = (currentTimestamp - _lastCueTime) / 1000000.0;
    
    // In quiet mode, use longer cooldown
    final cooldownSeconds = _hapticSettings.quietMode 
        ? config.minCueGapSeconds * 1.5 
        : config.minCueGapSeconds;
    
    return timeSinceLastCue >= cooldownSeconds;
  }
  
  /// Checks rate limiting (max cues per 10 minutes).
  bool _checkRateLimit(int currentTimestamp) {
    // Remove cues older than 10 minutes
    final tenMinutesAgo = currentTimestamp - (10 * 60 * 1000000);
    _cueTimestamps.removeWhere((ts) => ts < tenMinutesAgo);
    
    // Check if we've exceeded the limit
    return _cueTimestamps.length < config.maxCuesPer10Minutes;
  }
  
  /// Checks if we're in post-cue monitoring window.
  bool _isInPostCueMonitoring(int currentTimestamp) {
    if (_lastCueTimestamp == null) {
      return false;
    }
    
    final timeSinceLastCue = (currentTimestamp - _lastCueTimestamp!) / 1000000.0;
    return timeSinceLastCue < config.postCueMonitoringSeconds;
  }
  
  /// Checks if user improved after last cue.
  bool _checkPostCueImprovement(StepFeatures features) {
    if (_lastCueTimestamp == null || _lastCueTypeForMonitoring == null) {
      return false;
    }
    
    if (_lastCueTypeForMonitoring == CueType.impact) {
      // Check if impact improved
      if (_preCueImpactMed != null && features.impactMed != null) {
        // Improvement = current impact is lower than pre-cue
        return features.impactMed! < _preCueImpactMed!;
      }
    } else {
      // Check if steadiness improved
      if (_preCueSteadiness != null && features.steadiness != null) {
        // Improvement = current steadiness is lower than pre-cue
        return features.steadiness! < _preCueSteadiness!;
      }
    }
    
    return false;
  }
  
  /// Checks if impact issue is present.
  bool _checkImpactIssue(StepFeatures features) {
    if (features.impactMed == null) {
      return false;
    }
    
    final threshold = _baseline!.impactMedBase * config.impactThresholdMultiplier;
    return features.impactMed! > threshold;
  }
  
  /// Checks if impact issue has persisted.
  bool _checkImpactPersistence() {
    if (_stepHistory.length < config.impactPersistenceWindow) {
      return false; // Not enough history
    }
    
    // Get last N steps
    final recentSteps = _stepHistory.sublist(
      _stepHistory.length - config.impactPersistenceWindow,
    );
    
    // Count how many have impact issue
    int issueCount = 0;
    for (final step in recentSteps) {
      if (_checkImpactIssue(step)) {
        issueCount++;
      }
    }
    
    return issueCount >= config.impactPersistenceRequired;
  }
  
  /// Checks if steadiness issue is present.
  bool _checkSteadinessIssue(StepFeatures features) {
    if (features.steadiness == null) {
      return false;
    }
    
    final threshold = _baseline!.steadinessBase * config.steadinessThresholdMultiplier;
    return features.steadiness! > threshold;
  }
  
  /// Checks if steadiness issue has persisted.
  bool _checkSteadinessPersistence(int currentTimestamp) {
    // Check time-based persistence
    final now = currentTimestamp / 1000000.0; // Convert to seconds
    _steadinessIssueTimestamps.removeWhere((ts) => 
      (now - ts / 1000000.0) > config.steadinessPersistenceSeconds
    );
    
    if (_checkSteadinessIssue(_stepHistory.last)) {
      _steadinessIssueTimestamps.add(currentTimestamp);
    }
    
    // Check if we've had issue for required duration
    if (_steadinessIssueTimestamps.isNotEmpty) {
      final firstIssueTime = _steadinessIssueTimestamps.first / 1000000.0;
      final duration = now - firstIssueTime;
      if (duration >= config.steadinessPersistenceSeconds) {
        return true;
      }
    }
    
    // Check step-based persistence
    if (_stepHistory.length < config.steadinessPersistenceWindow) {
      return false;
    }
    
    final recentSteps = _stepHistory.sublist(
      _stepHistory.length - config.steadinessPersistenceWindow,
    );
    
    int issueCount = 0;
    for (final step in recentSteps) {
      if (_checkSteadinessIssue(step)) {
        issueCount++;
      }
    }
    
    return issueCount >= config.steadinessPersistenceRequired;
  }
  
  /// Triggers a haptic cue.
  Future<bool> _triggerCue(CueType type, int timestamp, String reason, StepFeatures? currentFeatures) async {
    // Store pre-cue metrics for monitoring
    if (currentFeatures != null) {
      _preCueImpactMed = currentFeatures.impactMed;
      _preCueSteadiness = currentFeatures.steadiness;
    }
    
    // Update last cue time
    _lastCueTime = timestamp;
    _lastCueTimestamp = timestamp;
    _lastCueType = type;
    _lastCueTypeForMonitoring = type;
    
    // Add to rate limiting history
    _cueTimestamps.add(timestamp);
    
    // Trigger haptic feedback
    await _playHapticPattern(type);
    
    // Emit cue event (with teaching flag if needed)
    final needsTeaching = this.needsTeaching(type);
    _outputCue.update(
      cueType: type,
      ts: timestamp,
      cueReason: reason,
    );
    _cueController.add(_outputCue.copy());
    
    // Mark teaching as seen after emitting (UI will show overlay)
    if (needsTeaching) {
      markTeachingSeen(type);
    }
    
    return true;
  }
  
  /// Plays haptic feedback pattern based on cue type and strength setting.
  Future<void> _playHapticPattern(CueType type) async {
    try {
      if (type == CueType.impact) {
        // Impact cue: buzz - pause - buzz (two short taps)
        // Meaning: "Soften steps"
        await _playHapticForStrength();
        await Future.delayed(const Duration(milliseconds: 150));
        await _playHapticForStrength();
      } else {
        // Steadiness cue: one longer buzz
        // Meaning: "Steady rhythm"
        await _playHapticForStrength();
        // Make it feel longer by adding a second pulse
        await Future.delayed(const Duration(milliseconds: 100));
        await _playHapticForStrength();
      }
    } catch (e) {
      // Log error but don't fail the cue - the event is still valid
      print('Haptic feedback error: $e');
    }
  }
  
  /// Plays haptic feedback based on strength setting.
  Future<void> _playHapticForStrength() async {
    try {
      switch (_hapticSettings.strength) {
        case HapticStrength.soft:
          // Use medium impact even for "soft" to ensure it's noticeable
          await HapticFeedback.mediumImpact();
          break;
        case HapticStrength.normal:
          await HapticFeedback.mediumImpact();
          break;
        case HapticStrength.strong:
          await HapticFeedback.heavyImpact();
          break;
      }
    } catch (e) {
      // Fallback to light impact if the requested strength fails
      print('Haptic feedback error (fallback): $e');
      try {
        await HapticFeedback.lightImpact();
      } catch (e2) {
        print('Haptic feedback completely failed: $e2');
      }
    }
  }
  
  /// Gets post-cue improvement status (for summary).
  /// Returns true if user improved after last cue, false otherwise.
  bool? getPostCueImprovement(StepFeatures? currentFeatures) {
    if (_lastCueTimestamp == null || currentFeatures == null) {
      return null;
    }
    
    return _checkPostCueImprovement(currentFeatures);
  }
  
  /// Gets the last cue type for monitoring.
  CueType? getLastCueTypeForMonitoring() {
    return _lastCueTypeForMonitoring;
  }
  
  /// Resets the cue engine state.
  void reset() {
    _lastCueTime = 0;
    _lastCueTimestamp = null;
    _lastCueType = null;
    _lastCueTypeForMonitoring = null;
    _preCueImpactMed = null;
    _preCueSteadiness = null;
    _stepHistory.clear();
    _intervalHistory.clear();
    _gyroHistory.clear();
    _steadinessIssueTimestamps.clear();
    _cueTimestamps.clear();
  }
  
  /// Gets current confidence score (0.0 to 1.0) for debugging.
  double getConfidenceScore() {
    // Base confidence: if we're detecting steps, give minimum confidence
    if (_stepHistory.isEmpty) {
      return 0.0;
    }
    
    // If we have at least 1 step, give some base confidence
    double baseConfidence = 0.3;
    if (_stepHistory.length >= 3) {
      baseConfidence = 0.4;
    }
    if (_stepHistory.length >= 10) {
      baseConfidence = 0.5;
    }
    
    double score = 1.0;
    bool hasQualityChecks = false;
    
    // Check step count plausibility (more lenient)
    if (_stepHistory.last.cadenceSpm != null && _stepHistory.length >= 5) {
      hasQualityChecks = true;
      final now = _stepHistory.last.tStep;
      final windowStart = now - (config.intervalCheckWindowSeconds * 1000000).round();
      final stepsInWindow = _stepHistory.where((s) => s.tStep >= windowStart).length;
      final expectedSteps = (config.intervalCheckWindowSeconds * _stepHistory.last.cadenceSpm! / 60.0).round();
      
      if (expectedSteps > 0) {
        final ratio = stepsInWindow / expectedSteps;
        // More lenient: allow 50-150% range instead of 70-130%
        if (ratio < 0.5 || ratio > 1.5) {
          score *= 0.6; // Less severe penalty
        } else if (ratio < 0.7 || ratio > 1.3) {
          score *= 0.8; // Minor penalty
        } else {
          // Good ratio - boost confidence slightly
          score *= 1.1;
        }
      }
    }
    
    // Check interval wildness (much more lenient)
    if (_intervalHistory.length >= 5) {
      hasQualityChecks = true;
      final wildRatio = _intervalHistory.where((dt) =>
        dt < config.minPlausibleIntervalSeconds ||
        dt > config.maxPlausibleIntervalSeconds
      ).length / _intervalHistory.length;
      // Very lenient: only penalize if > 60% wild, and much less severe
      if (wildRatio > 0.6) {
        score *= (1.0 - (wildRatio - 0.6) * 0.5).clamp(0.3, 1.0);
      } else {
        // If < 60% wild, give bonus for consistency
        score *= (1.0 + (0.6 - wildRatio) * 0.2).clamp(1.0, 1.2);
      }
    }
    
    // Check gyro chaos (more lenient)
    if (_gyroHistory.isNotEmpty) {
      hasQualityChecks = true;
      final avgGyro = _gyroHistory.reduce((a, b) => a + b) / _gyroHistory.length;
      // Only penalize if gyro is very chaotic (> 8 rad/s)
      if (avgGyro > 8.0) {
        final gyroRatio = ((avgGyro - 8.0) / config.maxGyroMagnitudeThreshold).clamp(0.0, 1.0);
        score *= (1.0 - gyroRatio * 0.3).clamp(0.5, 1.0);
      } else if (avgGyro < 1.0) {
        // Low gyro is good - boost confidence
        score *= 1.1;
      }
    }
    
    // If we have quality checks, use the calculated score
    // Otherwise, use base confidence (we're detecting steps but don't have enough data for quality checks)
    if (hasQualityChecks) {
      // Ensure minimum confidence if we're detecting steps
      return score.clamp(baseConfidence, 1.0);
    } else {
      // No quality checks yet, but we have steps - use base confidence
      return baseConfidence;
    }
  }
  
  /// Disposes resources.
  Future<void> dispose() async {
    await _cueController.close();
    await _trustController.close();
  }
}
