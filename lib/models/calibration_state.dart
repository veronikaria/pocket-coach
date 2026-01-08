/// Calibration state for the session.
enum CalibrationState {
  /// Calibration not started yet
  notStarted,
  
  /// Currently learning baseline (first 20-40 steps)
  learning,
  
  /// Calibration complete, coaching active
  active,
  
  /// Calibration failed or quality too low for coaching
  lowQuality,
}

/// Calibration status information.
class CalibrationStatus {
  /// Current calibration state
  CalibrationState state = CalibrationState.notStarted;
  
  /// Progress (0.0 to 1.0) during learning
  double progress = 0.0;
  
  /// Number of steps collected so far
  int stepsCollected = 0;
  
  /// Reason for current state (for debugging/UI)
  String reason = '';
  
  /// Whether person is actually walking (not on bus, etc.)
  bool isWalking = false;
  
  /// Whether step detection is stable
  bool isStepDetectionStable = false;
  
  /// Whether phone placement is stable
  bool isPhonePlacementStable = false;
  
  /// Whether today's baseline is usable
  bool isBaselineUsable = false;
  
  CalibrationStatus();
  
  /// Resets all fields to initial state.
  void reset() {
    state = CalibrationState.notStarted;
    progress = 0.0;
    stepsCollected = 0;
    reason = '';
    isWalking = false;
    isStepDetectionStable = false;
    isPhonePlacementStable = false;
    isBaselineUsable = false;
  }
  
  CalibrationStatus copy() {
    final copy = CalibrationStatus();
    copy.state = state;
    copy.progress = progress;
    copy.stepsCollected = stepsCollected;
    copy.reason = reason;
    copy.isWalking = isWalking;
    copy.isStepDetectionStable = isStepDetectionStable;
    copy.isPhonePlacementStable = isPhonePlacementStable;
    copy.isBaselineUsable = isBaselineUsable;
    return copy;
  }
  
  /// Gets user-friendly status message.
  String getStatusMessage() {
    switch (state) {
      case CalibrationState.notStarted:
        // Use reason if available, otherwise default message
        if (reason.isNotEmpty) {
          return reason;
        }
        return 'Waiting for steps...';
      case CalibrationState.learning:
        return 'Learning your baseline...';
      case CalibrationState.active:
        return 'Coaching active';
      case CalibrationState.lowQuality:
        // Use reason if available, otherwise default message
        if (reason.isNotEmpty) {
          return reason;
        }
        return 'Tracking is messy — try pocket for coaching';
    }
  }
}

