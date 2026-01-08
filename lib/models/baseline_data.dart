/// Baseline data learned during the first minute of walking.
/// 
/// Represents "your normal" walking pattern to prevent false coaching.
class BaselineData {
  /// Baseline median impact (m/s²)
  double impactMedBase = 0.0;
  
  /// Baseline steadiness (coefficient of variation)
  double steadinessBase = 0.0;
  
  /// Timestamp when baseline was established (monotonic, microseconds)
  int establishedAt = 0;
  
  /// Number of steps used to establish baseline
  int stepCount = 0;
  
  /// Duration of baseline learning window (seconds)
  double learningDurationSeconds = 0.0;
  
  /// Whether baseline is valid and ready to use
  bool isValid = false;
  
  /// Updates this baseline with learned values.
  void update({
    required double impactMed,
    required double steadiness,
    required int timestamp,
    required int steps,
    required double duration,
  }) {
    impactMedBase = impactMed;
    steadinessBase = steadiness;
    establishedAt = timestamp;
    stepCount = steps;
    learningDurationSeconds = duration;
    isValid = true;
  }
  
  /// Default constructor.
  BaselineData();
  
  /// Creates a copy of this baseline.
  BaselineData copy() {
    final copy = BaselineData();
    copy.update(
      impactMed: impactMedBase,
      steadiness: steadinessBase,
      timestamp: establishedAt,
      steps: stepCount,
      duration: learningDurationSeconds,
    );
    return copy;
  }
  
  /// Converts to JSON for storage.
  Map<String, dynamic> toJson() {
    return {
      'impactMedBase': impactMedBase,
      'steadinessBase': steadinessBase,
      'establishedAt': establishedAt,
      'stepCount': stepCount,
      'learningDurationSeconds': learningDurationSeconds,
      'isValid': isValid,
    };
  }
  
  /// Creates from JSON.
  factory BaselineData.fromJson(Map<String, dynamic> json) {
    final baseline = BaselineData();
    baseline.impactMedBase = json['impactMedBase'] as double;
    baseline.steadinessBase = json['steadinessBase'] as double;
    baseline.establishedAt = json['establishedAt'] as int;
    baseline.stepCount = json['stepCount'] as int;
    baseline.learningDurationSeconds = json['learningDurationSeconds'] as double;
    baseline.isValid = json['isValid'] as bool;
    return baseline;
  }
  
  @override
  String toString() {
    if (!isValid) {
      return 'BaselineData(invalid)';
    }
    return 'BaselineData(impactMed=$impactMedBase, steadiness=$steadinessBase, '
        'steps=$stepCount, duration=${learningDurationSeconds.toStringAsFixed(1)}s)';
  }
}
