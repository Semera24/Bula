import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';

/// Original painted dish illustrations (no downloaded images). Placeholder
/// until real food photos are approved; same size and corner radius, so a
/// photo can replace it one-for-one.
class FoodArt extends StatelessWidget {
  const FoodArt(this.art, {super.key, this.radius = 16});
  final DishArt art;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _bg(art),
        ),
      ),
      child: CustomPaint(
        painter: _DishPainter(art),
        child: const SizedBox.expand(),
      ),
    ),
  );

  static List<Color> _bg(DishArt a) => switch (a) {
    DishArt.coffee ||
    DishArt.macchiato ||
    DishArt.tea => const [Color(0xFFE9D6BE), Color(0xFFC9A27E)],
    DishArt.juice => const [Color(0xFFF6E7B5), Color(0xFFE9B864)],
    DishArt.tej => const [Color(0xFFF7E3A6), Color(0xFFDDAA4C)],
    DishArt.water => const [Color(0xFFDDEBF1), Color(0xFFA9C9D8)],
    DishArt.pasta => const [Color(0xFFF4E0C8), Color(0xFFE2B48A)],
    _ => const [Color(0xFF6B3F2C), Color(0xFF3E241A)],
  };
}

class _DishPainter extends CustomPainter {
  _DishPainter(this.art);
  final DishArt art;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * 0.40;
    switch (art) {
      case DishArt.coffee:
        _jebena(canvas, c, r);
      case DishArt.macchiato:
        _glass(canvas, c, r, const [
          Color(0xFFF3E7D8),
          Color(0xFFB98257),
          Color(0xFF5B3423),
        ]);
      case DishArt.tea:
        _glass(canvas, c, r, const [
          Color(0xFFB5452A),
          Color(0xFFB5452A),
          Color(0xFF8C2F1B),
        ]);
      case DishArt.juice:
        _glass(canvas, c, r, const [
          Color(0xFFF2B33D),
          Color(0xFFE77F2E),
          Color(0xFF7FA34A),
        ]);
      case DishArt.tej:
        _berele(canvas, c, r);
      case DishArt.water:
        _bottle(canvas, c, r);
      case DishArt.pasta:
        _pasta(canvas, c, r);
      case _:
        _injeraPlate(canvas, c, r);
    }
  }

  void _shadow(Canvas canvas, Offset c, double r) {
    canvas.drawCircle(
      c + Offset(0, r * 0.08),
      r * 1.06,
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }

  void _injeraPlate(Canvas canvas, Offset c, double r) {
    _shadow(canvas, c, r);
    canvas.drawCircle(c, r * 1.04, Paint()..color = const Color(0xFFF4EFE6));
    canvas.drawCircle(c, r * 0.94, Paint()..color = const Color(0xFFD8BC92));
    // injera "eyes"
    final rnd = math.Random(art.index * 31 + 7);
    final eye = Paint()..color = const Color(0x33704A28);
    for (var i = 0; i < 90; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final d = math.sqrt(rnd.nextDouble()) * r * 0.9;
      canvas.drawCircle(
        c + Offset(math.cos(a) * d, math.sin(a) * d),
        r * 0.022,
        eye,
      );
    }
    final stews = switch (art) {
      DishArt.shiro => [(const Color(0xFFD9893A), 0.0, 0.0, 0.48)],
      DishArt.doroWat => [
        (const Color(0xFF7A1F14), 0.0, 0.0, 0.46),
        (const Color(0xFFF7F1E3), 0.12, -0.10, 0.13),
        (const Color(0xFFF2C14E), 0.12, -0.10, 0.06),
        (const Color(0xFFFFFBF2), -0.42, 0.38, 0.14),
      ],
      DishArt.kitfo => [
        (const Color(0xFF9B3B2A), 0.0, 0.0, 0.42),
        (const Color(0xFF3F7A32), -0.45, 0.35, 0.17),
        (const Color(0xFFFFFBF2), 0.45, 0.35, 0.17),
      ],
      DishArt.tibs => [
        (const Color(0xFF6E3B22), 0.0, 0.0, 0.45),
        (const Color(0xFFB64B2E), -0.15, -0.12, 0.10),
        (const Color(0xFF3D6B2C), 0.2, 0.15, 0.06),
      ],
      DishArt.firfir => [(const Color(0xFFB0432A), 0.0, 0.0, 0.5)],
      DishArt.ful => [
        (const Color(0xFF8A5A33), 0.0, 0.0, 0.45),
        (const Color(0xFFF7F1E3), 0.1, -0.1, 0.12),
        (const Color(0xFFD8452E), -0.15, 0.12, 0.06),
      ],
      _ => [
        // beyaynetu: ring of fasting dishes
        (const Color(0xFFD9893A), 0.0, 0.0, 0.2),
        (const Color(0xFFB8361F), 0.55, 0.0, 0.18),
        (const Color(0xFFE7C14A), -0.55, 0.0, 0.18),
        (const Color(0xFF3F7A32), 0.0, 0.55, 0.18),
        (const Color(0xFFDDA35B), 0.0, -0.55, 0.18),
        (const Color(0xFF8C3B26), 0.4, 0.4, 0.14),
        (const Color(0xFFE59C3C), -0.4, -0.4, 0.14),
      ],
    };
    for (final (color, dx, dy, rr) in stews) {
      final p = c + Offset(dx * r, dy * r);
      canvas.drawCircle(
        p,
        rr * r,
        Paint()
          ..shader = RadialGradient(
            colors: [Color.lerp(color, Colors.white, 0.18)!, color],
          ).createShader(Rect.fromCircle(center: p, radius: rr * r)),
      );
    }
    if (art == DishArt.shiro || art == DishArt.tibs) {
      // clay pot rim
      canvas.drawCircle(
        c,
        r * 0.52,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.09
          ..color = const Color(0xFF2B1A12),
      );
    }
  }

  void _glass(Canvas canvas, Offset c, double r, List<Color> layers) {
    final w = r * 0.9;
    final h = r * 1.5;
    final rect = Rect.fromCenter(center: c, width: w, height: h);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.shift(const Offset(0, 6)),
        const Radius.circular(10),
      ),
      Paint()
        ..color = const Color(0x44000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    final clip = RRect.fromRectAndCorners(
      rect,
      bottomLeft: Radius.circular(w * 0.18),
      bottomRight: Radius.circular(w * 0.18),
      topLeft: const Radius.circular(4),
      topRight: const Radius.circular(4),
    );
    canvas.save();
    canvas.clipRRect(clip);
    for (var i = 0; i < layers.length; i++) {
      final top = rect.top + h * 0.1 + i * h * 0.3;
      canvas.drawRect(
        Rect.fromLTRB(rect.left, top, rect.right, rect.bottom),
        Paint()..color = layers[i],
      );
    }
    canvas.restore();
    canvas.drawRRect(
      clip,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x99FFFFFF),
    );
  }

  void _jebena(Canvas canvas, Offset c, double r) {
    _shadow(canvas, c + Offset(0, r * 0.4), r * 0.6);
    final body = Paint()..color = const Color(0xFF2B1A12);
    canvas.drawCircle(c + Offset(0, r * 0.25), r * 0.55, body);
    final neck = Path()
      ..moveTo(c.dx - r * 0.12, c.dy - r * 0.2)
      ..lineTo(c.dx - r * 0.07, c.dy - r * 0.85)
      ..lineTo(c.dx + r * 0.07, c.dy - r * 0.85)
      ..lineTo(c.dx + r * 0.12, c.dy - r * 0.2)
      ..close();
    canvas.drawPath(neck, body);
    final spout = Path()
      ..moveTo(c.dx + r * 0.4, c.dy + r * 0.05)
      ..quadraticBezierTo(
        c.dx + r * 0.75,
        c.dy - r * 0.1,
        c.dx + r * 0.85,
        c.dy - r * 0.45,
      )
      ..lineTo(c.dx + r * 0.75, c.dy - r * 0.42)
      ..quadraticBezierTo(
        c.dx + r * 0.62,
        c.dy - r * 0.05,
        c.dx + r * 0.38,
        c.dy + r * 0.2,
      )
      ..close();
    canvas.drawPath(spout, body);
    canvas.drawCircle(
      c + Offset(-r * 0.2, r * 0.1),
      r * 0.14,
      Paint()..color = const Color(0x33FFFFFF),
    );
    // small cini cup
    final cup = Rect.fromCenter(
      center: c + Offset(-r * 0.85, r * 0.6),
      width: r * 0.45,
      height: r * 0.3,
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        cup,
        bottomLeft: Radius.circular(r * 0.15),
        bottomRight: Radius.circular(r * 0.15),
      ),
      Paint()..color = const Color(0xFFFFFBF2),
    );
  }

  void _berele(Canvas canvas, Offset c, double r) {
    _shadow(canvas, c + Offset(0, r * 0.35), r * 0.55);
    canvas.drawCircle(
      c + Offset(0, r * 0.3),
      r * 0.52,
      Paint()..color = const Color(0xFFF0B640),
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: c + Offset(0, -r * 0.4),
        width: r * 0.22,
        height: r * 0.9,
      ),
      Paint()..color = const Color(0xFFF0B640),
    );
    canvas.drawCircle(
      c + Offset(0, r * 0.3),
      r * 0.52,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xAAFFFFFF),
    );
  }

  void _bottle(Canvas canvas, Offset c, double r) {
    final rect = Rect.fromCenter(
      center: c + Offset(0, r * 0.15),
      width: r * 0.6,
      height: r * 1.4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(r * 0.2)),
      Paint()..color = const Color(0xFF5FA3C2),
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: c + Offset(0, -r * 0.65),
        width: r * 0.24,
        height: r * 0.3,
      ),
      Paint()..color = const Color(0xFF2E6E8C),
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: c + Offset(0, r * 0.15),
        width: r * 0.6,
        height: r * 0.35,
      ),
      Paint()..color = const Color(0xFFF4F7F8),
    );
  }

  void _pasta(Canvas canvas, Offset c, double r) {
    _shadow(canvas, c, r);
    canvas.drawCircle(c, r * 1.04, Paint()..color = const Color(0xFFF7F3EC));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.05
      ..color = const Color(0xFFF1CF83);
    for (var i = 0; i < 9; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * (0.25 + i * 0.07)),
        i * 0.7,
        math.pi * 1.3,
        false,
        p,
      );
    }
    canvas.drawCircle(c, r * 0.3, Paint()..color = const Color(0xFFB93B26));
  }

  @override
  bool shouldRepaint(_DishPainter old) => old.art != art;
}
