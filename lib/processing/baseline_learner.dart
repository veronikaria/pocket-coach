import 'dart:async';
import 'dart:math';
import '../models/step_features.dart';
import '../models/baseline_data.dart';
import '../models/calibration_state.dart';

/// Configuration for baseline learning parameters (Phase 2: Automatic Calibration).
class BaselineLearnerConfig {
  /// Minimum baseline learning duration (seconds)
  /// Phase 2: Reduced to 20-40 steps (~20-30 seconds for normal walking)
  /// Default: 20.0
  final double minLearningDurationSeconds;
  
  /// Maximum baseline learning duration (seconds)
  /// Default: 60.0
  final double maxLearningDurationSeconds;
  
  /// Minimum number of steps required for baseline validation
  /// Phase 2: Reduced to 20 steps (micro-calibration per session)
  /// Default: 20
  final int minStepsRequired;
  
  /// Maximum number of steps before forcing baseline (even if quality is marginal)
  /// Default: 40
  final int maxStepsBeforeForce;
  
  /// Minimum cadence for baseline validation (steps per minute)
  /// Default: 60.0 (more lenient)
  final double minCadenceSpm;
  
  /// Maximum cadence for baseline validation (steps per minute)
  /// Default: 200.0
  final double maxCadenceSpm;
  
  /// Maximum initial steadiness (CV) for baseline validation
  /// Phase 2: More lenient (0.3 instead of 0.2) to handle day-to-day variation
  /// Default: 0.3
  final double maxInitialSteadiness;
  
  /// Maximum steadiness for "stable" step detection
  /// Default: 0.4 (more lenient - allows some variability)
  final double maxStableSteadiness;
  
  /// Minimum confidence for stable step detection
  /// Default: 0.3 (more lenient - allows lower confidence)
  final double minConfidenceForStable;
  
  /// Multiplier for high impact detection
  /// "high impact" = current impact_med > impact_med_base * multiplier
  /// Default: 1.25
  final double highImpactMultiplier;
  
  /// Multiplier for bad steadiness detection
  /// "bad steadiness" = current steadiness > steadiness_base * multiplier
  /// Default: 1.30
  final double badSteadinessMultiplier;
  
  const BaselineLearnerConfig({
    this.minLearningDurationSeconds = 20.0,
    this.maxLearningDurationSeconds = 60.0,
    this.minStepsRequired = 20,
    this.maxStepsBeforeForce = 40,
    this.minCadenceSpm = 60.0,
    this.maxCadenceSpm = 200.0,
    this.maxInitialSteadiness = 0.3,
    this.maxStableSteadiness = 0.4, // More lenient
    this.minConfidenceForStable = 0.3, // More lenient
    this.highImpactMultiplier = 1.25,
    this.badSteadinessMultiplier = 1.30,
  });
}

/// Learns baseline walking patterns automatically (Phase 2: Invisible Calibration).
/// 
/// Features:
/// - Automatic micro-calibration every session (20-40 steps, ~20-30 seconds)
/// - Quality detection: walking, stable detection, stable placement
/// - No user interaction required
/// - Delays coaching until baseline is ready
class BaselineLearner {
  final BaselineLearnerConfig config;
  
  /// Current baseline data
  final BaselineData _baseline = BaselineData();
  
  /// Current calibration status
  final CalibrationStatus _calibrationStatus = CalibrationStatus();
  
  /// Whether baseline learning is in progress
  bool _isLearning = false;
  
  /// Whether baseline learning has completed
  bool _isLearned = false;
  
  /// Timestamp when learning started (monotonic, microseconds)
  int _learningStartTime = 0;
  
  /// Collected impact median values during learning
  final List<double> _impactMedSamples = [];
  
  /// Collected steadiness values during learning
  final List<double> _steadinessSamples = [];
  
  /// Collected cadence values during learning
  final List<double> _cadenceSamples = [];
  
  /// Collected step intervals for stability checking
  final List<double> _intervalSamples = [];
  
  /// Collected gyro magnitudes for phone placement checking
  final List<double> _gyroMagnitudeSamples = [];
  
  /// Step count during learning
  int _stepCount = 0;
  
  /// Confidence score from cue engine (for quality detection)
  double _currentConfidence = 0.0;
  
  /// Output stream controller for baseline updates
  final StreamController<BaselineData> _baselineController = StreamController<BaselineData>.broadcast();
  
  /// Public stream of baseline updates
  Stream<BaselineData> get stream => _baselineController.stream;
  
  /// Output stream controller for calibration status updates
  final StreamController<CalibrationStatus> _statusController = StreamController<CalibrationStatus>.broadcast();
  
