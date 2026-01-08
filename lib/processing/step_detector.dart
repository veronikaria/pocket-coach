import 'dart:async';
import 'dart:math';
import '../models/processed_sample.dart';
import '../models/step_event.dart';
import '../sensors/sensor_stream.dart';

/// Configuration for step detection parameters.
class StepDetectorConfig {
  /// Low-pass filter cutoff frequency (Hz)
  /// Default: 5.0 Hz (keeps step pulses, removes noise)
  final double lowPassCutoffHz;
  
  /// High-pass filter cutoff frequency (Hz)
  /// Default: 0.5 Hz (removes drift)
  /// Set to null to disable high-pass filtering
  final double? highPassCutoffHz;
  
  /// Refractory period in seconds
  /// Prevents double-counting steps too close together
  /// Default: 0.28s (≈214 steps/min max)
  final double refractoryPeriodSeconds;
  
  /// Threshold multiplier for dynamic threshold
  /// threshold = mean + k * std
  /// Default: 1.0 (balanced sensitivity)
  final double thresholdMultiplier;
  
  /// Alternative: fixed margin for threshold (m/s²)
  /// If set, uses: threshold = mean + margin (ignores std)
  /// If null, uses std-based threshold
  final double? thresholdMargin;
  
  /// Window duration for running statistics (seconds)
  /// Default: 4.0 seconds
  final double statsWindowSeconds;
  
  /// Whether to use linear acceleration magnitude (linMag) instead of raw (aMag)
  /// Only works if Preprocessor is in gravitySubtraction mode
  final bool useLinearAcceleration;
  
  const StepDetectorConfig({
    this.lowPassCutoffHz = 5.0,
    this.highPassCutoffHz = 0.5,
    this.refractoryPeriodSeconds = 0.28,
    this.thresholdMultiplier = 0.7, // More sensitive (was 1.0)
    this.thresholdMargin,
    this.statsWindowSeconds = 4.0,
    this.useLinearAcceleration = false,
  });
}

/// Detects step events from accelerometer magnitude using filtering and peak detection.
/// 
/// Features:
/// - 1st-order low-pass filter (~5 Hz) to smooth signal
/// - Optional high-pass filter (~0.5 Hz) to remove drift
/// - Peak detection with refractory period (0.28s)
/// - Dynamic threshold based on running statistics
/// - Adaptive to varying pocket amplitudes
class StepDetector {
  final StepDetectorConfig config;
  
  /// Sampling rate (Hz)
  static double get samplingRateHz => SensorStream.targetRateHz.toDouble();
  
  /// Low-pass filter alpha coefficient
  late final double _lowPassAlpha;
  
  /// High-pass filter alpha coefficient (if enabled)
  late final double? _highPassAlpha;
  
  /// Refractory period in microseconds
  late final int _refractoryPeriodMicros;
  
  /// Stats window size in samples
  late final int _statsWindowSize;
  
  /// Low-pass filtered signal value
  double _lowPassValue = 0.0;
  bool _lowPassInitialized = false;
  
  /// High-pass filtered signal value
  double _highPassValue = 0.0;
  bool _highPassInitialized = false;
  
  /// Previous filtered value (for peak detection)
  double _prevFiltered = 0.0;
  double _currentFiltered = 0.0;
  
  /// Current raw magnitude (for impact calculation)
  double _currentRawMagnitude = 0.0;
  
  /// Peak detection state
  bool _isRising = false;
  double _currentPeak = 0.0;
  int _currentPeakTime = 0;
  
  /// Last detected step timestamp
  int _lastStepTime = 0;
  
  /// Running statistics for dynamic threshold
  final List<double> _statsBuffer = [];
  double _statsMean = 0.0;
  double _statsStd = 0.0;
  double _currentThreshold = 0.0;
  
  /// Previous sample timestamp (for jerk calculation)
  int _prevTimestamp = 0;
  double _prevFilteredValue = 0.0;
  
  /// Output stream controller
  final StreamController<StepEvent> _stepController = StreamController<StepEvent>.broadcast();
  
  /// Public stream of step events
  Stream<StepEvent> get stream => _stepController.stream;
  
  /// Reusable StepEvent for output
  final StepEvent _outputEvent = StepEvent();
  
  /// Computes low-pass filter alpha coefficient.
  static double _computeLowPassAlpha(double sampleRate, double cutoffHz) {
    final dt = 1.0 / sampleRate;
    final rc = 1.0 / (2 * pi * cutoffHz);
    return dt / (dt + rc);
  }
  
  /// Creates a step detector with the specified configuration.
  StepDetector({StepDetectorConfig? config})
      : config = config ?? const StepDetectorConfig() {
    // Initialize filter coefficients
    _lowPassAlpha = _computeLowPassAlpha(
      samplingRateHz,
      this.config.lowPassCutoffHz,
    );
    
    if (this.config.highPassCutoffHz != null) {
      _highPassAlpha = _computeLowPassAlpha(
        samplingRateHz,
        this.config.highPassCutoffHz!,
      );
    } else {
      _highPassAlpha = null;
    }
    
    // Initialize other constants
    _refractoryPeriodMicros = (this.config.refractoryPeriodSeconds * 1000000).round();
    _statsWindowSize = (this.config.statsWindowSeconds * samplingRateHz).round();
  }
  
