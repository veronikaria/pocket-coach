import 'package:flutter/material.dart';
import '../models/session_data.dart';
import 'widgets/session_timeline_chart.dart';
import 'widgets/before_after_chart.dart';
import 'widgets/time_in_zones_chart.dart';

/// Summary screen showing session results.
class SummaryScreen extends StatelessWidget {
  final Map<String, dynamic> sessionData;

  const SummaryScreen({super.key, required this.sessionData});

  @override
  Widget build(BuildContext context) {
    final cueCount = sessionData['cueCount'] as int;
    final stepCount = sessionData['stepCount'] as int? ?? 0;
    final impactLevel = sessionData['impactLevel'] ?? 'Medium';
    final impactChange = sessionData['impactChange'] ?? 0.0;
    final steadinessLevel = sessionData['steadinessLevel'] ?? 'Variable';
    final smoothnessScore = sessionData['smoothnessScore'] ?? 75;
    final SessionData? fullSessionData = sessionData['sessionData'] as SessionData?;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Session Summary'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Session Stats
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Session Stats',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Total Steps: $stepCount',
                          style: const TextStyle(fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                ),
                
                const SizedBox(height: 20),
                
                // Smoothness Score
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const Text(
                          'Smoothness Score',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          smoothnessScore.toString(),
                          style: const TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _getScoreLabel(smoothnessScore),
                      ],
                    ),
                  ),
                ),
                
                const SizedBox(height: 20),
                
                // Full Session Timeline Chart
                if (fullSessionData != null && fullSessionData.timeSeries.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Session Timeline',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SessionTimelineChart(
                            sessionData: fullSessionData,
                            smoothnessPoints: _buildTimelinePoints(fullSessionData),
                            height: 200,
                          ),
                        ],
                      ),
                    ),
                  ),
                
                if (fullSessionData != null && fullSessionData.timeSeries.isNotEmpty)
                  const SizedBox(height: 20),
                
                // Before/After Comparison
                if (fullSessionData != null && fullSessionData.timeSeries.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Before vs After',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          BeforeAfterChart(
                            data: _buildBeforeAfterData(fullSessionData),
                            height: 150,
                          ),
                        ],
                      ),
                    ),
                  ),
                
                if (fullSessionData != null && fullSessionData.timeSeries.isNotEmpty)
                  const SizedBox(height: 20),
                
                // Time in Zones
                if (fullSessionData != null && fullSessionData.timeSeries.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Time in Zones',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TimeInZonesChart(
                            timeInZones: _calculateTimeInZones(fullSessionData),
                            height: 120,
                          ),
                        ],
                      ),
                    ),
                  ),
                
                const SizedBox(height: 20),
                
                // Impact
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Impact',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Text(
                              'Harsh steps: ',
                              style: TextStyle(fontSize: 16),
                            ),
                            _buildImpactBadge(impactLevel),
                          ],
                        ),
                        if (impactChange != 0.0) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Change vs baseline: ${impactChange > 0 ? "+" : ""}${impactChange.toStringAsFixed(1)}%',
                            style: TextStyle(
                              fontSize: 14,
                              color: impactChange > 0 ? Colors.red : Colors.green,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                
                const SizedBox(height: 20),
                
                // Steadiness
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Steadiness',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Text(
                              'Rhythm: ',
                              style: TextStyle(fontSize: 16),
                            ),
                            _buildSteadinessBadge(steadinessLevel),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                
                const SizedBox(height: 20),
                
                // Cues
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Coaching',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(Icons.vibration, size: 24),
                            const SizedBox(width: 8),
                            Text(
                              'Cues delivered: $cueCount',
                              style: const TextStyle(fontSize: 16),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                
                const SizedBox(height: 40),
                
                // Back to home button
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pushNamedAndRemoveUntil(
                          context,
                          '/',
                          (route) => false,
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text(
                        'Back to Home',
                        style: TextStyle(fontSize: 18),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<TimelinePoint> _buildTimelinePoints(SessionData sessionData) {
    return sessionData.timeSeries
        .where((point) => point.smoothness != null)
        .map((point) => TimelinePoint(
              smoothness: point.smoothness!,
              timestamp: point.timestamp,
              isLowTracking: point.isLowTracking,
            ))
        .toList();
  }

  List<BeforeAfterData> _buildBeforeAfterData(SessionData sessionData) {
    if (sessionData.timeSeries.isEmpty) return [];

    final sortedPoints = sessionData.timeSeries
        .where((p) => p.impactMed != null && p.steadiness != null)
        .toList();
    
    if (sortedPoints.length < 4) return [];

    // First 25% and last 25%
    final firstQuarter = sortedPoints.sublist(0, sortedPoints.length ~/ 4);
    final lastQuarter = sortedPoints.sublist((sortedPoints.length * 3) ~/ 4);

    // Calculate averages
    final firstImpact = firstQuarter
        .where((p) => p.impactMed != null)
        .map((p) => p.impactMed!)
        .reduce((a, b) => a + b) / firstQuarter.length;
    final lastImpact = lastQuarter
        .where((p) => p.impactMed != null)
        .map((p) => p.impactMed!)
        .reduce((a, b) => a + b) / lastQuarter.length;

    final firstSteadiness = firstQuarter
        .where((p) => p.steadiness != null)
        .map((p) => p.steadiness!)
        .reduce((a, b) => a + b) / firstQuarter.length;
    final lastSteadiness = lastQuarter
        .where((p) => p.steadiness != null)
        .map((p) => p.steadiness!)
        .reduce((a, b) => a + b) / lastQuarter.length;

    return [
      BeforeAfterData(
        label: 'Impact',
        beforeValue: firstImpact,
        afterValue: lastImpact,
        unit: 'm/s²',
        isLowerBetter: true,
      ),
      BeforeAfterData(
        label: 'Rhythm',
        beforeValue: firstSteadiness,
        afterValue: lastSteadiness,
        unit: '',
        isLowerBetter: true,
      ),
    ];
  }

  TimeInZones _calculateTimeInZones(SessionData sessionData) {
    if (sessionData.timeSeries.isEmpty || sessionData.getDurationSeconds() == null) {
      return TimeInZones(
        timeInGood: Duration.zero,
        timeInOk: Duration.zero,
        timeInRough: Duration.zero,
      );
    }

    final pointsWithSmoothness = sessionData.timeSeries
        .where((p) => p.smoothness != null)
        .toList();

    if (pointsWithSmoothness.isEmpty) {
      return TimeInZones(
        timeInGood: Duration.zero,
        timeInOk: Duration.zero,
        timeInRough: Duration.zero,
      );
    }

    // Calculate time intervals
    final duration = sessionData.getDurationSeconds()!;
    final interval = duration / pointsWithSmoothness.length;

    int goodCount = 0;
    int okCount = 0;
    int roughCount = 0;

    for (final point in pointsWithSmoothness) {
      final smoothness = point.smoothness!;
      if (smoothness >= 70) {
        goodCount++;
      } else if (smoothness >= 30) {
        okCount++;
      } else {
        roughCount++;
      }
    }

    return TimeInZones(
      timeInGood: Duration(milliseconds: (goodCount * interval * 1000).round()),
      timeInOk: Duration(milliseconds: (okCount * interval * 1000).round()),
      timeInRough: Duration(milliseconds: (roughCount * interval * 1000).round()),
    );
  }

  Widget _buildImpactBadge(String level) {
    Color color;
    switch (level.toLowerCase()) {
      case 'high':
        color = Colors.red;
        break;
      case 'medium':
        color = Colors.orange;
        break;
      case 'low':
        color = Colors.green;
        break;
      default:
        color = Colors.grey;
    }
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 2),
      ),
      child: Text(
        level,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
      ),
    );
  }

  Widget _buildSteadinessBadge(String level) {
    final isSteady = level.toLowerCase() == 'steady';
    final color = isSteady ? Colors.green : Colors.orange;
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 2),
      ),
      child: Text(
        level,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
      ),
    );
  }

  Widget _getScoreLabel(int score) {
    String label;
    Color color;
    
    if (score >= 80) {
      label = 'Excellent';
      color = Colors.green;
    } else if (score >= 60) {
      label = 'Good';
      color = Colors.blue;
    } else if (score >= 40) {
      label = 'Fair';
      color = Colors.orange;
    } else {
      label = 'Needs Improvement';
      color = Colors.red;
    }
    
    return Text(
      label,
      style: TextStyle(
        fontSize: 16,
        color: color,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}