  /// Public stream of calibration status updates
  Stream<CalibrationStatus> get statusStream => _statusController.stream;
  
  /// Creates a baseline learner with the specified configuration.
  BaselineLearner({BaselineLearnerConfig? config})
      : config = config ?? const BaselineLearnerConfig();
  
  /// Updates confidence score (called from cue engine).
  void updateConfidence(double confidence) {
    _currentConfidence = confidence;
  }
  
  /// Processes a step feature and learns baseline if appropriate.
  /// 
  /// Returns true if baseline was just established, false otherwise.
  bool process(StepFeatures features, {double? gyroMagnitude}) {
    // Update calibration status
    _updateCalibrationStatus(features, gyroMagnitude);
    
    // Check if we need to start learning
    if (!_isLearning && !_isLearned) {
      // Start learning when we have valid metrics and quality is acceptable
      if (_canStartLearning(features)) {
        _startLearning(features.tStep);
        _emitStatusUpdate();
        return false;
      }
      _emitStatusUpdate();
      return false;
    }
    
    // If learning, collect samples
    if (_isLearning) {
      _collectSample(features, gyroMagnitude);
      
      // Check if we should finalize baseline
      if (_shouldFinalizeBaseline(features.tStep)) {
        final established = _finalizeBaseline(features.tStep);
        _emitStatusUpdate();
        return established;
      }
      _emitStatusUpdate();
    }
    
    return false;
  }
  
  /// Updates calibration status based on current conditions.
  void _updateCalibrationStatus(StepFeatures features, double? gyroMagnitude) {
    if (_isLearned) {
      // Check if we should still be active based on quality
      // If quality degrades after baseline is learned, pause coaching
      if (!_checkBaselineUsable()) {
        _calibrationStatus.state = CalibrationState.lowQuality;
        _calibrationStatus.reason = _getQualityIssueReason();
        return;
      }
      
      _calibrationStatus.state = CalibrationState.active;
      _calibrationStatus.reason = 'Baseline established';
      return;
    }
    
    if (_isLearning) {
      _calibrationStatus.state = CalibrationState.learning;
      _calibrationStatus.stepsCollected = _stepCount;
      _calibrationStatus.progress = getLearningProgress(features.tStep);
      _calibrationStatus.reason = 'Collecting ${_stepCount}/${config.minStepsRequired} steps';
    } else {
      // Check if we can start learning
      if (_canStartLearning(features)) {
        _calibrationStatus.state = CalibrationState.notStarted;
        _calibrationStatus.reason = 'Ready to start learning...';
      } else {
        _calibrationStatus.state = CalibrationState.notStarted;
        // More helpful reason messages
        if (features.impactMed == null || features.cadenceSpm == null) {
          _calibrationStatus.reason = 'Waiting for step data...';
        } else if (features.cadenceSpm != null && 
                   (features.cadenceSpm! < 40 || features.cadenceSpm! > 250)) {
          _calibrationStatus.reason = 'Cadence out of range (${features.cadenceSpm!.toStringAsFixed(0)} spm)';
        } else {
          _calibrationStatus.reason = 'Waiting for valid data...';
        }
      }
    }
    
    // Check quality conditions
    _calibrationStatus.isWalking = _checkIsWalking(features);
    _calibrationStatus.isStepDetectionStable = _checkStepDetectionStable(features);
    _calibrationStatus.isPhonePlacementStable = _checkPhonePlacementStable(gyroMagnitude);
    _calibrationStatus.isBaselineUsable = _checkBaselineUsable();
    
    // If quality is too low and we're not learning, mark as low quality
    // But be more lenient - only mark as low quality if really bad
    if (!_isLearning && !_isLearned) {
      // Only mark as low quality if we're clearly not walking
      // OR if confidence is extremely low AND we have no steps
      if (!_calibrationStatus.isWalking && features.cadenceSpm != null) {
        _calibrationStatus.state = CalibrationState.lowQuality;
        _calibrationStatus.reason = 'Not detecting walking (${features.cadenceSpm!.toStringAsFixed(0)} spm)';
      } else if (_currentConfidence < 0.1 && _stepCount < 2) {
        // Very low confidence and no steps - probably not working
        _calibrationStatus.state = CalibrationState.lowQuality;
        _calibrationStatus.reason = 'Tracking quality too low';
      }
      // Otherwise, allow learning to proceed even with some variability
    }
  }
  
  /// Emits calibration status update.
  void _emitStatusUpdate() {
    _statusController.add(_calibrationStatus.copy());
  }
  
