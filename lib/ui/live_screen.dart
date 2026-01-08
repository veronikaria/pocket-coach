import 'dart:async';
import 'package:flutter/material.dart';
import '../models/step_features.dart';
import '../models/cue_event.dart';
import '../models/imu_sample.dart';
import '../models/processed_sample.dart';
import '../models/trust_status.dart';
import '../core/pipeline_controller.dart';
import 'widgets/smoothness_chart.dart';
import 'widgets/mini_chart.dart';

/// Live tracking screen showing timer, tracking status, and cues.
class LiveScreen extends StatefulWidget {
  final String activityType; // 'walk' or 'run'

  const LiveScreen({super.key, required this.activityType});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  Timer? _timer;
  Timer? _devViewUpdateTimer;
  Timer? _chartUpdateTimer;
  int _elapsedSeconds = 0;
  int _cueCount = 0;
  int _totalStepCount = 0; // Track total steps detected
  String _trackingStatus = 'Initializing...';
  Color _trackingColor = Colors.grey;
  String _calibrationStatus = 'Initializing...'; // Phase 2: Calibration status
  TrustStatus? _trustStatus; // Trust/quality status
  bool _showDeveloperView = false;
  bool _showDetailView = false; // Toggle between simple and detail chart views
  
  // Chart data
  final List<SmoothnessPoint> _smoothnessData = [];
  final List<double> _impactData = [];
  final List<double> _rhythmData = [];
  
  // Flash animation for cues
  bool _isImpactFlashing = false;
  bool _isRhythmFlashing = false;
  
  // Developer view data - metrics
  double? _currentCadence;
  double? _currentImpactMed;
  double? _currentSteadiness;
  double? _impactBaseline;
  double? _steadinessBaseline;
  double _confidenceLevel = 0.0;
  int? _lastCueTime;
  
  // Developer view data - sensor data (updated every 2 seconds)
  ImuSample? _latestImuSample;
  ProcessedSample? _latestProcessedSample;
  StepFeatures? _latestStepFeatures;
  DateTime? _lastSensorUpdate;
  
  // Cached data for throttled updates
  ImuSample? _cachedImuSample;
  ProcessedSample? _cachedProcessedSample;
  StepFeatures? _cachedStepFeatures;
  double? _cachedCadence;
  double? _cachedImpactMed;
  double? _cachedSteadiness;
  double? _cachedImpactBaseline;
  double? _cachedSteadinessBaseline;
  double _cachedConfidenceLevel = 0.0;
  int? _cachedLastCueTime;
  
  // Pipeline controller
  PipelineController? _pipelineController;

  @override
  void initState() {
    super.initState();
    _startTimer();
    _startDevViewUpdateTimer();
    _startChartUpdateTimer();
    _initializePipeline();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _devViewUpdateTimer?.cancel();
    _chartUpdateTimer?.cancel();
    _pipelineController?.dispose();
    super.dispose();
  }

