import 'dart:async';
import '../sensors/sensor_stream.dart';
import '../sensors/simulated_sensor_stream.dart';
import '../processing/preprocessor.dart';
import '../processing/step_detector.dart';
import '../processing/feature_extractor.dart';
import '../processing/baseline_learner.dart';
import '../coaching/cue_engine.dart';
import '../storage/session_store.dart';
import '../models/imu_sample.dart';
import '../models/processed_sample.dart';
import '../models/step_event.dart';
import '../models/step_features.dart';
import '../models/cue_event.dart';
import '../models/baseline_data.dart';
import '../models/calibration_state.dart';
import '../models/trust_status.dart';
import '../models/session_data.dart';

/// Controller that manages the entire sensor processing pipeline.
/// 
/// Connects all modules together:
/// SensorStream → Preprocessor → StepDetector → FeatureExtractor 
/// → BaselineLearner → CueEngine → SessionStore
class PipelineController {
  /// Whether to use simulated sensor data (for testing)
  final bool useSimulation;
  
  // Pipeline components
  SensorStream? _sensorStream;
  SimulatedSensorStream? _simulatedSensorStream;
  
  /// Gets the active sensor stream (real or simulated)
  dynamic get _activeSensorStream => useSimulation ? _simulatedSensorStream : _sensorStream;
  final Preprocessor _preprocessor = Preprocessor();
  final StepDetector _stepDetector = StepDetector();
  final FeatureExtractor _featureExtractor = FeatureExtractor();
  final BaselineLearner _baselineLearner = BaselineLearner();
  final CueEngine _cueEngine = CueEngine();
  final SessionStore _sessionStore = SessionStore();
  
  // Latest data for UI updates
  ImuSample? _latestImuSample;
  ProcessedSample? _latestProcessedSample;
  StepEvent? _latestStepEvent;
  StepFeatures? _latestStepFeatures;
  
  // Stream subscriptions
  StreamSubscription<ImuSample>? _imuSubscription;
  StreamSubscription<ProcessedSample>? _processedSubscription;
  StreamSubscription<StepEvent>? _stepSubscription;
  StreamSubscription<StepFeatures>? _featuresSubscription;
  StreamSubscription<BaselineData>? _baselineSubscription;
  StreamSubscription<CueEvent>? _cueSubscription;
  
  // Callbacks for UI updates
  Function(ImuSample)? onImuSampleUpdate;
  Function(ProcessedSample)? onProcessedSampleUpdate;
  Function(StepEvent)? onStepEventUpdate;
  Function(StepFeatures)? onStepFeaturesUpdate;
  Function(BaselineData)? onBaselineUpdate;
  Function(CueEvent)? onCueEventUpdate;
  Function(double)? onConfidenceUpdate;
  Function(CalibrationStatus)? onCalibrationStatusUpdate;
  Function(TrustStatus)? onTrustStatusUpdate;
  
  // Internal flag to track if controller is mounted (for callbacks)
  bool mounted = true;
  
  /// Creates a pipeline controller.
  /// 
  /// [useSimulation] - If true, uses simulated sensor data instead of real sensors
  PipelineController({this.useSimulation = false}) {
    if (useSimulation) {
      _simulatedSensorStream = SimulatedSensorStream();
    } else {
      _sensorStream = SensorStream();
    }
  }
  