  /// Checks if person is actually walking (not on bus, etc.).
  bool _checkIsWalking(StepFeatures features) {
    if (features.cadenceSpm == null) return false;
    
    // Walking cadence is typically 60-200 spm
    // Too low (< 40) might be standing/sitting
    // Too high (> 250) might be running or false detection
    return features.cadenceSpm! >= config.minCadenceSpm && 
           features.cadenceSpm! <= config.maxCadenceSpm;
  }
  
  /// Checks if step detection is stable.
  bool _checkStepDetectionStable(StepFeatures features) {
    if (features.steadiness == null) return true; // Can't check, assume OK
    
    // Steadiness (CV) should be reasonable for stable detection
    // Very high steadiness (> 0.6) suggests inconsistent detection
    // More lenient: allow up to 0.4, and even higher if we're detecting steps
    if (features.steadiness! <= config.maxStableSteadiness) {
      return true;
    }
    
    // If steadiness is high but we have steps, still consider it "stable enough"
    // This handles cases where walking is naturally variable
    if (_stepCount > 5) {
      return features.steadiness! <= 0.6; // Very lenient if we have steps
    }
    
    return false;
  }
  
  /// Checks if phone placement is stable (not flopping around).
  bool _checkPhonePlacementStable(double? gyroMagnitude) {
    if (gyroMagnitude == null) return true; // Can't check, assume OK
    
    // If we have samples, check if gyro is relatively stable
    if (_gyroMagnitudeSamples.length >= 5) {
      final avgGyro = _gyroMagnitudeSamples.reduce((a, b) => a + b) / _gyroMagnitudeSamples.length;
      final variance = _gyroMagnitudeSamples
          .map((g) => (g - avgGyro) * (g - avgGyro))
          .reduce((a, b) => a + b) / _gyroMagnitudeSamples.length;
      final stdGyro = sqrt(variance);
      
      // More strict: phone is bouncing if:
      // 1. Average gyro > 3 rad/s (phone moving significantly)
      // 2. High variance (std/mean > 1.2 suggests chaotic movement)
      // 3. Current gyro > 8 rad/s (very high rotation)
      if (avgGyro > 3.0 || (avgGyro > 0.5 && stdGyro / avgGyro > 1.2) || gyroMagnitude > 8.0) {
        return false; // Phone is bouncing/flopping
      }
    }
    
    // Also check if current gyro is reasonable
    // Very high gyro (> 8 rad/s) suggests phone is moving a lot
    return gyroMagnitude < 8.0;
  }
  
  /// Gets a user-friendly reason for quality issues.
  String _getQualityIssueReason() {
    if (!_calibrationStatus.isPhonePlacementStable) {
      return 'Phone is bouncing — secure it in your pocket';
    }
    
    if (!_calibrationStatus.isStepDetectionStable) {
      return 'Step detection unreliable — try a tighter pocket';
    }
    
    if (!_calibrationStatus.isWalking) {
      return 'Not detecting walking — check phone placement';
    }
    
    if (_currentConfidence < 0.3) {
      return 'Signal quality too low — check phone placement';
    }
    
    return 'Tracking quality too low for coaching';
  }
  
  /// Checks if baseline is usable (all quality conditions met).
  bool _checkBaselineUsable() {
    // More lenient: only require walking and at least one other condition
    // This allows baseline to be established even with some variability
    if (!_calibrationStatus.isWalking) {
      return false; // Must be walking
    }
    
    // If we have enough steps, be more lenient
    if (_stepCount >= config.minStepsRequired) {
      // With enough steps, only require confidence OR stability
      return _currentConfidence >= config.minConfidenceForStable ||
             _calibrationStatus.isStepDetectionStable;
    }
    
    // Early on, require more conditions
    return _calibrationStatus.isStepDetectionStable &&
           _calibrationStatus.isPhonePlacementStable &&
           _currentConfidence >= config.minConfidenceForStable;
  }
  
  /// Checks if baseline learning can start (step detection has stabilized).
  bool _canStartLearning(StepFeatures features) {
    // Very lenient: only need impact and cadence to start
    // Steadiness can be null initially (need at least a few steps to compute it)
    if (features.impactMed == null || features.cadenceSpm == null) {
      return false;
    }
    
    // If we have steadiness, check it (but be very lenient)
    if (features.steadiness != null) {
      // Only reject if truly insane (> 1.0 CV is extremely variable)
      if (features.steadiness! > 1.0) {
        return false;
      }
    }
    
    // Check if cadence is in plausible range (very lenient)
    // Allow 40-250 spm (covers slow walking to fast running)
    final minCadence = 40.0;
    final maxCadence = 250.0;
    if (features.cadenceSpm! < minCadence || 
        features.cadenceSpm! > maxCadence) {
      return false;
    }
    
    // If we have at least 3 steps detected, start learning even with some variability
    // This allows learning to start early
    return true;
  }
  
