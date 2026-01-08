/// IMU sample containing accelerometer and gyroscope data with timestamp.
/// 
/// Uses mutable fields to allow object reuse and avoid GC allocations.
class ImuSample {
  /// Monotonic timestamp in microseconds since stream start
  int t = 0;
  
  /// Accelerometer X axis (m/s²)
  double ax = 0.0;
  
  /// Accelerometer Y axis (m/s²)
  double ay = 0.0;
  
  /// Accelerometer Z axis (m/s²)
  double az = 0.0;
  
  /// Gyroscope X axis (rad/s)
  double gx = 0.0;
  
  /// Gyroscope Y axis (rad/s)
  double gy = 0.0;
  
  /// Gyroscope Z axis (rad/s)
  double gz = 0.0;
  
  /// Updates this sample with new sensor data.
  void update({
    required int timestamp,
    required double accelX,
    required double accelY,
    required double accelZ,
    required double gyroX,
    required double gyroY,
    required double gyroZ,
  }) {
    t = timestamp;
    ax = accelX;
    ay = accelY;
    az = accelZ;
    gx = gyroX;
    gy = gyroY;
    gz = gyroZ;
  }
  
  /// Creates a copy of this sample.
  ImuSample copy() {
    final copy = ImuSample();
    copy.update(
      timestamp: t,
      accelX: ax,
      accelY: ay,
      accelZ: az,
      gyroX: gx,
      gyroY: gy,
      gyroZ: gz,
    );
    return copy;
  }
  
  @override
  String toString() {
    return 'ImuSample(t=$t, ax=$ax, ay=$ay, az=$az, gx=$gx, gy=$gy, gz=$gz)';
  }
}
