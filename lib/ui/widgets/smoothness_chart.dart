import 'package:flutter/material.dart';

/// Data point for smoothness chart.
class SmoothnessPoint {
  final double value; // 0-100
  final int timestamp; // microseconds
  final bool hasCue; // Whether a cue happened at this point
  final String? cueType; // 'impact' or 'steadiness'

  SmoothnessPoint({
    required this.value,
    required this.timestamp,
    this.hasCue = false,
    this.cueType,
  });
}

/// Main smoothness strip chart widget.
class SmoothnessChart extends StatelessWidget {
  final List<SmoothnessPoint> dataPoints;
  final double height;
  final int windowSeconds; // How many seconds to show (e.g., 180 for 3 minutes)

  const SmoothnessChart({
    super.key,
    required this.dataPoints,
    this.height = 120,
    this.windowSeconds = 180,
  });

  @override
  Widget build(BuildContext context) {
    if (dataPoints.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Waiting for data...',
            style: TextStyle(color: Colors.grey[600]),
          ),
        ),
      );
    }

    // Filter to last N seconds
    final now = dataPoints.last.timestamp;
    final windowStart = now - (windowSeconds * 1000000);
    final visiblePoints = dataPoints
        .where((p) => p.timestamp >= windowStart)
        .toList();

    if (visiblePoints.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Collecting data...',
            style: TextStyle(color: Colors.grey[600]),
          ),
        ),
      );
    }

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: CustomPaint(
        painter: _SmoothnessChartPainter(
          points: visiblePoints,
          windowStart: windowStart,
          windowEnd: now,
        ),
        child: Container(),
      ),
    );
  }
}

class _SmoothnessChartPainter extends CustomPainter {
  final List<SmoothnessPoint> points;
  final int windowStart;
  final int windowEnd;

  _SmoothnessChartPainter({
    required this.points,
    required this.windowStart,
    required this.windowEnd,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final windowDuration = (windowEnd - windowStart) / 1000000.0; // seconds

    // Define zones
    final goodZoneTop = size.height * 0.3; // Top 30% = Good
    final okZoneTop = size.height * 0.7; // 30-70% = OK
    // Bottom 30% = Rough

    // Draw zone backgrounds
    final goodPaint = Paint()..color = Colors.green.withOpacity(0.1);
    final okPaint = Paint()..color = Colors.orange.withOpacity(0.1);
    final roughPaint = Paint()..color = Colors.red.withOpacity(0.1);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, goodZoneTop),
      goodPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, goodZoneTop, size.width, okZoneTop - goodZoneTop),
      okPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, okZoneTop, size.width, size.height - okZoneTop),
      roughPaint,
    );

    // Draw zone labels
    final textStyle = TextStyle(
      fontSize: 10,
      color: Colors.grey[600],
      fontWeight: FontWeight.w500,
    );
    final textPainter = TextPainter(
      text: TextSpan(text: 'Good', style: textStyle),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();
    textPainter.paint(canvas, Offset(8, goodZoneTop / 2 - textPainter.height / 2));

    textPainter.text = TextSpan(text: 'OK', style: textStyle);
    textPainter.layout();
    textPainter.paint(canvas, Offset(8, (goodZoneTop + okZoneTop) / 2 - textPainter.height / 2));

    textPainter.text = TextSpan(text: 'Rough', style: textStyle);
    textPainter.layout();
    textPainter.paint(canvas, Offset(8, (okZoneTop + size.height) / 2 - textPainter.height / 2));

    // Convert points to screen coordinates
    final path = Path();
    final filledPath = Path();
    bool pathStarted = false;

    for (int i = 0; i < points.length; i++) {
      final point = points[i];
      final x = ((point.timestamp - windowStart) / 1000000.0 / windowDuration) * size.width;
      // Invert Y: 100 (good) at top, 0 (bad) at bottom
      final y = size.height - (point.value / 100.0) * size.height;

      if (!pathStarted) {
        path.moveTo(x, y);
        filledPath.moveTo(x, size.height);
        filledPath.lineTo(x, y);
        pathStarted = true;
      } else {
        path.lineTo(x, y);
        filledPath.lineTo(x, y);
      }

      // Draw cue marker
      if (point.hasCue) {
        final markerPaint = Paint()
          ..color = point.cueType == 'impact' ? Colors.blue : Colors.purple
          ..style = PaintingStyle.fill;
        canvas.drawCircle(Offset(x, y), 6, markerPaint);
        // Draw border
        final borderPaint = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2;
        canvas.drawCircle(Offset(x, y), 6, borderPaint);
      }
    }

    // Close filled path
    if (pathStarted && points.isNotEmpty) {
      final lastX = ((points.last.timestamp - windowStart) / 1000000.0 / windowDuration) * size.width;
      filledPath.lineTo(lastX, size.height);
      filledPath.close();
    }

    // Draw filled area
    final fillPaint = Paint()
      ..color = Colors.blue.withOpacity(0.2)
      ..style = PaintingStyle.fill;
    canvas.drawPath(filledPath, fillPaint);

    // Draw line
    final linePaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(_SmoothnessChartPainter oldDelegate) {
    return points.length != oldDelegate.points.length ||
        points.last.timestamp != oldDelegate.points.last.timestamp;
  }
}

