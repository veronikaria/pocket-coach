import 'package:flutter/material.dart';

/// Time spent in each smoothness zone.
class TimeInZones {
  final Duration timeInGood;
  final Duration timeInOk;
  final Duration timeInRough;

  TimeInZones({
    required this.timeInGood,
    required this.timeInOk,
    required this.timeInRough,
  });

  Duration get total => timeInGood + timeInOk + timeInRough;
}

/// Simple chart showing time spent in each smoothness zone.
class TimeInZonesChart extends StatelessWidget {
  final TimeInZones timeInZones;
  final double height;

  const TimeInZonesChart({
    super.key,
    required this.timeInZones,
    this.height = 120,
  });

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '${minutes}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final total = timeInZones.total;
    if (total.inSeconds == 0) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'No data available',
            style: TextStyle(color: Colors.grey[600]),
          ),
        ),
      );
    }

    final goodPercent = timeInZones.timeInGood.inSeconds / total.inSeconds;
    final okPercent = timeInZones.timeInOk.inSeconds / total.inSeconds;
    final roughPercent = timeInZones.timeInRough.inSeconds / total.inSeconds;

    return Container(
      height: height,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Bar chart
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: (height - 80) * goodPercent,
                        decoration: BoxDecoration(
                          color: Colors.green.withOpacity(0.6),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDuration(timeInZones.timeInGood),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                      const Text(
                        'Good',
                        style: TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: (height - 80) * okPercent,
                        decoration: BoxDecoration(
                          color: Colors.orange.withOpacity(0.6),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDuration(timeInZones.timeInOk),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.orange,
                        ),
                      ),
                      const Text(
                        'OK',
                        style: TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: (height - 80) * roughPercent,
                        decoration: BoxDecoration(
                          color: Colors.red.withOpacity(0.6),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDuration(timeInZones.timeInRough),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      ),
                      const Text(
                        'Rough',
                        style: TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

