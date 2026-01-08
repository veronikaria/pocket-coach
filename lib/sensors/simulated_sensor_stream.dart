import 'dart:async';
import 'dart:math';
import '../models/imu_sample.dart';

/// Simulated sensor stream that generates realistic walking/running data.
/// 
/// Useful for testing without physical movement.
/// Generates accelerometer and gyroscope data that mimics walking patterns.
class SimulatedSensorStream {
  /// Target sampling rate in Hz (matches SensorStream)
  static const int targetRateHz = 100;
  
  /// Buffer duration in seconds
  static const int bufferDurationSeconds = 10;
  
  /// Ring buffer capacity
  static const int bufferCapacity = targetRateHz * bufferDurationSeconds;
  
  /// Timer for generating samples
  Timer? _sampleTimer;
  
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
  
  /// Number of samples written
  int _sampleCount = 0;
  
  /// Output stream for processing pipeline
  final StreamController<ImuSample> _sampleController = StreamController<ImuSample>.broadcast();
  
  /// Public stream of IMU samples
  Stream<ImuSample> get stream => _sampleController.stream;
  
  /// Whether the stream is currently active
  bool get isActive => _sampleTimer != null && _sampleTimer!.isActive;
  
  /// Walking parameters
  double _stepFrequency = 1.8; // Hz (108 steps/min - normal walking)
  double _time = 0.0; // Current time in seconds
  double _stepPhase = 0.0; // Phase for step cycle (0 to 2π)
  
  /// Gravity vector (phone orientation)
  double _gravityX = 0.0;
  double _gravityY = 0.0;
  double _gravityZ = 9.81; // Phone in pocket, Z points up
  
  /// Noise level
  final double _noiseLevel = 0.1;
  
  /// Random number generator
  final Random _random = Random();
  
  /// Starts generating simulated sensor data.
  Future<bool> start({double cadenceSpm = 108.0}) async {
    if (isActive) {
      return false;
    }
    
    // Convert cadence (steps/min) to frequency (Hz)
    _stepFrequency = cadenceSpm / 60.0;
    
    // Reset state
    _stopwatch.reset();
    _stopwatch.start();
    _writeIndex = 0;
    _sampleCount = 0;
    _time = 0.0;
    _stepPhase = 0.0;
    
    // Generate samples at target rate
    final sampleInterval = Duration(microseconds: (1000000 / targetRateHz).round());
    
    _sampleTimer = Timer.periodic(sampleInterval, (_) {
      _generateSample();
    });
    
    return true;
  }
  
  /// Stops generating simulated sensor data.
  Future<void> stop() async {
    _sampleTimer?.cancel();
    _sampleTimer = null;
    _stopwatch.stop();
  }
  
