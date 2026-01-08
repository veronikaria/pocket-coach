/// Haptic feedback strength levels.
enum HapticStrength {
  soft,   // Default - subtle
  normal, // Standard
  strong, // For thick clothing
}

/// Haptic coaching settings.
class HapticSettings {
  /// Haptic strength level
  HapticStrength strength = HapticStrength.soft;
  
  /// Quiet coaching mode (fewer buzzes)
  bool quietMode = false;
  
  /// Whether user has seen the first-time teaching overlay
  bool hasSeenImpactTeaching = false;
  bool hasSeenSteadyTeaching = false;
  
  HapticSettings();
  
  HapticSettings copy() {
    final copy = HapticSettings();
    copy.strength = strength;
    copy.quietMode = quietMode;
    copy.hasSeenImpactTeaching = hasSeenImpactTeaching;
    copy.hasSeenSteadyTeaching = hasSeenSteadyTeaching;
    return copy;
  }
}