  /// Processes a processed sample and detects steps.
  /// 
  /// Call this for each ProcessedSample from the preprocessor.
  /// Returns the StepEvent if a step was detected, null otherwise.
  StepEvent? process(ProcessedSample sample) {
    // Select input signal (aMag or linMag)
    final inputSignal = config.useLinearAcceleration && sample.linMag != null
        ? sample.linMag!
        : sample.aMag;
    
    // Store raw magnitude for impact calculation (always use aMag, not filtered)
    _currentRawMagnitude = sample.aMag;
    
    // Apply low-pass filter
    if (!_lowPassInitialized) {
      _lowPassValue = inputSignal;
      _lowPassInitialized = true;
    } else {
      // EMA: y[n] = alpha * x[n] + (1 - alpha) * y[n-1]
      _lowPassValue = _lowPassAlpha * inputSignal + (1 - _lowPassAlpha) * _lowPassValue;
    }
    
    // Apply high-pass filter (if enabled)
    double filteredSignal = _lowPassValue;
    final highPassAlpha = _highPassAlpha;
    if (highPassAlpha != null) {
      if (!_highPassInitialized) {
        _highPassValue = _lowPassValue;
        _highPassInitialized = true;
        // Don't set to 0.0 - use the low-pass value directly to avoid losing initial signal
        filteredSignal = _lowPassValue;
      } else {
        // High-pass: remove DC component
        // y[n] = alpha * (x[n] - x[n-1]) + (1 - alpha) * y[n-1]
        final delta = _lowPassValue - _prevFiltered;
        _highPassValue = highPassAlpha * delta + (1 - highPassAlpha) * _highPassValue;
        filteredSignal = _highPassValue;
        
        // If high-pass output is too small (signal is mostly DC), use variation directly
        // This helps when walking produces small variations around a large DC offset
        if (filteredSignal.abs() < 0.2 && _lowPassValue > 8.0) {
          // Signal has large DC component - use the variation directly (absolute value)
          // This captures step pulses even when high-pass removes too much
          filteredSignal = delta.abs();
        }
      }
    }
    
    // Fallback: if filtered signal is still too small, use low-pass directly
    // This ensures we can detect steps even when high-pass is too aggressive
    if (filteredSignal.abs() < 0.1 && _lowPassValue > 8.0) {
      // Use low-pass value centered around its mean for peak detection
      // This is a last resort when high-pass removes everything
      if (_statsBuffer.length > 10) {
        // Use deviation from mean instead of absolute value
        filteredSignal = (_lowPassValue - _statsMean).abs();
      } else {
        // Not enough stats yet, use low-pass directly
        filteredSignal = _lowPassValue;
      }
    }
    
    _prevFiltered = _lowPassValue;
    _currentFiltered = filteredSignal;
    
    // Update running statistics
    _updateStats(filteredSignal);
    
    // Update dynamic threshold
    _updateThreshold();
    
    // Detect peaks (returns event if step detected)
    final stepEvent = _detectPeak(sample.t, filteredSignal);
    
    _prevTimestamp = sample.t;
    _prevFilteredValue = filteredSignal;
    
    return stepEvent;
  }
  
  /// Updates running statistics for dynamic threshold.
  void _updateStats(double value) {
    _statsBuffer.add(value);
    
    // Keep only last N samples
    if (_statsBuffer.length > _statsWindowSize) {
      _statsBuffer.removeAt(0);
    }
    
    // Compute mean
    if (_statsBuffer.isNotEmpty) {
      _statsMean = _statsBuffer.reduce((a, b) => a + b) / _statsBuffer.length;
      
      // Compute standard deviation
      final variance = _statsBuffer
          .map((x) => (x - _statsMean) * (x - _statsMean))
          .reduce((a, b) => a + b) /
          _statsBuffer.length;
      _statsStd = sqrt(variance);
    }
  }
  
