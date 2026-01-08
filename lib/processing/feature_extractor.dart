import 'dart:async';
import 'dart:math';
import '../models/step_event.dart';
import '../models/step_features.dart';

/// Configuration for feature extraction parameters.
class FeatureExtractorConfig {
  /// Window size for impact metrics (number of steps)
  /// Default: 20
  final int impactWindowSize;
  
  /// Window size for steadiness/cadence metrics (number of intervals)
  /// Default: 18 (between 15-20)
  final int steadinessWindowSize;
  
  /// Baseline threshold for high impact detection (m/s²)
  /// Steps above this threshold are considered "high impact"
  /// Default: null (uses median as baseline)
  final double? impactBaselineThreshold;
  
  /// Whether to use jerk for impact calculation
  /// If true, uses peakJerk from StepEvent (if available)
  /// If false, uses peakValue (MVP)
  /// Default: false (use peakValue)
  final bool useJerkForImpact;
  
  const FeatureExtractorConfig({
    this.impactWindowSize = 20,
    this.steadinessWindowSize = 18,
    this.impactBaselineThreshold,
    this.useJerkForImpact = false,
  });
}

/// Extracts features from step events, computing per-step and rolling-window metrics.
/// 
/// Metrics:
/// - Impact (harshness): per-step impact, rolling median, high impact rate
/// - Steadiness (rhythm consistency): coefficient of variation of step intervals
/// - Cadence: steps per minute
class FeatureExtractor {
  final FeatureExtractorConfig config;
  
  /// Rolling window of impact values
  final List<double> _impactWindow = [];
  
  /// Rolling window of step intervals (in seconds)
  final List<double> _intervalWindow = [];
  
  /// Output stream controller
  final StreamController<StepFeatures> _featuresController = StreamController<StepFeatures>.broadcast();
  
  /// Public stream of step features
  Stream<StepFeatures> get stream => _featuresController.stream;
  
  /// Reusable StepFeatures for output
  final StepFeatures _outputFeatures = StepFeatures();
  
  /// Creates a feature extractor with the specified configuration.
  FeatureExtractor({FeatureExtractorConfig? config})
      : config = config ?? const FeatureExtractorConfig();
  
  /// Processes a step event and extracts features.
  /// 
  /// Returns StepFeatures with per-step and rolling metrics.
  /// The returned object is reused internally - call copy() if you need to store it.
  StepFeatures process(StepEvent stepEvent) {
    // Extract per-step impact
    final impactStep = _extractImpact(stepEvent);
    
    // Update rolling windows
    _updateImpactWindow(impactStep);
    _updateIntervalWindow(stepEvent);
    
    // Compute rolling metrics
    final impactMed = _computeImpactMedian();
    final impactHighRate = _computeImpactHighRate();
    final (steadiness, cadence, meanDt, stdDt) = _computeSteadinessMetrics();
    
    // Update output features
    _outputFeatures.update(
      timestamp: stepEvent.tStep,
      impact: impactStep,
      medianImpact: impactMed,
      highImpactRate: impactHighRate,
      steadinessValue: steadiness,
      cadence: cadence,
      meanInterval: meanDt,
      stdInterval: stdDt,
      window: _intervalWindow.length,
    );
    
    return _outputFeatures;
  }
  
  /// Extracts impact value from step event.
  /// 
  /// Uses rawMagnitude (actual accelerometer magnitude) for impact,
  /// which gives meaningful values even with high-pass filtering.
  /// Falls back to peakValue if rawMagnitude not available.
  double _extractImpact(StepEvent stepEvent) {
    if (config.useJerkForImpact && stepEvent.peakJerk != null) {
      // Use jerk (spikiness) for impact
      return stepEvent.peakJerk!.abs();
    } else {
      // Use raw magnitude (actual accelerometer magnitude) for impact
      // This gives meaningful values (typically 10-15 m/s²) even when
      // high-pass filter makes peakValue very small
      return stepEvent.rawMagnitude;
    }
  }
  
  /// Updates the rolling window of impact values.
  void _updateImpactWindow(double impact) {
    _impactWindow.add(impact);
    
    // Keep only last N steps
    if (_impactWindow.length > config.impactWindowSize) {
      _impactWindow.removeAt(0);
    }
  }
  
