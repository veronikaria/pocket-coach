import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/session_data.dart';
import '../models/step_features.dart';
import '../models/cue_event.dart';
import '../models/baseline_data.dart';
import '../models/processed_sample.dart';

/// Configuration for session storage.
class SessionStoreConfig {
  /// Downsampling interval for time series (seconds)
  /// Default: 3.0 (every 3 seconds)
  final double timeSeriesIntervalSeconds;
  
  /// Whether to save time series data
  /// Default: true
  final bool saveTimeSeries;
  
  const SessionStoreConfig({
    this.timeSeriesIntervalSeconds = 3.0,
    this.saveTimeSeries = true,
  });
}

/// Stores session data locally for later review and analysis.
/// 
/// Saves:
/// - Start/end timestamps
/// - Step count
/// - Cadence average
/// - Impact baseline and rolling stats
/// - Steadiness baseline and rolling stats
/// - Cue events list
/// - Optional: downsampled time series every 2-5 seconds
class SessionStore {
  final SessionStoreConfig config;
  
  /// Current session data
  SessionData? _currentSession;
  
  /// Last time series point timestamp
  int _lastTimeSeriesTimestamp = 0;
  
  /// Accumulated cadence values for average calculation
  final List<double> _cadenceSamples = [];
  
  /// Accumulated impact values for rolling stats
  final List<double> _impactSamples = [];
  
  /// Accumulated steadiness values for rolling stats
  final List<double> _steadinessSamples = [];
  
  /// Directory for storing sessions
  Directory? _sessionsDirectory;
  
  /// Creates a session store with the specified configuration.
  SessionStore({SessionStoreConfig? config})
      : config = config ?? const SessionStoreConfig();
  
  /// Initializes the session store and creates storage directory.
  Future<void> initialize() async {
    final directory = await getApplicationDocumentsDirectory();
    _sessionsDirectory = Directory('${directory.path}/sessions');
    if (!await _sessionsDirectory!.exists()) {
      await _sessionsDirectory!.create(recursive: true);
    }
  }
  
  /// Starts a new session.
  Future<void> startSession(int startTimestamp) async {
    _currentSession = SessionData();
    _currentSession!.sessionId = 'session_${startTimestamp}';
    _currentSession!.startTimestamp = startTimestamp;
    
    _lastTimeSeriesTimestamp = 0;
    _cadenceSamples.clear();
    _impactSamples.clear();
    _steadinessSamples.clear();
  }
  
  /// Records a step feature.
  void recordStepFeature(StepFeatures features) {
    if (_currentSession == null) {
      return;
    }
    
    _currentSession!.stepCount++;
    
    // Accumulate cadence for average
    if (features.cadenceSpm != null) {
      _cadenceSamples.add(features.cadenceSpm!);
    }
    
    // Accumulate impact for rolling stats
    if (features.impactMed != null) {
      _impactSamples.add(features.impactMed!);
    }
    
    // Accumulate steadiness for rolling stats
    if (features.steadiness != null) {
      _steadinessSamples.add(features.steadiness!);
    }
    
    // Record time series point if interval has passed
    if (config.saveTimeSeries) {
      final timeSinceLastPoint = (features.tStep - _lastTimeSeriesTimestamp) / 1000000.0;
      if (_lastTimeSeriesTimestamp == 0 || 
          timeSinceLastPoint >= config.timeSeriesIntervalSeconds) {
        _recordTimeSeriesPoint(features);
        _lastTimeSeriesTimestamp = features.tStep;
      }
    }
  }
  
  /// Records a time series point.
  void _recordTimeSeriesPoint(StepFeatures features) {
    // Calculate smoothness score
    double? smoothness;
    if (_currentSession!.impactBaseline != null && 
        _currentSession!.steadinessBaseline != null &&
        features.impactMed != null && 
        features.steadiness != null) {
      smoothness = _calculateSmoothnessScore(
        features.impactMed!,
        features.steadiness!,
        _currentSession!.impactBaseline!.impactMedBase,
        _currentSession!.steadinessBaseline!.steadinessBase,
      );
    }
    
    final point = TimeSeriesPoint(
      timestamp: features.tStep,
      impactMed: features.impactMed,
      steadiness: features.steadiness,
      cadenceSpm: features.cadenceSpm,
      smoothness: smoothness,
      isLowTracking: false, // Will be updated if tracking is low
    );
    _currentSession!.timeSeries.add(point);
  }
  
  /// Calculates smoothness score (0-100) from impact and steadiness vs baseline.
  double _calculateSmoothnessScore(
    double impactMed,
    double steadiness,
    double impactBaseline,
    double steadinessBaseline,
  ) {
    int score = 100;
    
    // Impact penalty
    final impactRatio = impactMed / impactBaseline;
    if (impactRatio > 1.25) {
      score -= 30; // High impact penalty
    } else if (impactRatio > 1.1) {
      score -= 15; // Medium impact penalty
    }
    
    // Steadiness penalty
    final steadinessRatio = steadiness / steadinessBaseline;
    if (steadinessRatio > 1.30) {
      score -= 25; // Bad steadiness penalty
    } else if (steadinessRatio > 1.15) {
      score -= 10; // Medium steadiness penalty
    }
    
    return score.clamp(0, 100).toDouble();
  }
  
