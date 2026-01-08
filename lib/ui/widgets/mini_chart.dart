import 'package:flutter/material.dart';
import 'dart:math' as math;

/// Mini chart for impact or rhythm.
class MiniChart extends StatelessWidget {
  final List<double> values;
  final String label;
  final String valueLabel; // "Low", "Med", "High" or "Good", "OK", "Rough"
  final bool isLowerBetter; // For rhythm (lower steadiness = better)
  final Color? flashColor; // Color to flash when cue happens
  final bool isFlashing; // Whether to show flash animation

  const MiniChart({
    super.key,
    required this.values,
    required this.label,
    required this.valueLabel,
    this.isLowerBetter = false,
    this.flashColor,
    this.isFlashing = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        border: isFlashing && flashColor != null
            ? Border.all(color: flashColor!, width: 3)
            : Border.all(color: Colors.grey[300]!, width: 1),
        borderRadius: BorderRadius.circular(8),
        color: isFlashing && flashColor != null
            ? flashColor!.withOpacity(0.1)
            : Colors.grey[50],
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                valueLabel,
                style: TextStyle(
                  fontSize: 11,
                  color: _getValueColor(valueLabel),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 40,
            child: CustomPaint(
              painter: _MiniChartPainter(
                values: values,
                isLowerBetter: isLowerBetter,
              ),
              child: Container(),
            ),
          ),
        ],
      ),
    );
  }

  Color _getValueColor(String label) {
    if (label.contains('Good') || label.contains('Low')) {
      return Colors.green;
    } else if (label.contains('OK') || label.contains('Med')) {
      return Colors.orange;
    } else {
      return Colors.red;
    }
  }
}

class _MiniChartPainter extends CustomPainter {
  final List<double> values;
  final bool isLowerBetter;

  _MiniChartPainter({
    required this.values,
    required this.isLowerBetter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    // Keep last 30 points for smooth display
    final displayValues = values.length > 30
        ? values.sublist(values.length - 30)
        : values;

    // Normalize values to 0-1 range
    double minVal = displayValues.reduce(math.min);
    double maxVal = displayValues.reduce(math.max);
    if (maxVal == minVal) {
      minVal = 0;
      maxVal = 1;
    }
    final range = maxVal - minVal;

    // Draw line
    final path = Path();
    bool pathStarted = false;

    for (int i = 0; i < displayValues.length; i++) {
      final normalized = range > 0
          ? (displayValues[i] - minVal) / range
          : 0.5;
      
      // Invert if lower is better (for rhythm)
      final y = isLowerBetter
          ? size.height - (normalized * size.height)
          : size.height - (normalized * size.height);

      final x = (i / (displayValues.length - 1)) * size.width;

      if (!pathStarted) {
        path.moveTo(x, y);
        pathStarted = true;
      } else {
        path.lineTo(x, y);
      }
    }

    final linePaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(_MiniChartPainter oldDelegate) {
    return values.length != oldDelegate.values.length ||
        (values.isNotEmpty && oldDelegate.values.isNotEmpty &&
            values.last != oldDelegate.values.last);
  }
}