  /// Initializes the sensor processing pipeline.
  Future<void> _initializePipeline({bool useSimulation = false, double simulatedCadenceSpm = 108.0}) async {
    _pipelineController = PipelineController(useSimulation: useSimulation);
    
    // Set up callbacks for UI updates
    _pipelineController!.onImuSampleUpdate = (sample) {
      updateImuSample(sample);
    };
    
    _pipelineController!.onProcessedSampleUpdate = (sample) {
      updateProcessedSample(sample);
    };
    
    _pipelineController!.onStepFeaturesUpdate = (features) {
      updateStepFeatures(features);
    };
    
    _pipelineController!.onBaselineUpdate = (baseline) {
      if (mounted) {
        updateBaseline(baseline.impactMedBase, baseline.steadinessBase);
      }
    };
    
    _pipelineController!.onCueEventUpdate = (cue) {
      updateCueEvent(cue);
    };
    
    _pipelineController!.onConfidenceUpdate = (confidence) {
      _updateTrackingStatus(confidence);
    };
    
    _pipelineController!.onCalibrationStatusUpdate = (status) {
      if (mounted) {
        setState(() {
          // Use the status message, but if no steps detected, show more helpful message
          if (_totalStepCount == 0 && status.state.name == 'notStarted') {
            _calibrationStatus = 'Waiting for steps...';
          } else {
            _calibrationStatus = status.getStatusMessage();
          }
        });
      }
    };
    
    _pipelineController!.onTrustStatusUpdate = (trustStatus) {
      if (mounted) {
        setState(() {
          _trustStatus = trustStatus;
          // Update calibration status with trust message if coaching is paused
          if (trustStatus.isCoachingPaused && _calibrationStatus.contains('active')) {
            _calibrationStatus = trustStatus.message;
          }
        });
      }
    };
    
    // Start the pipeline
    final started = await _pipelineController!.start(
      simulatedCadenceSpm: useSimulation ? simulatedCadenceSpm : 108.0,
    );
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to start sensors. Please check permissions.')),
        );
      }
    }
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _elapsedSeconds++;
      });
    });
  }

  void _startDevViewUpdateTimer() {
    _devViewUpdateTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (_showDeveloperView) {
        setState(() {
          // Update UI with cached data every 2 seconds
          _latestImuSample = _cachedImuSample;
          _latestProcessedSample = _cachedProcessedSample;
          _latestStepFeatures = _cachedStepFeatures;
          _currentCadence = _cachedCadence;
          _currentImpactMed = _cachedImpactMed;
          _currentSteadiness = _cachedSteadiness;
          _impactBaseline = _cachedImpactBaseline;
          _steadinessBaseline = _cachedSteadinessBaseline;
          _confidenceLevel = _cachedConfidenceLevel;
          _lastCueTime = _cachedLastCueTime;
          _lastSensorUpdate = DateTime.now();
        });
      }
    });
  }

  void _startChartUpdateTimer() {
    _chartUpdateTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      // Update chart data every 2 seconds
      // Use cached values that are updated from the pipeline
      final impactMed = _cachedImpactMed;
      final steadiness = _cachedSteadiness;
      final impactBaseline = _cachedImpactBaseline;
      final steadinessBaseline = _cachedSteadinessBaseline;
      
      // Calculate smoothness if we have baseline, otherwise use a default/estimated value
      if (impactMed != null && steadiness != null) {
        double smoothness;
        
        if (impactBaseline != null && steadinessBaseline != null) {
          // Temporarily set current values for smoothness calculation
          final oldImpactMed = _currentImpactMed;
          final oldSteadiness = _currentSteadiness;
          final oldImpactBaseline = _impactBaseline;
          final oldSteadinessBaseline = _steadinessBaseline;
          
          _currentImpactMed = impactMed;
          _currentSteadiness = steadiness;
          _impactBaseline = impactBaseline;
          _steadinessBaseline = steadinessBaseline;
          
          smoothness = _calculateSmoothnessScore().toDouble();
          
          // Restore old values
          _currentImpactMed = oldImpactMed;
          _currentSteadiness = oldSteadiness;
          _impactBaseline = oldImpactBaseline;
          _steadinessBaseline = oldSteadinessBaseline;
        } else {
          // No baseline yet - use a simple estimate based on raw values
          // Assume lower impact and steadiness = better (rough estimate)
          // This gives a rough smoothness score until baseline is established
          final estimatedImpact = impactMed < 1.0 ? 80.0 : impactMed < 2.0 ? 60.0 : 40.0;
          final estimatedSteadiness = steadiness < 0.3 ? 80.0 : steadiness < 0.5 ? 60.0 : 40.0;
          smoothness = (estimatedImpact + estimatedSteadiness) / 2.0;
        }
        
        final timestamp = DateTime.now().millisecondsSinceEpoch * 1000; // microseconds
        
        setState(() {
          _smoothnessData.add(SmoothnessPoint(
            value: smoothness,
            timestamp: timestamp,
            hasCue: false, // Will be set when cue happens
          ));
          
          // Keep last 3 minutes of data (90 points at 2s intervals)
          if (_smoothnessData.length > 90) {
            _smoothnessData.removeAt(0);
          }
          
          // Update impact and rhythm data
          _impactData.add(impactMed);
          if (_impactData.length > 30) {
            _impactData.removeAt(0);
          }
          
          _rhythmData.add(steadiness);
          if (_rhythmData.length > 30) {
            _rhythmData.removeAt(0);
          }
        });
      }
    });
  }

  String _formatTime(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${secs.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}';
  }

  void _updateTrackingStatus(double confidence) {
    // Cache confidence for developer view
    _cachedConfidenceLevel = confidence;
    
    // Update tracking status immediately (this is important for main UI)
    setState(() {
      _confidenceLevel = confidence;
      
      // More conservative thresholds - require better confidence to show "Good"
      // This ensures progression through "Fair" before reaching "Good"
      if (_totalStepCount >= 20) {
        // With many steps, require good confidence for "Good"
        if (confidence > 0.5) {
          _trackingStatus = 'Good';
          _trackingColor = Colors.green;
        } else if (confidence > 0.3) {
          _trackingStatus = 'Fair';
          _trackingColor = Colors.orange;
        } else {
          _trackingStatus = 'Low';
          _trackingColor = Colors.red;
        }
      } else if (_totalStepCount >= 10) {
        // With moderate steps, require good confidence
        if (confidence > 0.4) {
          _trackingStatus = 'Good';
          _trackingColor = Colors.green;
        } else if (confidence > 0.25) {
          _trackingStatus = 'Fair';
          _trackingColor = Colors.orange;
        } else {
          _trackingStatus = 'Low';
          _trackingColor = Colors.red;
        }
      } else if (_totalStepCount >= 3) {
        // With few steps, be more conservative
        if (confidence > 0.35) {
          _trackingStatus = 'Good';
          _trackingColor = Colors.green;
        } else if (confidence > 0.2) {
          _trackingStatus = 'Fair';
          _trackingColor = Colors.orange;
        } else {
          _trackingStatus = 'Low';
          _trackingColor = Colors.red;
        }
      } else {
        // Early in session or no steps yet - use confidence
        if (confidence > 0.6) {
          _trackingStatus = 'Good';
          _trackingColor = Colors.green;
        } else if (confidence > 0.2) {
          _trackingStatus = 'Fair';
          _trackingColor = Colors.orange;
        } else {
          _trackingStatus = 'Low';
          _trackingColor = Colors.red;
        }
      }
    });
  }

  /// Updates IMU sample data (called from sensor stream).
  /// Caches data but doesn't update UI immediately (throttled to 2 seconds).
  void updateImuSample(ImuSample sample) {
    // Cache the data (no setState - will update on timer)
    _cachedImuSample = sample.copy();
  }

  /// Updates processed sample data (called from preprocessor stream).
  /// Caches data but doesn't update UI immediately (throttled to 2 seconds).
  void updateProcessedSample(ProcessedSample sample) {
    // Cache the data (no setState - will update on timer)
    _cachedProcessedSample = sample.copy();
  }

  /// Updates step features data (called from feature extractor stream).
  /// Caches data but doesn't update UI immediately (throttled to 2 seconds).
  void updateStepFeatures(StepFeatures features) {
    // Increment total step count
    _totalStepCount++;
    
    // Cache the data (no setState - will update on timer)
    _cachedStepFeatures = features.copy();
    _cachedCadence = features.cadenceSpm;
    _cachedImpactMed = features.impactMed;
    _cachedSteadiness = features.steadiness;
  }

  /// Updates baseline data (called from baseline learner).
  /// Caches data but doesn't update UI immediately (throttled to 2 seconds).
  void updateBaseline(double impactBase, double steadinessBase) {
    // Cache the data (no setState - will update on timer)
    _cachedImpactBaseline = impactBase;
    _cachedSteadinessBaseline = steadinessBase;
  }

  /// Updates cue event (called from cue engine stream).
  /// Updates immediately since cues are important events.
  void updateCueEvent(CueEvent cue) {
    // Log for debugging
    print('Cue event received: ${cue.type} at ${cue.timestamp} - reason: ${cue.reason}');
    
    final cueType = cue.type == CueType.impact ? 'impact' : 'steadiness';
    
    setState(() {
      _cueCount++;
      _cachedLastCueTime = DateTime.now().millisecondsSinceEpoch;
      _lastCueTime = _cachedLastCueTime;
      
      // Mark the last smoothness point with a cue
      if (_smoothnessData.isNotEmpty) {
        _smoothnessData[_smoothnessData.length - 1] = SmoothnessPoint(
          value: _smoothnessData.last.value,
          timestamp: _smoothnessData.last.timestamp,
          hasCue: true,
          cueType: cueType,
        );
      }
      
      // Flash the relevant chart
      if (cue.type == CueType.impact) {
        _isImpactFlashing = true;
        Future.delayed(const Duration(seconds: 1), () {
          if (mounted) {
            setState(() {
              _isImpactFlashing = false;
            });
          }
        });
      } else {
        _isRhythmFlashing = true;
        Future.delayed(const Duration(seconds: 1), () {
          if (mounted) {
            setState(() {
              _isRhythmFlashing = false;
            });
          }
        });
      }
    });
    
    // Show a visual indicator that a cue happened (for debugging)
    // This helps verify the cue was triggered even if haptics don't work
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Cue: ${cue.type == CueType.impact ? "Soften steps" : "Steady rhythm"}'),
        duration: const Duration(seconds: 1),
        backgroundColor: Colors.blue,
      ),
    );
  }

  Future<void> _stopSession() async {
    _timer?.cancel();
    
    // Stop sensor pipeline and save session
    // This will save the session and return the data
    await _pipelineController?.stop();
    
    // Get session data AFTER stopping (stop() now returns it)
    final sessionData = _pipelineController?.getLastSessionData();
    
    // Get baseline for summary
    final baseline = _pipelineController?.getBaseline();
    double impactChange = 0.0;
    if (baseline != null && _currentImpactMed != null && baseline.impactMedBase > 0.001) {
      // Avoid division by zero or very small baseline
      impactChange = ((_currentImpactMed! / baseline.impactMedBase - 1) * 100);
      // Clamp to reasonable range to avoid infinity
      impactChange = impactChange.clamp(-1000.0, 1000.0);
    }
    
    Navigator.pushReplacementNamed(context, '/summary', arguments: {
      'duration': _elapsedSeconds,
      'cueCount': _cueCount,
      'stepCount': _totalStepCount,
      'activityType': widget.activityType,
      'impactLevel': _getImpactLevel(),
      'impactChange': impactChange,
      'steadinessLevel': _getSteadinessLevel(),
      'smoothnessScore': _calculateSmoothnessScore(),
      'sessionData': sessionData, // Pass full session data for charts
    });
  }
  
  String _getImpactLevel() {
    if (_currentImpactMed == null || _impactBaseline == null) {
      return 'Medium';
    }
    final ratio = _currentImpactMed! / _impactBaseline!;
    if (ratio > 1.25) {
      return 'High';
    } else if (ratio < 0.9) {
      return 'Low';
    }
    return 'Medium';
  }
  
  String _getSteadinessLevel() {
    if (_currentSteadiness == null || _steadinessBaseline == null) {
      return 'Variable';
    }
    final ratio = _currentSteadiness! / _steadinessBaseline!;
    if (ratio > 1.30) {
      return 'Variable';
    }
    return 'Steady';
  }
  
  int _calculateSmoothnessScore() {
    // Simple scoring: lower impact and steadiness = higher score
    int score = 100;
    
    if (_currentImpactMed != null && _impactBaseline != null) {
      final impactRatio = _currentImpactMed! / _impactBaseline!;
      if (impactRatio > 1.25) {
        score -= 30; // High impact penalty
      } else if (impactRatio > 1.1) {
        score -= 15; // Medium impact penalty
      }
    }
    
    if (_currentSteadiness != null && _steadinessBaseline != null) {
      final steadinessRatio = _currentSteadiness! / _steadinessBaseline!;
      if (steadinessRatio > 1.30) {
        score -= 25; // Bad steadiness penalty
      } else if (steadinessRatio > 1.15) {
        score -= 10; // Medium steadiness penalty
      }
    }
    
    return score.clamp(0, 100);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.activityType == 'simulate' 
            ? '🧪 Test Mode (Simulated)'
            : '${widget.activityType == 'walk' ? 'Walking' : 'Running'} Session'
        ),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          // Hidden developer view toggle (tap 7 times on title)
          GestureDetector(
            onTap: () {
              // Simple tap counter for developer mode
              // In production, use a proper gesture detector
            },
            child: IconButton(
              icon: const Icon(Icons.bug_report),
              onPressed: () {
                setState(() {
                  _showDeveloperView = !_showDeveloperView;
                });
              },
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Timer
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  Text(
                    _formatTime(_elapsedSeconds),
                    style: const TextStyle(
                      fontSize: 64,
                      fontWeight: FontWeight.bold,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: _trackingColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Tracking: $_trackingStatus',
                        style: TextStyle(
                          fontSize: 18,
                          color: _trackingColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Phase 2: Calibration status / Trust status
                  if (_trustStatus != null && _trustStatus!.isCoachingPaused)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.orange.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.orange, width: 1),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.info_outline, size: 16, color: Colors.orange),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _trustStatus!.message,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.orange,
                                fontWeight: FontWeight.w500,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Text(
                      _calibrationStatus,
                      style: TextStyle(
                        fontSize: 14,
                        color: _calibrationStatus.contains('active') 
                            ? Colors.green 
                            : _calibrationStatus.contains('messy') || 
                              _calibrationStatus.contains('paused') ||
                              _calibrationStatus.contains('bouncing')
                                ? Colors.orange
                                : Colors.grey,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                ],
              ),
            ),
            
            // Session state indicators
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildStateIndicator(
                    'Tracking',
                    _trackingStatus,
                    _trackingColor,
                  ),
                  if (_currentCadence != null)
                    _buildStateIndicator(
                      'Cadence',
                      '${_currentCadence!.toStringAsFixed(0)} spm',
                      Colors.blue,
                    ),
                  _buildStateIndicator(
                    'Coaching',
                    _calibrationStatus.contains('active') 
                        ? 'Active' 
                        : _calibrationStatus.contains('Learning') 
                            ? 'Learning' 
                            : 'Paused',
                    _calibrationStatus.contains('active') 
                        ? Colors.green 
                        : Colors.orange,
                  ),
                ],
              ),
            ),
            
            // Charts section - tap to toggle detail view
            // Use Flexible when developer view is shown, Expanded otherwise
            _showDeveloperView
                ? Flexible(
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _showDetailView = !_showDetailView;
                        });
                      },
                      child: Container(
                        color: Colors.transparent,
                        child: _showDetailView ? _buildDetailView() : _buildSimpleView(),
                      ),
                    ),
                  )
                : Expanded(
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _showDetailView = !_showDetailView;
                        });
                      },
                      child: Container(
                        color: Colors.transparent,
                        child: _showDetailView ? _buildDetailView() : _buildSimpleView(),
                      ),
                    ),
                  ),
            
            // Cues count
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.vibration, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Cues: $_cueCount',
                    style: const TextStyle(fontSize: 16),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    'Tap chart to ${_showDetailView ? "simplify" : "expand"}',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
            
            // Developer view (expandable)
            if (_showDeveloperView)
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(
                    maxHeight: 300,
                  ),
                  child: _buildDeveloperView(),
                ),
              ),
            
            // Stop button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _stopSession,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text(
                    'Stop Session',
                    style: TextStyle(fontSize: 18),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeveloperView() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey[400]!),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Developer View',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (_lastSensorUpdate != null)
                  Text(
                    'Updated: ${DateTime.now().difference(_lastSensorUpdate!).inSeconds}s ago',
                    style: const TextStyle(fontSize: 10, color: Colors.grey),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            
            // Metrics Section
            _buildSectionHeader('Metrics'),
            _buildDevRow('Total Steps', '$_totalStepCount', 'steps'),
            _buildDevRow('Cadence', _currentCadence?.toStringAsFixed(1) ?? 'N/A', 'spm'),
            _buildDevRow('Impact Med', _currentImpactMed?.toStringAsFixed(2) ?? 'N/A', 'm/s²'),
            if (_impactBaseline != null)
              _buildDevRow('Impact Base', _impactBaseline!.toStringAsFixed(2), 'm/s²'),
            if (_currentImpactMed != null && _impactBaseline != null)
              _buildDevRow(
                'Impact vs Base',
                '${((_currentImpactMed! / _impactBaseline! - 1) * 100).toStringAsFixed(1)}%',
                '',
              ),
            _buildDevRow('Steadiness', _currentSteadiness?.toStringAsFixed(3) ?? 'N/A', ''),
            if (_steadinessBaseline != null)
              _buildDevRow('Steady Base', _steadinessBaseline!.toStringAsFixed(3), ''),
            if (_currentSteadiness != null && _steadinessBaseline != null)
              _buildDevRow(
                'Steady vs Base',
                '${((_currentSteadiness! / _steadinessBaseline! - 1) * 100).toStringAsFixed(1)}%',
                '',
              ),
            _buildDevRow('Confidence', (_confidenceLevel * 100).toStringAsFixed(1), '%'),
            if (_lastCueTime != null)
              _buildDevRow(
                'Last Cue',
                '${((DateTime.now().millisecondsSinceEpoch - _lastCueTime!) / 1000).toStringAsFixed(1)}s ago',
                '',
              ),
            
            const SizedBox(height: 16),
            
            // Raw IMU Data Section
            _buildSectionHeader('Raw IMU Data'),
            if (_latestImuSample != null) ...[
              _buildDevRow('Timestamp', '${_latestImuSample!.t / 1000}', 'ms'),
              _buildDevRow('Accel X', _latestImuSample!.ax.toStringAsFixed(3), 'm/s²'),
              _buildDevRow('Accel Y', _latestImuSample!.ay.toStringAsFixed(3), 'm/s²'),
              _buildDevRow('Accel Z', _latestImuSample!.az.toStringAsFixed(3), 'm/s²'),
              _buildDevRow('Gyro X', _latestImuSample!.gx.toStringAsFixed(3), 'rad/s'),
              _buildDevRow('Gyro Y', _latestImuSample!.gy.toStringAsFixed(3), 'rad/s'),
              _buildDevRow('Gyro Z', _latestImuSample!.gz.toStringAsFixed(3), 'rad/s'),
            ] else
              _buildDevRow('IMU Data', 'No data', ''),
            
            const SizedBox(height: 16),
            
            // Processed Data Section
            _buildSectionHeader('Processed Data'),
            if (_latestProcessedSample != null) ...[
              _buildDevRow('Timestamp', '${_latestProcessedSample!.t / 1000}', 'ms'),
              _buildDevRow('Accel Mag', _latestProcessedSample!.aMag.toStringAsFixed(3), 'm/s²'),
              _buildDevRow('Gyro Mag', _latestProcessedSample!.gyrMag.toStringAsFixed(3), 'rad/s'),
              if (_latestProcessedSample!.linMag != null)
                _buildDevRow('Linear Mag', _latestProcessedSample!.linMag!.toStringAsFixed(3), 'm/s²'),
              if (_latestProcessedSample!.gEstX != null) ...[
                _buildDevRow('Gravity Est X', _latestProcessedSample!.gEstX!.toStringAsFixed(3), 'm/s²'),
                _buildDevRow('Gravity Est Y', _latestProcessedSample!.gEstY!.toStringAsFixed(3), 'm/s²'),
                _buildDevRow('Gravity Est Z', _latestProcessedSample!.gEstZ!.toStringAsFixed(3), 'm/s²'),
              ],
            ] else
              _buildDevRow('Processed Data', 'No data', ''),
            
            const SizedBox(height: 16),
            
            // Step Features Section
            _buildSectionHeader('Step Features'),
            if (_latestStepFeatures != null) ...[
              _buildDevRow('Step Timestamp', '${_latestStepFeatures!.tStep / 1000}', 'ms'),
              _buildDevRow('Impact Step', _latestStepFeatures!.impactStep.toStringAsFixed(3), 'm/s²'),
              if (_latestStepFeatures!.impactMed != null)
                _buildDevRow('Impact Median', _latestStepFeatures!.impactMed!.toStringAsFixed(3), 'm/s²'),
              if (_latestStepFeatures!.impactHighRate != null)
                _buildDevRow('Impact High Rate', '${(_latestStepFeatures!.impactHighRate! * 100).toStringAsFixed(1)}%', ''),
              if (_latestStepFeatures!.steadiness != null)
                _buildDevRow('Steadiness', _latestStepFeatures!.steadiness!.toStringAsFixed(4), ''),
              if (_latestStepFeatures!.cadenceSpm != null)
                _buildDevRow('Cadence', _latestStepFeatures!.cadenceSpm!.toStringAsFixed(1), 'spm'),
              if (_latestStepFeatures!.meanDt != null)
                _buildDevRow('Mean Interval', _latestStepFeatures!.meanDt!.toStringAsFixed(3), 's'),
              if (_latestStepFeatures!.stdDt != null)
                _buildDevRow('Std Interval', _latestStepFeatures!.stdDt!.toStringAsFixed(4), 's'),
              _buildDevRow('Window Size', '${_latestStepFeatures!.windowSize}', 'steps'),
            ] else
              _buildDevRow('Step Features', 'No data', ''),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: Colors.blue,
        ),
      ),
    );
  }

  Widget _buildDevRow(String label, String value, String unit) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 14),
          ),
          Text(
            '$value $unit',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStateIndicator(String label, String value, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Colors.grey[600]),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildSimpleView() {
    final isTrackingLow = _trackingStatus == 'Low';
    
    return Opacity(
      opacity: isTrackingLow ? 0.5 : 1.0,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text(
              'Smoothness',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Expanded(
            child: SmoothnessChart(
              dataPoints: _smoothnessData,
              height: double.infinity,
              windowSeconds: 180, // 3 minutes
            ),
          ),
          if (isTrackingLow)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(
                'Tracking quality is low - data may be unreliable',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.orange[700],
                  fontStyle: FontStyle.italic,
                ),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailView() {
    final isTrackingLow = _trackingStatus == 'Low';
    
    return Opacity(
      opacity: isTrackingLow ? 0.5 : 1.0,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text(
              'Smoothness',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          // Main smoothness chart
          Expanded(
            flex: 2,
            child: SmoothnessChart(
              dataPoints: _smoothnessData,
              height: double.infinity,
              windowSeconds: 180, // 3 minutes
            ),
          ),
          const SizedBox(height: 16),
          // Mini charts
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              children: [
                Expanded(
                  child: MiniChart(
                    values: _impactData,
                    label: 'Impact',
                    valueLabel: _getImpactLabel(),
                    isLowerBetter: false,
                    flashColor: Colors.blue,
                    isFlashing: _isImpactFlashing,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MiniChart(
                    values: _rhythmData,
                    label: 'Rhythm',
                    valueLabel: _getRhythmLabel(),
                    isLowerBetter: true,
                    flashColor: Colors.purple,
                    isFlashing: _isRhythmFlashing,
                  ),
                ),
              ],
            ),
          ),
          if (isTrackingLow)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(
                'Tracking quality is low - data may be unreliable',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.orange[700],
                  fontStyle: FontStyle.italic,
                ),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }

  String _getImpactLabel() {
    if (_currentImpactMed == null || _impactBaseline == null) {
      return 'Med';
    }
    final ratio = _currentImpactMed! / _impactBaseline!;
    if (ratio > 1.25) {
      return 'High';
    } else if (ratio < 0.9) {
      return 'Low';
    }
    return 'Med';
  }

  String _getRhythmLabel() {
    if (_currentSteadiness == null || _steadinessBaseline == null) {
      return 'OK';
    }
    final ratio = _currentSteadiness! / _steadinessBaseline!;
    if (ratio > 1.30) {
      return 'Rough';
    } else if (ratio < 1.10) {
      return 'Good';
    }
    return 'OK';
  }
}