  /// Records a processed sample (for gyro magnitude in time series).
  void recordProcessedSample(ProcessedSample sample) {
    if (_currentSession == null || !config.saveTimeSeries) {
      return;
    }
    
    // Update latest time series point with gyro if available
    if (_currentSession!.timeSeries.isNotEmpty) {
      final latestPoint = _currentSession!.timeSeries.last;
      // Only update if timestamp is close (within 1 second)
      final timeDiff = (sample.t - latestPoint.timestamp).abs() / 1000000.0;
      if (timeDiff < 1.0) {
        latestPoint.gyrMag = sample.gyrMag;
      }
    }
  }
  
  /// Records a cue event.
  void recordCueEvent(CueEvent cueEvent) {
    if (_currentSession == null) {
      return;
    }
    
    _currentSession!.cueEvents.add(cueEvent.copy());
  }
  
  /// Sets the baseline data.
  void setBaseline(BaselineData baseline) {
    if (_currentSession == null) {
      return;
    }
    
    // Use same baseline for both impact and steadiness (they're from the same baseline)
    _currentSession!.impactBaseline = baseline.copy();
    _currentSession!.steadinessBaseline = baseline.copy();
  }
  
  /// Ends the current session and saves it.
  /// Returns the session data before clearing it (for passing to summary screen).
  Future<SessionData?> endSession(int endTimestamp) async {
    if (_currentSession == null) {
      return null;
    }
    
    _currentSession!.endTimestamp = endTimestamp;
    
    // Compute averages and rolling stats
    _computeSessionStats();
    
    // Save to file
    await _saveSession();
    
    // Return a copy of the session data before clearing
    final sessionDataCopy = _currentSession!.copy();
    
    // Clear current session
    _currentSession = null;
    
    return sessionDataCopy;
  }
  
  /// Computes session statistics from accumulated data.
  void _computeSessionStats() {
    if (_currentSession == null) {
      return;
    }
    
    // Compute cadence average
    if (_cadenceSamples.isNotEmpty) {
      _currentSession!.cadenceAverage = 
          _cadenceSamples.reduce((a, b) => a + b) / _cadenceSamples.length;
    }
    
    // Compute impact rolling stats
    if (_impactSamples.isNotEmpty) {
      _currentSession!.impactRollingStats = _computeRollingStats(_impactSamples);
    }
    
    // Compute steadiness rolling stats
    if (_steadinessSamples.isNotEmpty) {
      _currentSession!.steadinessRollingStats = _computeRollingStats(_steadinessSamples);
    }
  }
  
  /// Computes rolling statistics from a list of values.
  RollingStats _computeRollingStats(List<double> values) {
    if (values.isEmpty) {
      return RollingStats(mean: 0.0, std: 0.0, min: 0.0, max: 0.0);
    }
    
    final mean = values.reduce((a, b) => a + b) / values.length;
    final variance = values
        .map((x) => (x - mean) * (x - mean))
        .reduce((a, b) => a + b) /
        values.length;
    final std = variance > 0 ? variance : 0.0;
    final min = values.reduce((a, b) => a < b ? a : b);
    final max = values.reduce((a, b) => a > b ? a : b);
    
    return RollingStats(mean: mean, std: std, min: min, max: max);
  }
  
  /// Saves the current session to a JSON file.
  Future<String> _saveSession() async {
    if (_currentSession == null || _sessionsDirectory == null) {
      throw StateError('Session not initialized or no active session');
    }
    
    final jsonString = jsonEncode(_currentSession!.toJson());
    final fileName = '${_currentSession!.sessionId}.json';
    final file = File('${_sessionsDirectory!.path}/$fileName');
    
    await file.writeAsString(jsonString);
    
    return file.path;
  }
  
  /// Loads a session from file.
  Future<SessionData?> loadSession(String sessionId) async {
    if (_sessionsDirectory == null) {
      await initialize();
    }
    
    final fileName = '$sessionId.json';
    final file = File('${_sessionsDirectory!.path}/$fileName');
    
    if (!await file.exists()) {
      return null;
    }
    
    final jsonString = await file.readAsString();
    final json = jsonDecode(jsonString) as Map<String, dynamic>;
    
    return SessionData.fromJson(json);
  }
  
  /// Lists all saved sessions.
  Future<List<String>> listSessions() async {
    if (_sessionsDirectory == null) {
      await initialize();
    }
    
    if (!await _sessionsDirectory!.exists()) {
      return [];
    }
    
    final files = await _sessionsDirectory!.list().toList();
    return files
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .map((f) => f.path.split('/').last.replaceAll('.json', ''))
        .toList()
      ..sort((a, b) => b.compareTo(a)); // Most recent first
  }
  
  /// Deletes a session file.
  Future<bool> deleteSession(String sessionId) async {
    if (_sessionsDirectory == null) {
      await initialize();
    }
    
    final fileName = '$sessionId.json';
    final file = File('${_sessionsDirectory!.path}/$fileName');
    
    if (await file.exists()) {
      await file.delete();
      return true;
    }
    
    return false;
  }
  
  /// Gets the current session data (for inspection).
  SessionData? getCurrentSession() {
    return _currentSession?.copy();
  }
  
  /// Gets the sessions directory path.
  Future<String> getSessionsDirectoryPath() async {
    if (_sessionsDirectory == null) {
      await initialize();
    }
    return _sessionsDirectory!.path;
  }
}