  /// Starts the pipeline.
  Future<bool> start({double simulatedCadenceSpm = 108.0}) async {
    try {
      // Initialize session store
      await _sessionStore.initialize();
      
      // Start sensor stream (real or simulated)
      bool sensorStarted;
      if (useSimulation) {
        sensorStarted = await _simulatedSensorStream!.start(cadenceSpm: simulatedCadenceSpm);
      } else {
        sensorStarted = await _sensorStream!.start();
      }
      
      if (!sensorStarted) {
        return false;
      }
      
      // Start session
      final startTime = DateTime.now().microsecondsSinceEpoch;
      await _sessionStore.startSession(startTime);
      
      // Connect pipeline: SensorStream → Preprocessor
      _imuSubscription = _activeSensorStream.stream.listen((imuSample) {
        _latestImuSample = imuSample;
        onImuSampleUpdate?.call(imuSample);
      });
      
      // Connect: SensorStream → Preprocessor → StepDetector → FeatureExtractor
      final processedStream = _activeSensorStream.stream.transform(_preprocessor.transformer);
      _processedSubscription = processedStream.listen((processed) {
        _latestProcessedSample = processed;
        onProcessedSampleUpdate?.call(processed);
        _sessionStore.recordProcessedSample(processed);
      });
      
      // Connect: ProcessedSample → StepDetector
      final stepStream = processedStream.transform(_stepDetector.transformer);
      _stepSubscription = stepStream.listen((stepEvent) {
        _latestStepEvent = stepEvent;
        onStepEventUpdate?.call(stepEvent);
      });
      
      // Connect: StepEvent → FeatureExtractor
      final featuresStream = stepStream.transform(_featureExtractor.transformer);
      _featuresSubscription = featuresStream.listen((features) async {
        _latestStepFeatures = features;
        onStepFeaturesUpdate?.call(features);
        _sessionStore.recordStepFeature(features);
        
        // Get gyro magnitude for quality detection
        final gyroMag = _latestProcessedSample?.gyrMag;
        
        // Process through baseline learner (with gyro for quality detection)
        final baselineEstablished = _baselineLearner.process(features, gyroMagnitude: gyroMag);
        if (baselineEstablished) {
          final baseline = _baselineLearner.getBaseline();
          _cueEngine.setBaseline(baseline);
          _sessionStore.setBaseline(baseline);
          onBaselineUpdate?.call(baseline);
        }
        
        // Process through cue engine FIRST (this updates step history)
        // This must happen before getting confidence, so history is populated
        await _cueEngine.process(
          features,
          _latestProcessedSample,
          _latestStepEvent,
          isCalibrationActive: _baselineLearner.isCoachingActive,
        );
        
        // Now get confidence AFTER history has been updated
        final confidence = _cueEngine.getConfidenceScore();
        _baselineLearner.updateConfidence(confidence);
        onConfidenceUpdate?.call(confidence);
        
        // Get calibration status
        final calibrationStatus = _baselineLearner.getCalibrationStatus();
        onCalibrationStatusUpdate?.call(calibrationStatus);
      });
      
      // Listen to calibration status updates
      _baselineLearner.statusStream.listen((status) {
        if (mounted) {
          onCalibrationStatusUpdate?.call(status);
        }
      });
      
      // Listen to cue events
      _cueSubscription = _cueEngine.stream.listen((cueEvent) {
        if (mounted) {
          onCueEventUpdate?.call(cueEvent);
        }
        _sessionStore.recordCueEvent(cueEvent);
      });
      
      // Listen to baseline updates
      _baselineSubscription = _baselineLearner.stream.listen((baseline) {
        if (mounted) {
          onBaselineUpdate?.call(baseline);
        }
      });
      
      // Listen to trust status updates
      _cueEngine.trustStream.listen((trustStatus) {
        if (mounted) {
          onTrustStatusUpdate?.call(trustStatus);
        }
      });
      
      return true;
    } catch (e) {
      print('PipelineController error: $e');
      return false;
    }
  }
  
  /// Stops the pipeline.
  Future<void> stop() async {
    await _imuSubscription?.cancel();
    await _processedSubscription?.cancel();
    await _stepSubscription?.cancel();
    await _featuresSubscription?.cancel();
    await _baselineSubscription?.cancel();
    await _cueSubscription?.cancel();
    
    if (useSimulation) {
      await _simulatedSensorStream?.stop();
    } else {
      await _sensorStream?.stop();
    }
    
    // End session and get the session data before it's cleared
    final endTime = DateTime.now().microsecondsSinceEpoch;
    _lastSessionData = await _sessionStore.endSession(endTime);
  }
  
  /// Last session data (set after stop() is called)
  SessionData? _lastSessionData;
  
  /// Gets the last session data (available after stop() is called).
  SessionData? getLastSessionData() {
    return _lastSessionData;
  }
  
  /// Gets latest data for debugging.
  Map<String, dynamic> getLatestData() {
    return {
      'imuSample': _latestImuSample,
      'processedSample': _latestProcessedSample,
      'stepEvent': _latestStepEvent,
      'stepFeatures': _latestStepFeatures,
    };
  }
  
  /// Gets the baseline if available.
  BaselineData? getBaseline() {
    return _baselineLearner.getBaseline();
  }
  
  /// Gets confidence score.
  double getConfidenceScore() {
    return _cueEngine.getConfidenceScore();
  }
  
  /// Gets the current session data.
  SessionData? getSessionData() {
    return _sessionStore.getCurrentSession();
  }
  
  /// Disposes all resources.
  Future<void> dispose() async {
    mounted = false;
    await stop();
    if (useSimulation) {
      await _simulatedSensorStream?.dispose();
    } else {
      await _sensorStream?.dispose();
    }
    await _featureExtractor.dispose();
    await _baselineLearner.dispose();
    await _cueEngine.dispose();
  }
}
