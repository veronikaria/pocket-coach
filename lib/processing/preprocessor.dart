import 'dart:async';
import 'dart:math';
import '../models/imu_sample.dart';
import '../models/processed_sample.dart';
import '../sensors/sensor_stream.dart';

/// Preprocessing mode for accelerometer data.
enum PreprocessingMode {
  /// Option A: Magnitude-only (fastest MVP)
  /// a_mag = sqrt(ax² + ay² + az²)
  /// Includes gravity (~9.81 m/s²), but step pulses still show up.
  magnitudeOnly,
  
  /// Option B: Gravity estimation and subtraction (better)
  /// Maintains low-pass gravity estimate and subtracts it
  /// a_lin = a_raw - g_est, then lin_mag = |a_lin|
  gravitySubtraction,
}

/// Preprocesses raw IMU samples into pocket-friendly representations.
/// 
/// Converts raw accelerometer and gyroscope data into magnitudes:
/// - Accelerometer magnitude (with or without gravity)
/// - Gyroscope magnitude
/// 
/// Features:
/// - Option A (MVP): Simple magnitude calculation
/// - Option B (upgrade): Gravity estimation with low-pass filter
class Preprocessor {
  /// Current preprocessing mode
  final PreprocessingMode mode;
  
  /// Low-pass filter cutoff frequency for gravity estimation (Hz)
  /// Only used in Option B
  static const double gravityCutoffHz = 0.3;
  
  /// Sampling rate (Hz) - matches SensorStream target rate
  static double get samplingRateHz => SensorStream.targetRateHz.toDouble();
  
  /// Low-pass filter alpha coefficient for gravity estimation
  /// Computed from: alpha = dt / (dt + 1/(2*pi*fc))
  /// where dt = 1/samplingRate, fc = cutoff frequency
  static final double _gravityFilterAlpha = _computeLowPassAlpha(
    SensorStream.targetRateHz.toDouble(),
    gravityCutoffHz,
  );
  
  /// Estimated gravity vector (for Option B)
  double _gEstX = 0.0;
  double _gEstY = 0.0;
  double _gEstZ = 0.0;
  
  /// Whether gravity estimate has been initialized
  bool _gravityInitialized = false;
  
  /// Reusable ProcessedSample for output (to avoid allocations)
  final ProcessedSample _outputSample = ProcessedSample();
  
  /// Computes low-pass filter alpha coefficient.
  /// 
  /// Uses exponential moving average: y[n] = alpha * x[n] + (1 - alpha) * y[n-1]
  /// where alpha = dt / (dt + RC) and RC = 1/(2*pi*fc)
  static double _computeLowPassAlpha(double sampleRate, double cutoffHz) {
    final dt = 1.0 / sampleRate;
    final rc = 1.0 / (2 * pi * cutoffHz);
    return dt / (dt + rc);
  }
  
  /// Creates a preprocessor with the specified mode.
  Preprocessor({this.mode = PreprocessingMode.magnitudeOnly});
  
  /// Processes a single IMU sample into a ProcessedSample.
  /// 
  /// Returns a ProcessedSample with computed magnitudes.
  /// The returned sample is reused internally - call copy() if you need to store it.
  ProcessedSample process(ImuSample input) {
    // Compute gyroscope magnitude (always the same)
    final gyrMag = _computeMagnitude(input.gx, input.gy, input.gz);
    
    // Compute accelerometer magnitude based on mode
    double aMag;
    double? linMag;
    double? gEstX, gEstY, gEstZ;
    
    if (mode == PreprocessingMode.magnitudeOnly) {
      // Option A: Simple magnitude (includes gravity)
      aMag = _computeMagnitude(input.ax, input.ay, input.az);
    } else {
      // Option B: Estimate gravity and subtract it
      _updateGravityEstimate(input.ax, input.ay, input.az);
      
      // Linear acceleration (gravity removed)
      final linX = input.ax - _gEstX;
      final linY = input.ay - _gEstY;
      final linZ = input.az - _gEstZ;
      
      // Magnitudes
      aMag = _computeMagnitude(input.ax, input.ay, input.az);
      linMag = _computeMagnitude(linX, linY, linZ);
      
      // Store gravity estimate for reference
      gEstX = _gEstX;
      gEstY = _gEstY;
      gEstZ = _gEstZ;
    }
    
    // Update output sample (reuse to avoid allocation)
    _outputSample.update(
      timestamp: input.t,
      accelMagnitude: aMag,
      gyroMagnitude: gyrMag,
      linearMagnitude: linMag,
      gravityEstX: gEstX,
      gravityEstY: gEstY,
      gravityEstZ: gEstZ,
    );
    
    return _outputSample;
  }
  
  /// Updates the gravity estimate using low-pass filtering.
  /// 
  /// Uses exponential moving average (EMA) as a simple low-pass filter.
  void _updateGravityEstimate(double ax, double ay, double az) {
    if (!_gravityInitialized) {
      // Initialize with first sample
      _gEstX = ax;
      _gEstY = ay;
      _gEstZ = az;
      _gravityInitialized = true;
    } else {
      // Apply low-pass filter: y[n] = alpha * x[n] + (1 - alpha) * y[n-1]
      _gEstX = _gravityFilterAlpha * ax + (1 - _gravityFilterAlpha) * _gEstX;
      _gEstY = _gravityFilterAlpha * ay + (1 - _gravityFilterAlpha) * _gEstY;
      _gEstZ = _gravityFilterAlpha * az + (1 - _gravityFilterAlpha) * _gEstZ;
    }
  }
  
  /// Computes the magnitude (Euclidean norm) of a 3D vector.
  static double _computeMagnitude(double x, double y, double z) {
    return sqrt(x * x + y * y + z * z);
  }
  
  /// Resets the preprocessor state (useful when restarting streams).
  void reset() {
    _gravityInitialized = false;
    _gEstX = 0.0;
    _gEstY = 0.0;
    _gEstZ = 0.0;
  }
  
  /// Creates a stream transformer that processes ImuSample stream into ProcessedSample stream.
  /// 
  /// Usage:
  /// ```dart
  /// final preprocessor = Preprocessor();
  /// final processedStream = sensorStream.stream.transform(preprocessor.transformer);
  /// ```
  StreamTransformer<ImuSample, ProcessedSample> get transformer {
    return StreamTransformer<ImuSample, ProcessedSample>.fromHandlers(
      handleData: (ImuSample input, EventSink<ProcessedSample> sink) {
        final processed = process(input);
        // Create a copy to avoid issues with object reuse
        sink.add(processed.copy());
      },
      handleError: (error, stackTrace, sink) {
        sink.addError(error, stackTrace);
      },
      handleDone: (sink) {
        sink.close();
      },
    );
  }
}
