import 'package:flutter/material.dart';

/// Before/After comparison data.
class BeforeAfterData {
  final String label;
  final double beforeValue;
  final double afterValue;
  final String unit;
  final bool isLowerBetter; // For rhythm (lower is better)

  BeforeAfterData({
    required this.label,
    required this.beforeValue,
    required this.afterValue,
    required this.unit,
    this.isLowerBetter = false,
  });
}

/// Before/After comparison chart showing first 25% vs last 25% of session.
class BeforeAfterChart extends StatelessWidget {
  final List<BeforeAfterData> data;
  final double height;

  const BeforeAfterChart({
    super.key,
    required this.data,
    this.height = 150,
  });

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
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

    return Container(
      height: height,
      padding: const EdgeInsets.all(16),
      child: CustomPaint(
        painter: _BeforeAfterPainter(data: data),
        child: Container(),
      ),
    );
  }
}

class _BeforeAfterPainter extends CustomPainter {
  final List<BeforeAfterData> data;

  _BeforeAfterPainter({required this.data});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final barWidth = size.width / (data.length * 2 + data.length + 1); // Space for before, gap, after
    final gap = barWidth * 0.3;
    final maxValue = data.map((d) => [d.beforeValue, d.afterValue]).expand((x) => x).reduce((a, b) => a > b ? a : b);
    final minValue = data.map((d) => [d.beforeValue, d.afterValue]).expand((x) => x).reduce((a, b) => a < b ? a : b);
    final range = maxValue - minValue;
    if (range == 0) return;

    final textStyle = TextStyle(
      fontSize: 11,
      color: Colors.grey[700],
      fontWeight: FontWeight.w500,
    );

    for (int i = 0; i < data.length; i++) {
      final item = data[i];
      final xStart = (i * (barWidth * 2 + gap)) + gap;
      
      // Normalize values
      final beforeHeight = ((item.beforeValue - minValue) / range) * (size.height - 40);
      final afterHeight = ((item.afterValue - minValue) / range) * (size.height - 40);
      
      // Draw before bar
      final beforePaint = Paint()
        ..color = Colors.orange.withOpacity(0.6)
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(xStart, size.height - 20 - beforeHeight, barWidth, beforeHeight),
        beforePaint,
      );
      
      // Draw after bar
      final afterPaint = Paint()
        ..color = Colors.green.withOpacity(0.6)
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(xStart + barWidth + gap, size.height - 20 - afterHeight, barWidth, afterHeight),
        afterPaint,
      );
      
      // Draw labels
      final labelPainter = TextPainter(
        text: TextSpan(text: item.label, style: textStyle),
        textDirection: TextDirection.ltr,
      );
      labelPainter.layout();
      labelPainter.paint(
        canvas,
        Offset(xStart + (barWidth * 2 + gap) / 2 - labelPainter.width / 2, size.height - 15),
      );
      
      // Draw values
      final beforeValueText = TextPainter(
        text: TextSpan(
          text: item.beforeValue.toStringAsFixed(1),
          style: TextStyle(fontSize: 9, color: Colors.orange[700], fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      );
      beforeValueText.layout();
      beforeValueText.paint(
        canvas,
        Offset(xStart + barWidth / 2 - beforeValueText.width / 2, size.height - 20 - beforeHeight - 15),
      );
      
      final afterValueText = TextPainter(
        text: TextSpan(
          text: item.afterValue.toStringAsFixed(1),
          style: TextStyle(fontSize: 9, color: Colors.green[700], fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      );
      afterValueText.layout();
      afterValueText.paint(
        canvas,
        Offset(xStart + barWidth + gap + barWidth / 2 - afterValueText.width / 2, size.height - 20 - afterHeight - 15),
      );
    }
    
    // Draw legend
    final legendY = 8.0;
    final legendTextStyle = TextStyle(fontSize: 10, color: Colors.grey[700]);
    
    final beforeLegend = TextPainter(
      text: TextSpan(
        text: 'Before',
        style: legendTextStyle,
      ),
      textDirection: TextDirection.ltr,
    );
    beforeLegend.layout();
    final beforeBox = Paint()..color = Colors.orange.withOpacity(0.6)..style = PaintingStyle.fill;
    canvas.drawRect(Rect.fromLTWH(8, legendY, 12, 12), beforeBox);
    beforeLegend.paint(canvas, Offset(24, legendY));
    
    final afterLegend = TextPainter(
      text: TextSpan(
        text: 'After',
        style: legendTextStyle,
      ),
      textDirection: TextDirection.ltr,
    );
    afterLegend.layout();
    final afterBox = Paint()..color = Colors.green.withOpacity(0.6)..style = PaintingStyle.fill;
    canvas.drawRect(Rect.fromLTWH(80, legendY, 12, 12), afterBox);
    afterLegend.paint(canvas, Offset(96, legendY));
  }

  @override
  bool shouldRepaint(_BeforeAfterPainter oldDelegate) {
    return data.length != oldDelegate.data.length;
  }
}