  /// Starts baseline learning.
  void _startLearning(int timestamp) {
    _isLearning = true;
    _learningStartTime = timestamp;
    _stepCount = 0;
    _impactMedSamples.clear();
    _steadinessSamples.clear();
    _cadenceSamples.clear();
  }
  
  /// Collects a sample during learning.
  void _collectSample(StepFeatures features, double? gyroMagnitude) {
    _stepCount++;
    
    if (features.impactMed != null) {
      _impactMedSamples.add(features.impactMed!);
    }
    
    if (features.steadiness != null) {
      _steadinessSamples.add(features.steadiness!);
    }
    
    if (features.cadenceSpm != null) {
      _cadenceSamples.add(features.cadenceSpm!);
    }
    
    if (features.meanDt != null) {
      _intervalSamples.add(features.meanDt!);
    }
    
    if (gyroMagnitude != null) {
      _gyroMagnitudeSamples.add(gyroMagnitude);
      // Keep only last 20 samples
      if (_gyroMagnitudeSamples.length > 20) {
        _gyroMagnitudeSamples.removeAt(0);
      }
    }
  }
  
  /// Checks if baseline should be finalized.
  bool _shouldFinalizeBaseline(int currentTimestamp) {
    if (!_isLearning) {
      return false;
    }
    
    // Calculate learning duration
    final learningDurationSeconds = (currentTimestamp - _learningStartTime) / 1000000.0;
    
    // Force finalization if we've collected too many steps (even if quality is marginal)
    if (_stepCount >= config.maxStepsBeforeForce) {
      // Still validate, but be more lenient
      if (_validateBaseline(force: true)) {
        return true;
      }
    }
    
    // Check minimum duration
    if (learningDurationSeconds < config.minLearningDurationSeconds) {
      return false;
    }
    
    // Check if we have enough steps
    if (_stepCount < config.minStepsRequired) {
      return false;
    }
    
    // Check if we've exceeded max duration
    if (learningDurationSeconds >= config.maxLearningDurationSeconds) {
      // Validate, but be lenient if we've been learning for a while
      return _validateBaseline(force: true);
    }
    
    // If we have enough steps and minimum duration, validate and finalize
    if (_stepCount >= config.minStepsRequired && 
        learningDurationSeconds >= config.minLearningDurationSeconds) {
      // Try normal validation first
      if (_validateBaseline()) {
        return true;
      }
      
      // If normal validation fails but we have enough data, try with force
      // This allows baseline to be established even with some quality issues
      if (_stepCount >= config.minStepsRequired * 1.5) {
        // We have 50% more steps than required - be lenient
        if (_validateBaseline(force: true)) {
          return true;
        }
      }
    }
    
    return false;
  }
  
  /// Validates the collected baseline data.
  /// 
  /// [force] - If true, be more lenient with validation (for forced finalization)
  bool _validateBaseline({bool force = false}) {
    if (_impactMedSamples.isEmpty || _steadinessSamples.isEmpty) {
      return false;
    }
    
    // Check if we have enough samples
    if (_stepCount < config.minStepsRequired) {
      return false;
    }
    
    // Validate cadence range (if we have cadence samples)
    if (_cadenceSamples.isNotEmpty) {
      final avgCadence = _cadenceSamples.reduce((a, b) => a + b) / _cadenceSamples.length;
      if (avgCadence < config.minCadenceSpm || avgCadence > config.maxCadenceSpm) {
        if (!force) return false;
      }
    }
    
    // Validate steadiness (should not be insane)
    final avgSteadiness = _steadinessSamples.reduce((a, b) => a + b) / _steadinessSamples.length;
    final maxSteadiness = force ? config.maxInitialSteadiness * 1.5 : config.maxInitialSteadiness;
    if (avgSteadiness > maxSteadiness) {
      return false;
    }
    
    // Phase 2: Check quality conditions (unless forcing)
    if (!force && !_checkBaselineUsable()) {
      return false;
    }
    
    return true;
  }
  
