/// Step detection event.
/// 
/// Represents a detected step with timestamp, peak value, and interval.
class StepEvent {
  /// Timestamp of the step (monotonic, microseconds)
  int tStep = 0;
  
  /// Peak value of the filtered signal at step detection
  double peakValue = 0.0;
  
  /// Raw accelerometer magnitude at step detection (for impact calculation)
  /// This is the actual magnitude before high-pass filtering
  double rawMagnitude = 0.0;
  
  /// Optional: peak jerk (rate of change of acceleration)
  double? peakJerk;
  
  /// Time interval since previous step (microseconds)
  /// null for the first step
  int? dt;
  
  /// Previous step timestamp (for reference)
  int? prevTStep;
  
  /// Updates this event with step data.
  void update({
    required int timestamp,
    required double peak,
    required double rawMag,
    double? jerk,
    int? interval,
    int? previousTimestamp,
  }) {
    tStep = timestamp;
    peakValue = peak;
    rawMagnitude = rawMag;
    peakJerk = jerk;
    dt = interval;
    prevTStep = previousTimestamp;
  }
  
  /// Creates a copy of this event.
  StepEvent copy() {
    final copy = StepEvent();
    copy.update(
      timestamp: tStep,
      peak: peakValue,
      rawMag: rawMagnitude,
      jerk: peakJerk,
      interval: dt,
      previousTimestamp: prevTStep,
    );
    return copy;
  }
  
  @override
  String toString() {
    final dtStr = dt != null ? '${dt! / 1000000.0}s' : 'N/A';
    return 'StepEvent(t=$tStep, peak=$peakValue, dt=$dtStr)';
  }
}
