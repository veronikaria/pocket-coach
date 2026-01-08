/// Cue event representing a haptic feedback instruction.
enum CueType {
  /// Impact cue: two short taps with pause
  impact,
  
  /// Steadiness cue: one longer tap
  steadiness,
}

/// Cue event for haptic feedback.
class CueEvent {
  /// Type of cue (impact or steadiness)
  CueType type = CueType.impact;
  
  /// Timestamp when cue was triggered (monotonic, microseconds)
  int timestamp = 0;
  
  /// Reason for the cue (for debugging/logging)
  String reason = '';
  
  /// Updates this cue event.
  void update({
    required CueType cueType,
    required int ts,
    required String cueReason,
  }) {
    type = cueType;
    timestamp = ts;
    reason = cueReason;
  }
  
  /// Creates a copy of this cue event.
  CueEvent copy() {
    final copy = CueEvent();
    copy.update(
      cueType: type,
      ts: timestamp,
      cueReason: reason,
    );
    return copy;
  }
  
  @override
  String toString() {
    return 'CueEvent(type=$type, t=$timestamp, reason=$reason)';
  }
}
