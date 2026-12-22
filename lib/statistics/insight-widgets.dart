import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// Donut of parts of a whole, with [child] in the middle.
class DonutChart extends StatelessWidget {
  const DonutChart({
    super.key,
    required this.values,
    required this.colors,
    required this.child,
    this.selected,
    this.onSelected,
    this.size = 208,
  });

  final List<double> values;
  final List<Color> colors;
  final Widget child;
  final int? selected;
  final ValueChanged<int?>? onSelected;
  final double size;

  static const _thickness = .2;

  /// The slice at [position], or null outside the ring.
  int? _hit(Offset position) {
    final offset = position - Offset(size / 2, size / 2);
    if (offset.distance > size / 2 ||
        offset.distance < size * (.5 - _thickness)) {
      return null;
    }
    final total = values.fold(0.0, (a, b) => a + b);
    var angle = (math.atan2(offset.dy, offset.dx) + math.pi / 2) % (math.pi * 2);
    for (final (i, value) in values.indexed) {
      angle -= value / total * math.pi * 2;
      if (angle < 0) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTapUp: onSelected == null
        ? null
        : (details) {
            final hit = _hit(details.localPosition);
            onSelected!(hit == selected ? null : hit);
          },
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _DonutPainter(
          values,
          colors,
          selected,
          AstraColors.of(context).card,
          AstraColors.of(context).track,
        ),
        child: Center(
          child: SizedBox(
            width: size * .52,
            child: FittedBox(fit: BoxFit.scaleDown, child: child),
          ),
        ),
      ),
    ),
  );
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.values, this.colors, this.selected, this.gap, this.empty);

  final List<double> values;
  final List<Color> colors;
  final int? selected;
  final Color gap, empty;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * DonutChart._thickness;
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final total = values.fold(0.0, (a, b) => a + b);
    if (total <= 0) {
      canvas.drawOval(rect, paint..color = empty);
      return;
    }
    var start = -math.pi / 2;
    for (final (i, value) in values.indexed) {
      final sweep = value / total * math.pi * 2;
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        paint
          ..color = selected == null || selected == i
              ? colors[i]
              : colors[i].withValues(alpha: .35),
      );
      start += sweep;
    }
    if (values.length < 2) return;
    final center = size.center(Offset.zero);
    final line = Paint()
      ..color = gap
      ..strokeWidth = 2;
    start = -math.pi / 2;
    for (final value in values) {
      final direction = Offset(math.cos(start), math.sin(start));
      canvas.drawLine(
        center + direction * (size.width / 2 - width - 1),
        center + direction * (size.width / 2 + 1),
        line,
      );
      start += value / total * math.pi * 2;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.values != values ||
      old.selected != selected ||
      old.colors != colors ||
      old.gap != gap;
}

/// Bars around a common zero line; one of them is highlighted.
class TrendBars extends StatelessWidget {
  const TrendBars({
    super.key,
    required this.values,
    required this.labels,
    required this.valueLabels,
    required this.selected,
    required this.onSelected,
    this.height = 132,
  });

  final List<double> values;

  /// Axis label of each bar.
  final List<String> labels;

  /// Amount of each bar; all are drawn when they fit, else only the
  /// selected one.
  final List<String> valueLabels;
  final int selected;
  final ValueChanged<int> onSelected;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final top = values.fold(0.0, math.max);
    final bottom = -values.fold(0.0, math.min);
    final span = math.max(top + bottom, 1e-9);
    final zero = height * top / span;
    final roomy = values.length <= 7;
    // Every n-th label, so that they never touch.
    final every = (values.length / 12).ceil();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, value) in values.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              label: '${labels[i]} ${valueLabels[i]}',
              excludeSemantics: true,
              child: InkWell(
                onTap: () => onSelected(i),
                borderRadius: BorderRadius.circular(8),
                child: Column(
                  children: [
                    if (roomy)
                      SizedBox(
                        height: 22,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            valueLabels[i],
                            style: TextStyle(
                              fontSize: 12.5,
                              color: i == selected ? colors.ink : colors.muted,
                              fontWeight: i == selected
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    SizedBox(
                      height: height,
                      child: Stack(
                        alignment: Alignment.topCenter,
                        children: [
                          Positioned(
                            top: value >= 0 ? zero - height * value / span : zero,
                            height: math.max(height * value.abs() / span, 1),
                            left: 0,
                            right: 0,
                            child: Center(
                              child: FractionallySizedBox(
                                widthFactor: values.length > 12 ? .72 : .5,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 28,
                                    minHeight: double.infinity,
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: i == selected
                                          ? colors.accent
                                          : colors.accentMid,
                                      borderRadius: BorderRadius.vertical(
                                        top: Radius.circular(
                                          value >= 0 ? 4 : 0,
                                        ),
                                        bottom: Radius.circular(
                                          value < 0 ? 4 : 0,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 20,
                      child: i % every != 0
                          ? null
                          : OverflowBox(
                              maxWidth: 48,
                              child: Text(
                                labels[i],
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: i == selected
                                      ? colors.ink
                                      : colors.muted,
                                  fontWeight: i == selected
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
