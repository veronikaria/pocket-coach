import 'cue_event.dart';
import 'baseline_data.dart';

/// Time series data point for downsampled metrics.
class TimeSeriesPoint {
  /// Timestamp (monotonic, microseconds)
  int timestamp = 0;
  
  /// Impact median at this time
  double? impactMed;
  
  /// Steadiness at this time
  double? steadiness;
  
  /// Cadence at this time (steps per minute)
  double? cadenceSpm;
  
  /// Gyro magnitude at this time
  double? gyrMag;
  
  /// Smoothness score (0-100) at this time
  double? smoothness;
  
  /// Whether tracking quality was low at this time
  bool isLowTracking = false;
  
  TimeSeriesPoint({
    required this.timestamp,
    this.impactMed,
    this.steadiness,
    this.cadenceSpm,
    this.gyrMag,
    this.smoothness,
    this.isLowTracking = false,
  });
  
  Map<String, dynamic> toJson() {
    return {
      't': timestamp,
      'impactMed': impactMed,
      'steadiness': steadiness,
      'cadenceSpm': cadenceSpm,
      'gyrMag': gyrMag,
      'smoothness': smoothness,
      'isLowTracking': isLowTracking,
    };
  }
  
  factory TimeSeriesPoint.fromJson(Map<String, dynamic> json) {
    return TimeSeriesPoint(
      timestamp: json['t'] as int,
      impactMed: json['impactMed'] as double?,
      steadiness: json['steadiness'] as double?,
      cadenceSpm: json['cadenceSpm'] as double?,
      gyrMag: json['gyrMag'] as double?,
      smoothness: json['smoothness'] as double?,
      isLowTracking: json['isLowTracking'] as bool? ?? false,
    );
  }
}

/// Rolling statistics for impact and steadiness.
class RollingStats {
  /// Mean value
  double mean = 0.0;
  
  /// Standard deviation
  double std = 0.0;
  
  /// Minimum value
  double min = 0.0;
  
  /// Maximum value
  double max = 0.0;
  
  RollingStats({
    required this.mean,
    required this.std,
    required this.min,
    required this.max,
  });
  
  Map<String, dynamic> toJson() {
    return {
      'mean': mean,
      'std': std,
      'min': min,
      'max': max,
    };
  }
  
  factory RollingStats.fromJson(Map<String, dynamic> json) {
    return RollingStats(
      mean: json['mean'] as double,
      std: json['std'] as double,
      min: json['min'] as double,
      max: json['max'] as double,
    );
  }
}

/// Session data containing all metrics and events for a walking session.
class SessionData {
  /// Unique session ID (timestamp-based)
  String sessionId = '';
  
  /// Session start timestamp (monotonic, microseconds)
  int startTimestamp = 0;
  
  /// Session end timestamp (monotonic, microseconds)
  int? endTimestamp;
  
  /// Total step count
  int stepCount = 0;
  
  /// Average cadence (steps per minute)
  double? cadenceAverage;
  
  /// Impact baseline
  BaselineData? impactBaseline;
  
  /// Impact rolling statistics
  RollingStats? impactRollingStats;
  
  /// Steadiness baseline
  BaselineData? steadinessBaseline;
  
  /// Steadiness rolling statistics
  RollingStats? steadinessRollingStats;
  
  /// List of cue events
  final List<CueEvent> cueEvents = [];
  
  /// Downsampled time series (every 2-5 seconds)
  final List<TimeSeriesPoint> timeSeries = [];
  
  /// Default constructor.
  SessionData();
  
  /// Creates a copy of this session data.
  SessionData copy() {
    final copy = SessionData();
    copy.sessionId = sessionId;
    copy.startTimestamp = startTimestamp;
    copy.endTimestamp = endTimestamp;
    copy.stepCount = stepCount;
    copy.cadenceAverage = cadenceAverage;
    copy.impactBaseline = impactBaseline?.copy();
    copy.impactRollingStats = impactRollingStats != null
        ? RollingStats(
            mean: impactRollingStats!.mean,
            std: impactRollingStats!.std,
            min: impactRollingStats!.min,
            max: impactRollingStats!.max,
          )
        : null;
    copy.steadinessBaseline = steadinessBaseline?.copy();
    copy.steadinessRollingStats = steadinessRollingStats != null
        ? RollingStats(
            mean: steadinessRollingStats!.mean,
            std: steadinessRollingStats!.std,
            min: steadinessRollingStats!.min,
            max: steadinessRollingStats!.max,
          )
        : null;
    copy.cueEvents.addAll(cueEvents.map((e) => e.copy()));
    copy.timeSeries.addAll(timeSeries);
    return copy;
  }
  
  /// Converts to JSON for storage.
  Map<String, dynamic> toJson() {
    return {
      'sessionId': sessionId,
      'startTimestamp': startTimestamp,
      'endTimestamp': endTimestamp,
      'stepCount': stepCount,
      'cadenceAverage': cadenceAverage,
      'impactBaseline': impactBaseline?.toJson(),
      'steadinessBaseline': steadinessBaseline?.toJson(),
      'impactRollingStats': impactRollingStats?.toJson(),
      'steadinessRollingStats': steadinessRollingStats?.toJson(),
      'cueEvents': cueEvents.map((e) => {
        'type': e.type.toString().split('.').last,
        'timestamp': e.timestamp,
        'reason': e.reason,
      }).toList(),
      'timeSeries': timeSeries.map((p) => p.toJson()).toList(),
    };
  }
  
  /// Creates from JSON.
  factory SessionData.fromJson(Map<String, dynamic> json) {
    final session = SessionData();
    session.sessionId = json['sessionId'] as String;
    session.startTimestamp = json['startTimestamp'] as int;
    session.endTimestamp = json['endTimestamp'] as int?;
    session.stepCount = json['stepCount'] as int;
    session.cadenceAverage = json['cadenceAverage'] as double?;
    
    if (json['impactBaseline'] != null) {
      session.impactBaseline = BaselineData.fromJson(
        json['impactBaseline'] as Map<String, dynamic>,
      );
    }
    
    if (json['steadinessBaseline'] != null) {
      session.steadinessBaseline = BaselineData.fromJson(
        json['steadinessBaseline'] as Map<String, dynamic>,
      );
    }
    
    if (json['impactRollingStats'] != null) {
      session.impactRollingStats = RollingStats.fromJson(
        json['impactRollingStats'] as Map<String, dynamic>,
      );
    }
    
    if (json['steadinessRollingStats'] != null) {
      session.steadinessRollingStats = RollingStats.fromJson(
        json['steadinessRollingStats'] as Map<String, dynamic>,
      );
    }
    
    if (json['cueEvents'] != null) {
      final events = json['cueEvents'] as List;
      for (final eventJson in events) {
        final event = CueEvent();
        final typeStr = eventJson['type'] as String;
        event.type = typeStr == 'impact' ? CueType.impact : CueType.steadiness;
        event.timestamp = eventJson['timestamp'] as int;
        event.reason = eventJson['reason'] as String;
        session.cueEvents.add(event);
      }
    }
    
    if (json['timeSeries'] != null) {
      final series = json['timeSeries'] as List;
      for (final pointJson in series) {
        session.timeSeries.add(
          TimeSeriesPoint.fromJson(pointJson as Map<String, dynamic>),
        );
      }
    }
    
    return session;
  }
  
  /// Gets session duration in seconds.
  double? getDurationSeconds() {
    if (endTimestamp == null) {
      return null;
    }
    return (endTimestamp! - startTimestamp) / 1000000.0;
  }
}
