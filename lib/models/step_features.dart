/// Extracted features for a step, including per-step and rolling metrics.
class StepFeatures {
  /// Timestamp of the step (from StepEvent)
  int tStep = 0;
  
  /// Per-step impact (harshness)
  /// MVP: peak_value from filtered magnitude
  double impactStep = 0.0;
  
  /// Rolling median impact over last N steps
  double? impactMed;
  
  /// Fraction of steps with high impact (> baseline threshold)
  double? impactHighRate;
  
  /// Steadiness (rhythm consistency)
  /// Coefficient of variation: std(dt) / mean(dt)
  /// Lower = steadier, higher = more variable
  double? steadiness;
  
  /// Cadence in steps per minute
  /// cadence_spm = 60 / mean(dt)
  double? cadenceSpm;
  
  /// Mean step interval (seconds)
  double? meanDt;
  
  /// Standard deviation of step intervals (seconds)
  double? stdDt;
  
  /// Number of steps in rolling window
  int windowSize = 0;
  
  /// Updates this feature set with computed values.
  void update({
    required int timestamp,
    required double impact,
    double? medianImpact,
    double? highImpactRate,
    double? steadinessValue,
    double? cadence,
    double? meanInterval,
    double? stdInterval,
    required int window,
  }) {
    tStep = timestamp;
    impactStep = impact;
    impactMed = medianImpact;
    impactHighRate = highImpactRate;
    steadiness = steadinessValue;
    cadenceSpm = cadence;
    meanDt = meanInterval;
    stdDt = stdInterval;
    windowSize = window;
  }
  
  /// Creates a copy of this feature set.
  StepFeatures copy() {
    final copy = StepFeatures();
    copy.update(
      timestamp: tStep,
      impact: impactStep,
      medianImpact: impactMed,
      highImpactRate: impactHighRate,
      steadinessValue: steadiness,
      cadence: cadenceSpm,
      meanInterval: meanDt,
      stdInterval: stdDt,
      window: windowSize,
    );
    return copy;
  }
  
  @override
  String toString() {
    return 'StepFeatures(t=$tStep, impact=$impactStep, '
        'impactMed=${impactMed?.toStringAsFixed(2)}, '
        'impactHighRate=${impactHighRate?.toStringAsFixed(2)}, '
        'steadiness=${steadiness?.toStringAsFixed(3)}, '
        'cadence=${cadenceSpm?.toStringAsFixed(1)} spm)';
  }
}