  /// Updates the dynamic threshold based on running statistics.
  void _updateThreshold() {
    if (_statsBuffer.isEmpty) {
      _currentThreshold = 0.0;
      return;
    }
    
    // Early on, use a much more lenient threshold to catch initial steps
    // This helps when the buffer hasn't fully populated yet
    final bufferFillRatio = _statsBuffer.length / _statsWindowSize;
    final adaptiveMultiplier = bufferFillRatio < 0.3 
        ? config.thresholdMultiplier * 0.5  // Much more lenient early on (was 0.8)
        : bufferFillRatio < 0.6
            ? config.thresholdMultiplier * 0.7  // Still lenient when partially filled
            : config.thresholdMultiplier;
    
    if (config.thresholdMargin != null) {
      // Use fixed margin: threshold = mean + margin
      _currentThreshold = _statsMean + config.thresholdMargin!;
    } else {
      // Use std-based: threshold = mean + k * std
      final stdBasedThreshold = _statsMean + adaptiveMultiplier * _statsStd;
      
      // If std is very small (signal is very stable), use a percentage of mean instead
      // This prevents threshold from being too low when signal has no variation
      if (_statsStd < 0.1 && _statsMean > 0.5) {
        // Use 3% of mean as minimum threshold when std is tiny (was 5%)
        final minThresholdFromMean = _statsMean * 0.03;
        _currentThreshold = stdBasedThreshold > minThresholdFromMean 
            ? stdBasedThreshold 
            : minThresholdFromMean;
      } else {
        _currentThreshold = stdBasedThreshold;
      }
      
      // Safety: ensure threshold is never negative or too close to zero
      // But make it more lenient - allow lower thresholds for quiet signals
      if (_currentThreshold < 0.05) {
        _currentThreshold = 0.05;  // Lower minimum (was 0.1)
      }
    }
  }
  
  /// Detects peaks in the filtered signal.
  /// Returns StepEvent if a step was detected, null otherwise.
  StepEvent? _detectPeak(int timestamp, double value) {
    // Check if we're rising or falling
    if (value > _prevFilteredValue) {
      // Rising - track potential peak
      if (!_isRising) {
        _isRising = true;
        _currentPeak = value;
        _currentPeakTime = timestamp;
      } else {
        // Update peak if higher
        if (value > _currentPeak) {
          _currentPeak = value;
          _currentPeakTime = timestamp;
        }
      }
    } else if (_isRising && value < _prevFilteredValue) {
      // Falling after a rise - check if this is a valid peak
      _isRising = false;
      
      // Check refractory period
      final timeSinceLastStep = timestamp - _lastStepTime;
      if (timeSinceLastStep < _refractoryPeriodMicros) {
        // Too soon, ignore
        return null;
      }
      
      // Check if peak is above threshold
      if (_currentPeak > _currentThreshold) {
        // Valid step detected!
        return _emitStep(_currentPeakTime, _currentPeak, timestamp);
      }
    }
    return null;
  }
  
  /// Emits a step event and returns it.
  StepEvent _emitStep(int peakTime, double peakValue, int currentTime) {
    // Calculate interval since last step
    int? interval;
    if (_lastStepTime > 0) {
      interval = peakTime - _lastStepTime;
    }
    
    // Calculate jerk (optional) - rate of change
    double? jerk;
    if (_prevTimestamp > 0 && interval != null) {
      final dt = (currentTime - _prevTimestamp) / 1000000.0; // seconds
      if (dt > 0) {
        jerk = (peakValue - _prevFilteredValue) / dt;
      }
    }
    
    // Update output event (include raw magnitude for impact calculation)
    _outputEvent.update(
      timestamp: peakTime,
      peak: peakValue,
      rawMag: _currentRawMagnitude,
      jerk: jerk,
      interval: interval,
      previousTimestamp: _lastStepTime > 0 ? _lastStepTime : null,
    );
    
    // Emit (create copy to avoid issues with object reuse)
    final eventCopy = _outputEvent.copy();
    _stepController.add(eventCopy);
    
    // Update last step time
    _lastStepTime = peakTime;
    
    return eventCopy;
  }
  
  /// Resets the detector state.
  void reset() {
    _lowPassInitialized = false;
    _highPassInitialized = false;
    _isRising = false;
    _lastStepTime = 0;
    _statsBuffer.clear();
    _statsMean = 0.0;
    _statsStd = 0.0;
    _currentThreshold = 0.0;
    _prevTimestamp = 0;
    _prevFilteredValue = 0.0;
    _currentRawMagnitude = 0.0;
  }
  
  /// Creates a stream transformer that processes ProcessedSample stream into StepEvent stream.
  /// 
  /// Usage:
  /// ```dart
  /// final stepDetector = StepDetector();
  /// final stepStream = processedStream.transform(stepDetector.transformer);
  /// ```
  StreamTransformer<ProcessedSample, StepEvent> get transformer {
    return StreamTransformer<ProcessedSample, StepEvent>.fromHandlers(
      handleData: (ProcessedSample input, EventSink<StepEvent> sink) {
        final stepEvent = process(input);
        if (stepEvent != null) {
          sink.add(stepEvent);
        }
      },
      handleError: (error, stackTrace, sink) {
        sink.addError(error, stackTrace);
      },
      handleDone: (sink) {
        sink.close();
      },
    );
  }
  
  /// Gets current statistics for debugging/monitoring.
  Map<String, double> getStats() {
    return {
      'mean': _statsMean,
      'std': _statsStd,
      'threshold': _currentThreshold,
      'currentValue': _currentFiltered,
      'bufferSize': _statsBuffer.length.toDouble(),
    };
  }
  
  /// Disposes resources.
  Future<void> dispose() async {
    await _stepController.close();
  }
}
