/// Trust/quality status for coaching decisions.
enum TrustLevel {
  /// High trust - coaching can proceed confidently
  high,
  
  /// Medium trust - coaching can proceed but with caution
  medium,
  
  /// Low trust - coaching should pause
  low,
  
  /// Very low trust - coaching disabled, data unreliable
  veryLow,
}

/// Trust status with detailed quality information.
class TrustStatus {
  /// Current trust level
  TrustLevel level = TrustLevel.medium;
  
  /// Overall trust score (0.0 to 1.0)
  double score = 0.5;
  
  /// User-friendly message explaining current trust status
  String message = 'Monitoring signal quality...';
  
  /// Detailed reason for current trust level
  String reason = '';
  
  /// Whether phone placement is stable (not bouncing)
  bool isPhoneStable = true;
  
  /// Whether step detection is reliable
  bool isStepDetectionReliable = true;
  
  /// Whether signal quality is good enough for coaching
  bool isSignalQualityGood = true;
  
  /// Whether coaching is currently active (trust is high enough)
  bool get isCoachingActive => level == TrustLevel.high || level == TrustLevel.medium;
  
  /// Whether coaching is paused (trust too low)
  bool get isCoachingPaused => !isCoachingActive;
  
  TrustStatus();
  
  /// Creates a copy of this trust status.
  TrustStatus copy() {
    final copy = TrustStatus();
    copy.level = level;
    copy.score = score;
    copy.message = message;
    copy.reason = reason;
    copy.isPhoneStable = isPhoneStable;
    copy.isStepDetectionReliable = isStepDetectionReliable;
    copy.isSignalQualityGood = isSignalQualityGood;
    return copy;
  }
  
  /// Gets a user-friendly message explaining why coaching is paused.
  String getPauseReason() {
    if (isCoachingActive) {
      return '';
    }
    
    if (!isPhoneStable) {
      return 'Phone is bouncing — secure it in your pocket';
    }
    
    if (!isStepDetectionReliable) {
      return 'Step detection is unreliable — try a tighter pocket';
    }
    
    if (!isSignalQualityGood) {
      return 'Signal quality is too low — check phone placement';
    }
    
    return 'Tracking quality too low for coaching';
  }
}