  /// Updates the rolling window of step intervals.
  void _updateIntervalWindow(StepEvent stepEvent) {
    if (stepEvent.dt != null) {
      // Convert microseconds to seconds
      final dtSeconds = stepEvent.dt! / 1000000.0;
      _intervalWindow.add(dtSeconds);
      
      // Keep only last N intervals
      if (_intervalWindow.length > config.steadinessWindowSize) {
        _intervalWindow.removeAt(0);
      }
    }
  }
  
  /// Computes median impact over rolling window.
  double? _computeImpactMedian() {
    if (_impactWindow.isEmpty) {
      return null;
    }
    
    if (_impactWindow.length == 1) {
      return _impactWindow[0];
    }
    
    final sorted = List<double>.from(_impactWindow)..sort();
    final mid = sorted.length ~/ 2;
    
    if (sorted.length.isOdd) {
      return sorted[mid];
    } else {
      // Even number of elements: average of two middle values
      return (sorted[mid - 1] + sorted[mid]) / 2.0;
    }
  }
  
  /// Computes fraction of steps with high impact.
  /// 
  /// High impact = impact > baseline_threshold
  /// If baseline_threshold is not set, uses median as baseline
  double? _computeImpactHighRate() {
    if (_impactWindow.isEmpty) {
      return null;
    }
    
    // Determine baseline threshold
    double baseline;
    if (config.impactBaselineThreshold != null) {
      baseline = config.impactBaselineThreshold!;
    } else {
      // Use median as baseline
      final median = _computeImpactMedian();
      if (median == null) {
        return null;
      }
      baseline = median;
    }
    
    // Count steps above baseline
    final highImpactCount = _impactWindow.where((impact) => impact > baseline).length;
    return highImpactCount / _impactWindow.length;
  }
  
  /// Computes steadiness and cadence metrics from step intervals.
  /// 
  /// Returns: (steadiness, cadence, meanDt, stdDt)
  /// - steadiness = std(dt) / mean(dt) (coefficient of variation)
  /// - cadence = 60 / mean(dt) (steps per minute)
  (double?, double?, double?, double?) _computeSteadinessMetrics() {
    if (_intervalWindow.isEmpty) {
      return (null, null, null, null);
    }
    
    // Compute mean
    final meanDt = _intervalWindow.reduce((a, b) => a + b) / _intervalWindow.length;
    
    // Compute standard deviation
    final variance = _intervalWindow
        .map((dt) => (dt - meanDt) * (dt - meanDt))
        .reduce((a, b) => a + b) /
        _intervalWindow.length;
    final stdDt = sqrt(variance);
    
    // Compute steadiness (coefficient of variation)
    // Lower = steadier, higher = more variable
    final steadiness = meanDt > 0 ? stdDt / meanDt : null;
    
    // Compute cadence (steps per minute)
    // cadence_spm = 60 / mean(dt) where dt is in seconds
    final cadence = meanDt > 0 ? 60.0 / meanDt : null;
    
    return (steadiness, cadence, meanDt, stdDt);
  }
  
  /// Resets the feature extractor state.
  void reset() {
    _impactWindow.clear();
    _intervalWindow.clear();
  }
  
  /// Creates a stream transformer that processes StepEvent stream into StepFeatures stream.
  /// 
  /// Usage:
  /// ```dart
  /// final featureExtractor = FeatureExtractor();
  /// final featuresStream = stepStream.transform(featureExtractor.transformer);
  /// ```
  StreamTransformer<StepEvent, StepFeatures> get transformer {
    return StreamTransformer<StepEvent, StepFeatures>.fromHandlers(
      handleData: (StepEvent input, EventSink<StepFeatures> sink) {
        final features = process(input);
        // Create a copy to avoid issues with object reuse
        sink.add(features.copy());
      },
      handleError: (error, stackTrace, sink) {
        sink.addError(error, stackTrace);
      },
      handleDone: (sink) {
        sink.close();
      },
    );
  }
  
  /// Gets current window sizes for debugging/monitoring.
  Map<String, int> getWindowSizes() {
    return {
      'impactWindow': _impactWindow.length,
      'intervalWindow': _intervalWindow.length,
    };
  }
  
  /// Disposes resources.
  Future<void> dispose() async {
    await _featuresController.close();
  }
}
