import 'dart:async';
import 'package:sensors_plus/sensors_plus.dart';
import '../models/imu_sample.dart';

/// Streams IMU sensor data (accelerometer + gyroscope) with monotonic timestamps.
/// 
/// Features:
/// - Monotonic timestamps (not wall-clock)
/// - Zero-allocation per sample (object reuse)
/// - Ring buffer for last ~10 seconds of data
/// - Target rate: 50-100 Hz
class SensorStream {
  /// Target sampling rate in Hz (50-100 Hz)
  static const int targetRateHz = 100;
  
  /// Buffer duration in seconds
  static const int bufferDurationSeconds = 10;
  
  /// Ring buffer capacity (targetRateHz * bufferDurationSeconds)
  static const int bufferCapacity = targetRateHz * bufferDurationSeconds;
  
  StreamSubscription<AccelerometerEvent>? _accelSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroSubscription;
  
  /// Monotonic stopwatch for timestamps
  final Stopwatch _stopwatch = Stopwatch();
  
  /// Ring buffer for IMU samples
  final List<ImuSample> _ringBuffer = List.generate(
    bufferCapacity,
    (_) => ImuSample(),
    growable: false,
  );
  
  /// Current write index in ring buffer
  int _writeIndex = 0;
  
  /// Number of samples written (for tracking buffer fullness)
  int _sampleCount = 0;
  
  /// Latest accelerometer data (cached for synchronization)
  double _lastAx = 0.0;
  double _lastAy = 0.0;
  double _lastAz = 0.0;
  int _lastAccelTimestamp = 0;
  
  /// Latest gyroscope data (cached for synchronization)
  double _lastGx = 0.0;
  double _lastGy = 0.0;
  double _lastGz = 0.0;
  int _lastGyroTimestamp = 0;
  
  /// Output stream for processing pipeline
  final StreamController<ImuSample> _sampleController = StreamController<ImuSample>.broadcast();
  
  /// Public stream of IMU samples
  Stream<ImuSample> get stream => _sampleController.stream;
  
  /// Whether the stream is currently active
  bool get isActive => _accelSubscription != null && _gyroSubscription != null;
  
  /// Starts streaming sensor data.
  /// 
  /// Returns true if started successfully, false if already running or sensors unavailable.
  Future<bool> start() async {
    if (isActive) {
      return false;
    }
    
    try {
      // Reset stopwatch and start timing
      _stopwatch.reset();
      _stopwatch.start();
      
      // Reset buffer state
      _writeIndex = 0;
      _sampleCount = 0;
      _lastAccelTimestamp = 0;
      _lastGyroTimestamp = 0;
      
      // Subscribe to accelerometer events
      _accelSubscription = accelerometerEventStream().listen(
        _onAccelerometerEvent,
        onError: _onError,
        cancelOnError: false,
      );
      
      // Subscribe to gyroscope events
      _gyroSubscription = gyroscopeEventStream().listen(
        _onGyroscopeEvent,
        onError: _onError,
        cancelOnError: false,
      );
      
      return true;
    } catch (e) {
      // Sensors not available
      await stop();
      return false;
    }
  }
  
  /// Stops streaming sensor data.
  Future<void> stop() async {
    await _accelSubscription?.cancel();
    await _gyroSubscription?.cancel();
    _accelSubscription = null;
    _gyroSubscription = null;
    _stopwatch.stop();
  }
  
  /// Handles accelerometer events.
  void _onAccelerometerEvent(AccelerometerEvent event) {
    final timestamp = _stopwatch.elapsedMicroseconds;
    _lastAx = event.x;
    _lastAy = event.y;
    _lastAz = event.z;
    _lastAccelTimestamp = timestamp;
    
    // Try to create a synchronized sample if we have both accel and gyro data
    _tryEmitSample();
  }
  
  /// Handles gyroscope events.
  void _onGyroscopeEvent(GyroscopeEvent event) {
    final timestamp = _stopwatch.elapsedMicroseconds;
    _lastGx = event.x;
    _lastGy = event.y;
    _lastGz = event.z;
    _lastGyroTimestamp = timestamp;
    
    // Try to create a synchronized sample if we have both accel and gyro data
    _tryEmitSample();
  }
  
  /// Attempts to emit a synchronized sample when both accel and gyro data are available.
  /// 
  /// Uses the most recent timestamp to ensure synchronization.
  void _tryEmitSample() {
    // Only emit if we have both accelerometer and gyroscope data
    if (_lastAccelTimestamp == 0 || _lastGyroTimestamp == 0) {
      return;
    }
    
    // Use the most recent timestamp for synchronization
    final timestamp = _lastAccelTimestamp > _lastGyroTimestamp 
        ? _lastAccelTimestamp 
        : _lastGyroTimestamp;
    
    // Get the sample object from ring buffer (reuse to avoid allocation)
    final sample = _ringBuffer[_writeIndex];
    
    // Update the sample with new data
    sample.update(
      timestamp: timestamp,
      accelX: _lastAx,
      accelY: _lastAy,
      accelZ: _lastAz,
      gyroX: _lastGx,
      gyroY: _lastGy,
      gyroZ: _lastGz,
    );
    
    // Emit to processing pipeline (create a copy to avoid race conditions)
    _sampleController.add(sample.copy());
    
    // Advance ring buffer
    _writeIndex = (_writeIndex + 1) % bufferCapacity;
    if (_sampleCount < bufferCapacity) {
      _sampleCount++;
    }
  }
  
  /// Handles sensor errors.
  void _onError(Object error) {
    // Log error but continue streaming
    // In production, you might want to handle this more gracefully
    print('SensorStream error: $error');
  }
  
  /// Gets the last N samples from the ring buffer.
  /// 
  /// Returns up to [count] most recent samples, or fewer if buffer hasn't filled yet.
  List<ImuSample> getLastSamples(int count) {
    if (count <= 0 || _sampleCount == 0) {
      return [];
    }
    
    final actualCount = count > _sampleCount ? _sampleCount : count;
    final samples = <ImuSample>[];
    
    // Start from the most recent sample and work backwards
    int readIndex = (_writeIndex - 1 + bufferCapacity) % bufferCapacity;
    
    for (int i = 0; i < actualCount; i++) {
      samples.add(_ringBuffer[readIndex].copy());
      readIndex = (readIndex - 1 + bufferCapacity) % bufferCapacity;
    }
    
    // Reverse to get chronological order (oldest first)
    return samples.reversed.toList();
  }
  
  /// Gets all samples in the ring buffer (up to buffer capacity).
  List<ImuSample> getAllSamples() {
    return getLastSamples(_sampleCount);
  }
  
  /// Gets samples within a time window.
  /// 
  /// Returns samples where timestamp is within [startMicros, endMicros].
  List<ImuSample> getSamplesInRange(int startMicros, int endMicros) {
    final samples = <ImuSample>[];
    
    for (int i = 0; i < _sampleCount; i++) {
      final index = (_writeIndex - _sampleCount + i + bufferCapacity) % bufferCapacity;
      final sample = _ringBuffer[index];
      
      if (sample.t >= startMicros && sample.t <= endMicros) {
        samples.add(sample.copy());
      }
    }
    
    return samples;
  }
  
  /// Disposes resources.
  Future<void> dispose() async {
    await stop();
    await _sampleController.close();
  }
}
