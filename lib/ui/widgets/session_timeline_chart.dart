import 'package:flutter/material.dart';
import '../../models/session_data.dart';
import '../../models/cue_event.dart';

/// Data point for session timeline chart.
class TimelinePoint {
  final double smoothness; // 0-100
  final int timestamp; // microseconds
  final bool isLowTracking; // Whether tracking quality was low at this point

  TimelinePoint({
    required this.smoothness,
    required this.timestamp,
    this.isLowTracking = false,
  });
}

/// Full session timeline chart showing smoothness over time with cue markers.
class SessionTimelineChart extends StatelessWidget {
  final SessionData sessionData;
  final List<TimelinePoint> smoothnessPoints;
  final double height;

  const SessionTimelineChart({
    super.key,
    required this.sessionData,
    required this.smoothnessPoints,
    this.height = 200,
  });

  @override
  Widget build(BuildContext context) {
    if (smoothnessPoints.isEmpty) {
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

    final duration = sessionData.getDurationSeconds() ?? 1.0;
    final startTime = smoothnessPoints.first.timestamp;

    return Container(
      height: height,
      padding: const EdgeInsets.all(16),
      child: CustomPaint(
        painter: _SessionTimelinePainter(
          points: smoothnessPoints,
          cueEvents: sessionData.cueEvents,
          startTime: startTime,
          duration: duration,
        ),
        child: Container(),
      ),
    );
  }
}

class _SessionTimelinePainter extends CustomPainter {
  final List<TimelinePoint> points;
  final List<CueEvent> cueEvents;
  final int startTime;
  final double duration;

  _SessionTimelinePainter({
    required this.points,
    required this.cueEvents,
    required this.startTime,
    required this.duration,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    // Define zones
    final goodZoneTop = size.height * 0.3; // Top 30% = Good
    final okZoneTop = size.height * 0.7; // 30-70% = OK
    // Bottom 30% = Rough

    // Draw zone backgrounds
    final goodPaint = Paint()..color = Colors.green.withOpacity(0.1);
    final okPaint = Paint()..color = Colors.orange.withOpacity(0.1);
    final roughPaint = Paint()..color = Colors.red.withOpacity(0.1);
    final lowTrackingPaint = Paint()..color = Colors.grey.withOpacity(0.2);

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

    // Draw low tracking quality sections
    for (int i = 0; i < points.length - 1; i++) {
      if (points[i].isLowTracking) {
        final x1 = ((points[i].timestamp - startTime) / 1000000.0 / duration) * size.width;
        final x2 = ((points[i + 1].timestamp - startTime) / 1000000.0 / duration) * size.width;
        canvas.drawRect(
          Rect.fromLTWH(x1, 0, x2 - x1, size.height),
          lowTrackingPaint,
        );
      }
    }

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

    // Convert points to screen coordinates and draw line
    final path = Path();
    final filledPath = Path();
    bool pathStarted = false;

    for (int i = 0; i < points.length; i++) {
      final point = points[i];
      final x = ((point.timestamp - startTime) / 1000000.0 / duration) * size.width;
      // Invert Y: 100 (good) at top, 0 (bad) at bottom
      final y = size.height - (point.smoothness / 100.0) * size.height;

      if (!pathStarted) {
        path.moveTo(x, y);
        filledPath.moveTo(x, size.height);
        filledPath.lineTo(x, y);
        pathStarted = true;
      } else {
        path.lineTo(x, y);
        filledPath.lineTo(x, y);
      }
    }

    // Close filled path
    if (pathStarted && points.isNotEmpty) {
      final lastX = ((points.last.timestamp - startTime) / 1000000.0 / duration) * size.width;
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

    // Draw cue markers
    for (final cue in cueEvents) {
      final cueTime = (cue.timestamp - startTime) / 1000000.0;
      if (cueTime >= 0 && cueTime <= duration) {
        final x = (cueTime / duration) * size.width;
        // Find corresponding smoothness value
        double y = size.height * 0.5; // Default to middle
        for (int i = 0; i < points.length - 1; i++) {
          if (points[i].timestamp <= cue.timestamp && 
              points[i + 1].timestamp >= cue.timestamp) {
            // Interpolate
            final t = (cue.timestamp - points[i].timestamp) / 
                     (points[i + 1].timestamp - points[i].timestamp);
            final smoothness = points[i].smoothness + 
                            (points[i + 1].smoothness - points[i].smoothness) * t;
            y = size.height - (smoothness / 100.0) * size.height;
            break;
          }
        }

        // Draw cue icon
        final iconPaint = Paint()
          ..color = cue.type == CueType.impact ? Colors.blue : Colors.purple
          ..style = PaintingStyle.fill;
        canvas.drawCircle(Offset(x, y), 8, iconPaint);
        
        // Draw border
        final borderPaint = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2;
        canvas.drawCircle(Offset(x, y), 8, borderPaint);
        
        // Draw icon (simple triangle for impact, circle for steadiness)
        final iconPath = Path();
        if (cue.type == CueType.impact) {
          // Triangle pointing down
          iconPath.moveTo(x, y - 4);
          iconPath.lineTo(x - 3, y + 2);
          iconPath.lineTo(x + 3, y + 2);
          iconPath.close();
        } else {
          // Circle
          iconPath.addOval(Rect.fromCircle(center: Offset(x, y), radius: 3));
        }
        final iconFillPaint = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill;
        canvas.drawPath(iconPath, iconFillPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_SessionTimelinePainter oldDelegate) {
    return points.length != oldDelegate.points.length ||
        cueEvents.length != oldDelegate.cueEvents.length;
  }
}