  /// Finalizes the baseline from collected samples.
  bool _finalizeBaseline(int currentTimestamp) {
    if (_impactMedSamples.isEmpty || _steadinessSamples.isEmpty) {
      return false;
    }
    
    // Compute baseline values (median for impact, mean for steadiness)
    final impactMedBase = _computeMedian(_impactMedSamples);
    final steadinessBase = _computeMean(_steadinessSamples);
    
    final learningDurationSeconds = (currentTimestamp - _learningStartTime) / 1000000.0;
    
    // Update baseline
    _baseline.update(
      impactMed: impactMedBase,
      steadiness: steadinessBase,
      timestamp: currentTimestamp,
      steps: _stepCount,
      duration: learningDurationSeconds,
    );
    
    _isLearning = false;
    _isLearned = true;
    
    // Emit baseline update
    _baselineController.add(_baseline.copy());
    
    return true;
  }
  
  /// Computes median of a list of values.
  double _computeMedian(List<double> values) {
    if (values.isEmpty) {
      return 0.0;
    }
    
    final sorted = List<double>.from(values)..sort();
    final mid = sorted.length ~/ 2;
    
    if (sorted.length.isOdd) {
      return sorted[mid];
    } else {
      return (sorted[mid - 1] + sorted[mid]) / 2.0;
    }
  }
  
  /// Computes mean of a list of values.
  double _computeMean(List<double> values) {
    if (values.isEmpty) {
      return 0.0;
    }
    return values.reduce((a, b) => a + b) / values.length;
  }
  
  /// Checks if current impact is high relative to baseline.
  /// 
  /// Returns true if current impact_med > impact_med_base * multiplier.
  bool isHighImpact(double? currentImpactMed) {
    if (!_isLearned || currentImpactMed == null) {
      return false;
    }
    
    final threshold = _baseline.impactMedBase * config.highImpactMultiplier;
    return currentImpactMed > threshold;
  }
  
  /// Checks if current steadiness is bad relative to baseline.
  /// 
  /// Returns true if current steadiness > steadiness_base * multiplier.
  bool isBadSteadiness(double? currentSteadiness) {
    if (!_isLearned || currentSteadiness == null) {
      return false;
    }
    
    final threshold = _baseline.steadinessBase * config.badSteadinessMultiplier;
    return currentSteadiness > threshold;
  }
  
  /// Gets the current baseline data.
  BaselineData getBaseline() {
    return _baseline.copy();
  }
  
  /// Gets the current calibration status.
  CalibrationStatus getCalibrationStatus() {
    return _calibrationStatus.copy();
  }
  
  /// Whether baseline has been learned and is ready to use.
  bool get isReady => _isLearned && _baseline.isValid;
  
  /// Whether baseline learning is currently in progress.
  bool get isLearning => _isLearning;
  
  /// Whether coaching should be active (baseline ready and quality good).
  bool get isCoachingActive => isReady && _calibrationStatus.state == CalibrationState.active;
  
  /// Gets learning progress (0.0 to 1.0).
  double getLearningProgress(int currentTimestamp) {
    if (!_isLearning) {
      return _isLearned ? 1.0 : 0.0;
    }
    
    final elapsed = (currentTimestamp - _learningStartTime) / 1000000.0;
    final progress = elapsed / config.maxLearningDurationSeconds;
    return progress.clamp(0.0, 1.0);
  }
  
  /// Resets the baseline learner.
  void reset() {
    _isLearning = false;
    _isLearned = false;
    _learningStartTime = 0;
    _stepCount = 0;
    _impactMedSamples.clear();
    _steadinessSamples.clear();
    _cadenceSamples.clear();
    _intervalSamples.clear();
    _gyroMagnitudeSamples.clear();
    _baseline.isValid = false;
    _currentConfidence = 0.0;
    _calibrationStatus.reset();
  }
  
  /// Creates a stream transformer that processes StepFeatures and learns baseline.
  /// 
  /// Usage:
  /// ```dart
  /// final baselineLearner = BaselineLearner();
  /// final featuresStream = stepFeaturesStream.transform(baselineLearner.transformer);
  /// ```
  StreamTransformer<StepFeatures, StepFeatures> get transformer {
    return StreamTransformer<StepFeatures, StepFeatures>.fromHandlers(
      handleData: (StepFeatures input, EventSink<StepFeatures> sink) {
        final baselineEstablished = process(input);
        sink.add(input);
        
        if (baselineEstablished) {
          // Baseline was just established - could emit a notification here
        }
      },
      handleError: (error, stackTrace, sink) {
        sink.addError(error, stackTrace);
      },
      handleDone: (sink) {
        sink.close();
      },
    );
  }
  
  /// Disposes resources.
  Future<void> dispose() async {
    await _baselineController.close();
    await _statusController.close();
  }
}
