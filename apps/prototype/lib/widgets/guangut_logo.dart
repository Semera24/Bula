import 'package:material_ui/material_ui.dart';

import '../app/about_info.dart';
import '../app/theme.dart';
import 'guangut_logo_art.dart';

/// The Guangut Software logo (brand/guangut_logo.svg) with "Guangut
/// Software" set under the word mark, as on the company's own material.
class GuangutLogo extends StatelessWidget {
  const GuangutLogo({super.key, this.width = 260});
  final double width;

  @override
  Widget build(BuildContext context) {
    final h = width * guangutLogoSize.height / guangutLogoSize.width;
    return Semantics(
      label: companyName,
      image: true,
      child: SizedBox(
        width: width,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            SizedBox(
              width: width,
              height: h,
              child: const CustomPaint(painter: _GuangutPainter()),
            ),
            // Under the word mark, left-aligned with it (the art's word mark
            // starts at about 37 % of the width).
            Positioned(
              left: width * 0.37,
              top: h * 0.70,
              child: Text(
                companyName,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: width * 0.052,
                  color: BulaColors.brand,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuangutPainter extends CustomPainter {
  const _GuangutPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / guangutLogoSize.width;
    canvas
      ..save()
      ..scale(s);
    final paint = Paint()..isAntiAlias = true;
    for (final (color, stroke, path) in guangutLogoShapes) {
      paint
        ..color = color
        ..style = stroke == null ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = stroke ?? 0;
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GuangutPainter oldDelegate) => false;
}
