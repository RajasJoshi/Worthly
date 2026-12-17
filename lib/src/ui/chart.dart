// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../money.dart';
import '../projection.dart';
import 'theme.dart';

typedef ChartPoint = ({DateTime date, double net});

/// A line chart of net worth, or of one type's total, over time. The axis
/// starts at zero (or below, if net worth was negative). Tap or hover a
/// point to see its value. With a [projection], a dashed line carries on
/// from the last point to where the projection ends.
class NetWorthChart extends StatefulWidget {
  const NetWorthChart({
    super.key,
    required this.points,
    required this.format,
    this.height = 220,
    this.label = 'Net worth',
    this.projection,
  });

  final List<ChartPoint> points;
  final String Function(double) format;
  final double height;

  /// What the line shows, for screen readers, such as "Stocks and funds".
  final String label;

  /// Where the line is heading, drawn dashed after the last point.
  final Projection? projection;

  @override
  State<NetWorthChart> createState() => _NetWorthChartState();
}

class _NetWorthChartState extends State<NetWorthChart> {
  int? _selected;

  int? _nearest(Offset pos, Size size) {
    final pts = widget.points;
    if (pts.isEmpty) return null;
    final layout = _Layout(pts, size, widget.projection);
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < pts.length; i++) {
      final d = (layout.x(pts[i].date) - pos.dx).abs();
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  @override
  void didUpdateWidget(NetWorthChart old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= widget.points.length) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: c.muted);
    final pts = widget.points;
    final sel = _selected;
    final proj = pts.length < 2 ? null : widget.projection;
    return SizedBox(
      height: widget.height,
      child: pts.length < 2
          ? Center(
              child: Text(
                'The chart appears after your second entry.',
                style: text,
              ),
            )
          : LayoutBuilder(
              builder: (context, box) {
                final size = Size(box.maxWidth, box.maxHeight);
                final layout = _Layout(pts, size, proj);
                return MouseRegion(
                  onHover: (e) => setState(
                    () => _selected = _nearest(e.localPosition, size),
                  ),
                  onExit: (_) => setState(() => _selected = null),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => setState(
                      () => _selected = _nearest(d.localPosition, size),
                    ),
                    // Its own node, so a screen reader doesn't run it into
                    // the text around it.
                    child: Semantics(
                      container: true,
                      label: _spokenLabel(pts, proj),
                      child: Stack(
                        children: [
                          CustomPaint(
                            size: size,
                            painter: _ChartPainter(
                              layout: layout,
                              line: c.chart,
                              grid: c.line,
                              fill: c.chart.withValues(alpha: 0.08),
                              label: text,
                              format: widget.format,
                              selected: sel,
                              projection: proj,
                            ),
                          ),
                          if (sel != null) _tooltip(context, layout, sel, size),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  /// What screen readers say for the chart. Hidden amounts are read as
  /// "hidden".
  String _spokenLabel(List<ChartPoint> pts, Projection? proj) {
    final f = widget.format;
    final first = pts.first, last = pts.last;
    final trend = proj == null
        ? ''
        : ' Dashed trend line to about ${f(roughly(proj.value))} on '
              '${formatDate(proj.to)}.';
    return '${widget.label} chart, ${pts.length} entries, from '
            '${f(first.net)} on ${formatDate(first.date)} to ${f(last.net)} '
            'on ${formatDate(last.date)}.$trend'
        .replaceAll(mask, 'hidden');
  }

  Widget _tooltip(BuildContext context, _Layout layout, int i, Size size) {
    final p = widget.points[i];
    const w = 150.0;
    final x = (layout.x(p.date) - w / 2)
        .clamp(0.0, math.max(0.0, size.width - w))
        .toDouble();
    final y = math.max(0.0, layout.y(p.net) - 58);
    return Positioned(
      left: x,
      top: y,
      width: w,
      child: IgnorePointer(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatDate(p.date),
                  style: TextStyle(fontSize: 12, color: context.colors.muted),
                ),
                Text(
                  widget.format(p.net),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Layout {
  _Layout(this.points, this.size, [this.projection]) {
    final values = [...points.map((p) => p.net), ?projection?.value];
    final maxV = values.reduce(math.max);
    final minV = values.reduce(math.min);
    lo = math.min(0, minV);
    hi = _niceCeil(math.max(maxV, 1));
    if (hi <= lo) hi = lo + 1;
    t0 = points.first.date.millisecondsSinceEpoch.toDouble();
    t1 = (projection?.to ?? points.last.date).millisecondsSinceEpoch.toDouble();
    if (t1 <= t0) t1 = t0 + 1;
  }

  static const left = 64.0, right = 12.0, top = 12.0, bottom = 24.0;

  final List<ChartPoint> points;
  final Size size;
  final Projection? projection;
  late final double lo, hi, t0, t1;

  double x(DateTime d) =>
      left +
      (d.millisecondsSinceEpoch - t0) / (t1 - t0) * (size.width - left - right);

  double y(double v) =>
      top + (1 - (v - lo) / (hi - lo)) * (size.height - top - bottom);

  static double _niceCeil(double v) {
    final mag = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final m in [1, 2, 2.5, 5, 10]) {
      if (m * mag >= v) return m * mag;
    }
    return 10 * mag;
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.layout,
    required this.line,
    required this.grid,
    required this.fill,
    required this.label,
    required this.format,
    required this.selected,
    this.projection,
  });

  final _Layout layout;
  final Color line, grid, fill;
  final TextStyle label;
  final String Function(double) format;
  final int? selected;
  final Projection? projection;

  void _text(Canvas canvas, String s, Offset at, {bool right = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: label),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, right ? at - Offset(tp.width, tp.height / 2) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final l = layout;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final v = l.lo + (l.hi - l.lo) * i / 4;
      final y = l.y(v);
      canvas.drawLine(
        Offset(_Layout.left, y),
        Offset(size.width - _Layout.right, y),
        gridPaint,
      );
      _text(canvas, format(v), Offset(_Layout.left - 8, y), right: true);
    }
    final pts = l.points;
    _text(
      canvas,
      formatDate(pts.first.date),
      Offset(_Layout.left, size.height - _Layout.bottom + 6),
    );
    final lastLabel = formatDate(projection?.to ?? pts.last.date);
    final tp = TextPainter(
      text: TextSpan(text: lastLabel, style: label),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(
        size.width - _Layout.right - tp.width,
        size.height - _Layout.bottom + 6,
      ),
    );

    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final o = Offset(l.x(pts[i].date), l.y(pts[i].net));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    final area = Path.from(path)
      ..lineTo(l.x(pts.last.date), l.y(l.lo))
      ..lineTo(l.x(pts.first.date), l.y(l.lo))
      ..close();
    canvas.drawPath(area, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    final p = projection;
    if (p != null) {
      final a = Offset(l.x(p.from), l.y(p.start));
      final b = Offset(l.x(p.to), l.y(p.value));
      final dash = Paint()
        ..color = line
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      final length = (b - a).distance;
      if (length > 0) {
        final step = (b - a) / length;
        for (var d = 0.0; d < length; d += 10) {
          canvas.drawLine(
            a + step * d,
            a + step * math.min(d + 5, length),
            dash,
          );
        }
      }
      canvas.drawCircle(
        b,
        3.5,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    final dot = Paint()..color = line;
    for (var i = 0; i < pts.length; i++) {
      final o = Offset(l.x(pts[i].date), l.y(pts[i].net));
      canvas.drawCircle(o, i == selected ? 5 : (pts.length <= 24 ? 3 : 0), dot);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.layout.points != layout.points ||
      old.selected != selected ||
      old.projection != projection ||
      old.line != line ||
      old.layout.size != layout.size;
}
