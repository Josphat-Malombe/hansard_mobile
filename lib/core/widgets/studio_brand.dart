import 'package:flutter/material.dart';

import '../theme/studio_theme.dart';

class StudioMark extends StatelessWidget {
  const StudioMark({super.key, this.size = 44, this.onDark = false});
  final double size;
  final bool onDark;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Hansard Studio',
    image: true,
    child: CustomPaint(
      size: Size.square(size),
      painter: _MarkPainter(
        onDark
            ? const Color(0xFFF4F2E7)
            : Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(10, 8)
        ..lineTo(38, 8)
        ..quadraticBezierTo(42, 8, 42, 12)
        ..lineTo(42, 32)
        ..quadraticBezierTo(42, 36, 38, 36)
        ..lineTo(20, 36)
        ..lineTo(10, 43)
        ..lineTo(10, 36)
        ..quadraticBezierTo(6, 36, 6, 32)
        ..lineTo(6, 12)
        ..quadraticBezierTo(6, 8, 10, 8),
      paint,
    );
    canvas.drawLine(const Offset(15, 18), const Offset(33, 18), paint);
    canvas.drawLine(const Offset(15, 25), const Offset(27, 25), paint);
    canvas.drawRect(
      const Rect.fromLTWH(31, 23, 4, 4),
      Paint()..color = StudioColors.gold,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => oldDelegate.color != color;
}

class StudioBrand extends StatelessWidget {
  const StudioBrand({super.key, this.onDark = false, this.compact = false});
  final bool onDark;
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      StudioMark(size: compact ? 32 : 42, onDark: onDark),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          'hansard studio',
          style: TextStyle(
            fontFamily: 'SourceSerif4',
            fontSize: compact ? 21 : 25,
            letterSpacing: -.6,
            color: onDark
                ? const Color(0xFFF4F2E7)
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    ],
  );
}