  /// Generates a single sample of simulated sensor data.
  void _generateSample() {
    final timestamp = _stopwatch.elapsedMicroseconds;
    final dt = 1.0 / targetRateHz;
    _time += dt;
    
    // Update step phase (0 to 2π per step cycle)
    _stepPhase += 2 * pi * _stepFrequency * dt;
    if (_stepPhase >= 2 * pi) {
      _stepPhase -= 2 * pi;
    }
    
    // Generate accelerometer data
    // Walking produces periodic pulses in acceleration
    // Each step creates a peak when foot hits ground
    
    // Base gravity vector (phone in pocket)
    double ax = _gravityX;
    double ay = _gravityY;
    double az = _gravityZ;
    
    // Add step impact (periodic pulse)
    // Step impact creates a spike in acceleration magnitude
    final stepImpact = _generateStepImpact(_stepPhase);
    
    // Step impact affects all axes (phone orientation varies)
    // In pocket, impact is mostly vertical (Z axis)
    ax += stepImpact * 0.2 + _random.nextDouble() * _noiseLevel - _noiseLevel / 2;
    ay += stepImpact * 0.3 + _random.nextDouble() * _noiseLevel - _noiseLevel / 2;
    az += stepImpact * 0.8 + _random.nextDouble() * _noiseLevel - _noiseLevel / 2;
    
    // Add some body sway (low frequency oscillation)
    final swayFreq = 0.5; // Hz
    final sway = 0.5 * sin(2 * pi * swayFreq * _time);
    ax += sway * 0.3;
    ay += sway * 0.5;
    
    // Generate gyroscope data
    // Walking produces small rotational movements
    final gyroMagnitude = 0.5; // rad/s typical for walking
    final gx = gyroMagnitude * sin(2 * pi * _stepFrequency * _time + pi / 4) * 0.3 + 
               _random.nextDouble() * _noiseLevel - _noiseLevel / 2;
    final gy = gyroMagnitude * cos(2 * pi * _stepFrequency * _time + pi / 4) * 0.3 + 
               _random.nextDouble() * _noiseLevel - _noiseLevel / 2;
    final gz = gyroMagnitude * sin(2 * pi * _stepFrequency * _time) * 0.2 + 
               _random.nextDouble() * _noiseLevel - _noiseLevel / 2;
    
    // Get the sample object from ring buffer (reuse to avoid allocation)
    final sample = _ringBuffer[_writeIndex];
    
    // Update the sample with generated data
    sample.update(
      timestamp: timestamp,
      accelX: ax,
      accelY: ay,
      accelZ: az,
      gyroX: gx,
      gyroY: gy,
      gyroZ: gz,
    );
    
    // Emit to processing pipeline (create a copy to avoid race conditions)
    _sampleController.add(sample.copy());
    
    // Advance ring buffer
    _writeIndex = (_writeIndex + 1) % bufferCapacity;
    if (_sampleCount < bufferCapacity) {
      _sampleCount++;
    }
  }
  
  /// Generates step impact signal (periodic pulse).
  /// 
  /// [phase] - Step phase (0 to 2π)
  /// Returns acceleration pulse magnitude (m/s²)
  double _generateStepImpact(double phase) {
    // Step impact is a sharp pulse when foot hits ground
    // Model as a Gaussian-like pulse centered at phase = 0 (step event)
    
    // Normalize phase to find distance from step event
    double phaseFromStep = phase;
    if (phaseFromStep > pi) {
      phaseFromStep = 2 * pi - phaseFromStep;
    }
    
    // Generate pulse (strongest at phase = 0, decays quickly)
    // Typical step impact: 2-5 m/s² peak
    final impactMagnitude = 3.0; // m/s²
    final pulseWidth = 0.3; // radians (controls pulse sharpness)
    
    if (phaseFromStep < pulseWidth) {
      // Gaussian-like pulse
      final normalizedPhase = phaseFromStep / pulseWidth;
      final pulse = impactMagnitude * exp(-normalizedPhase * normalizedPhase * 5);
      return pulse;
    }
    
    return 0.0;
  }
  
  /// Sets walking cadence (steps per minute).
  void setCadence(double cadenceSpm) {
    _stepFrequency = cadenceSpm / 60.0;
  }
  
  /// Gets the last N samples from the ring buffer.
  List<ImuSample> getLastSamples(int count) {
    if (_sampleCount == 0) {
      return [];
    }
    
    final actualCount = count > _sampleCount ? _sampleCount : count;
    final samples = <ImuSample>[];
    
    int readIndex = (_writeIndex - 1 + bufferCapacity) % bufferCapacity;
    
    for (int i = 0; i < actualCount; i++) {
      samples.add(_ringBuffer[readIndex].copy());
      readIndex = (readIndex - 1 + bufferCapacity) % bufferCapacity;
    }
    
    return samples.reversed.toList();
  }
  
  /// Gets all samples in the ring buffer.
  List<ImuSample> getAllSamples() {
    return getLastSamples(_sampleCount);
  }
  
  /// Disposes resources.
  Future<void> dispose() async {
    await stop();
    await _sampleController.close();
  }
}

