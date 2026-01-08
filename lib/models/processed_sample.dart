/// Processed IMU sample with computed magnitudes for pocket-friendly analysis.
/// 
/// Uses mutable fields to allow object reuse and avoid GC allocations.
class ProcessedSample {
  /// Monotonic timestamp in microseconds (from original ImuSample)
  int t = 0;
  
  /// Accelerometer magnitude (m/s²)
  /// Option A: sqrt(ax² + ay² + az²) - includes gravity
  /// Option B: |a_lin| where a_lin = a_raw - g_est (gravity removed)
  double aMag = 0.0;
  
  /// Gyroscope magnitude (rad/s)
  /// sqrt(gx² + gy² + gz²)
  double gyrMag = 0.0;
  
  /// Optional: linear acceleration magnitude (only set when Option B is enabled)
  /// |a_lin| = |a_raw - g_est|
  double? linMag;
  
  /// Optional: estimated gravity vector (only set when Option B is enabled)
  double? gEstX;
  double? gEstY;
  double? gEstZ;
  
  /// Updates this sample with processed data.
  void update({
    required int timestamp,
    required double accelMagnitude,
    required double gyroMagnitude,
    double? linearMagnitude,
    double? gravityEstX,
    double? gravityEstY,
    double? gravityEstZ,
  }) {
    t = timestamp;
    aMag = accelMagnitude;
    gyrMag = gyroMagnitude;
    linMag = linearMagnitude;
    gEstX = gravityEstX;
    gEstY = gravityEstY;
    gEstZ = gravityEstZ;
  }
  
  /// Creates a copy of this sample.
  ProcessedSample copy() {
    final copy = ProcessedSample();
    copy.update(
      timestamp: t,
      accelMagnitude: aMag,
      gyroMagnitude: gyrMag,
      linearMagnitude: linMag,
      gravityEstX: gEstX,
      gravityEstY: gEstY,
      gravityEstZ: gEstZ,
    );
    return copy;
  }
  
  @override
  String toString() {
    if (linMag != null) {
      return 'ProcessedSample(t=$t, aMag=$aMag, linMag=$linMag, gyrMag=$gyrMag)';
    }
    return 'ProcessedSample(t=$t, aMag=$aMag, gyrMag=$gyrMag)';
  }
}
