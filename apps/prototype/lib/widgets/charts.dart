import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../domain/models.dart';

/// Hourly sales bars, 08:00 onwards; the peak bar is highlighted.
class HourlyBars extends StatelessWidget {
  const HourlyBars({super.key, required this.values, this.height = 180});
  final List<int> values;
  final double height;
  @override
  Widget build(BuildContext context) {
    final maxV = values.fold(1, math.max);
    // Y axis (QA-011): top, middle and zero, in birr, aligned with the bars'
    // drawable height (bars sit above an 18 px hour label).
    const labelH = 18.0;
    final axis = SizedBox(
      key: const Key('bars-axis'),
      width: 40,
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final f in const [1.0, 0.5, 0.0]) ...[
            if (f != 1.0) const Spacer(),
            Text(
              compactBirr((maxV * f).round()),
              style: const TextStyle(fontSize: 10, color: BulaColors.muted),
            ),
          ],
          const SizedBox(height: labelH),
        ],
      ),
    );
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          axis,
          const SizedBox(width: 4),
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Tooltip(
                message:
                    '${(8 + i).toString().padLeft(2, '0')}:00 · ${formatBirr(values[i])}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: values[i] / maxV),
                        duration: Duration(milliseconds: 400 + i * 40),
                        curve: Curves.easeOutCubic,
                        builder: (_, f, _) => Container(
                          height: (height - 24) * f,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: values[i] == maxV
                                  ? const [
                                      BulaColors.berbere,
                                      Color(0xFFE0663F),
                                    ]
                                  : const [
                                      BulaColors.coffeeSoft,
                                      Color(0xFFB0805F),
                                    ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      // Narrow phones: shrink the hour label, never wrap it.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${8 + i}',
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 10,
                            color: BulaColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 12,400 birr → "12.4k"; 850 birr → "850". Input in santim.
String compactBirr(int santim) {
  final birr = santim ~/ 100;
  if (birr < 1000) return '$birr';
  final k = birr / 1000;
  return '${k >= 10 ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}k';
}

/// Donut of (color, value) slices.
class Donut extends StatelessWidget {
  const Donut({super.key, required this.slices, this.size = 140, this.center});
  final List<(Color, int)> slices;
  final double size;
  final Widget? center;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(
      painter: _DonutPainter(slices),
      child: Center(child: center),
    ),
  );
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.slices);
  final List<(Color, int)> slices;
  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold(0, (s, x) => s + x.$2);
    if (total == 0) return;
    final rect = Offset.zero & size;
    final stroke = size.width * 0.16;
    var start = -math.pi / 2;
    for (final (c, v) in slices) {
      final sweep = v / total * math.pi * 2;
      canvas.drawArc(
        rect.deflate(stroke / 2),
        start + 0.02,
        sweep - 0.04,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt
          ..color = c,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => true;
}
