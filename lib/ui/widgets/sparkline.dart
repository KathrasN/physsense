import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models/analysis_results.dart';
import 'instruments.dart' show paintGrid;

/// A small trend line on a time axis. Values are drawn and labelled exactly as
/// given: with [showRange], convert the points to display units first.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.points,
    required this.color,
    this.height = 48,
    this.showRange = false,
    this.showGrid = false,
  });

  final List<HistoryPoint> points;
  final Color color;
  final double height;
  final bool showRange;

  /// Squared paper behind the line, for a large chart.
  final bool showGrid;

  @override
  Widget build(BuildContext context) {
    // Copied because the controller may append to its own list in place.
    final data = [
      for (final p in points)
        if (p.value.isFinite) p,
    ];
    final theme = Theme.of(context);
    var low = double.infinity;
    var high = double.negativeInfinity;
    for (final p in data) {
      low = math.min(low, p.value);
      high = math.max(high, p.value);
    }
    final hasLine = data.length >= 2;
    final chart = SizedBox(
      height: height,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SparklinePainter(
            points: data,
            low: low,
            high: high,
            color: color,
            grid: showGrid ? theme.colorScheme.outlineVariant : null,
          ),
        ),
      ),
    );
    final range = hasLine ? '${_short(low)} to ${_short(high)}' : null;
    return Semantics(
      label: hasLine
          ? 'Trend, ${_trend(data, low, high)}'
                '${showRange ? ', range $range' : ''}'
          : 'Trend, not enough data yet',
      excludeSemantics: true,
      child: showRange && hasLine
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                chart,
                const SizedBox(height: 4),
                Text(
                  'Range $range',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            )
          : chart,
    );
  }

  static String _short(double v) {
    final a = v.abs();
    final s = v.toStringAsFixed(
      a >= 1000
          ? 0
          : a >= 10
          ? 1
          : 2,
    );
    return double.parse(s) == 0 ? '0' : s;
  }

  /// Compares the mean of the first and last quarter with the full range.
  static String _trend(List<HistoryPoint> d, double low, double high) {
    final span = high - low;
    if (span <= 0) return 'steady';
    final n = math.max(1, d.length ~/ 4);
    double mean(Iterable<HistoryPoint> part) =>
        part.fold<double>(0, (s, p) => s + p.value) / n;
    final change = mean(d.skip(d.length - n)) - mean(d.take(n));
    if (change.abs() < span * 0.25) return 'steady';
    return change > 0 ? 'rising' : 'falling';
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.points,
    required this.low,
    required this.high,
    required this.color,
    required this.grid,
  });

  final List<HistoryPoint> points;
  final double low;
  final double high;
  final Color color;
  final Color? grid;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = this.grid;
    if (grid != null) {
      paintGrid(canvas, Offset.zero & size, grid.withValues(alpha: 0.6));
    }
    if (points.length < 2) return;
    final start = points.first.timestamp.microsecondsSinceEpoch;
    final duration = points.last.timestamp.microsecondsSinceEpoch - start;
    final span = high - low;
    const inset = 3.0;
    final usable = size.height - 2 * inset;

    Offset at(int i) {
      final p = points[i];
      final fx = duration > 0
          ? (p.timestamp.microsecondsSinceEpoch - start) / duration
          : i / (points.length - 1);
      final fy = span > 0 ? (p.value - low) / span : 0.5;
      return Offset(fx * size.width, inset + (1 - fy) * usable);
    }

    // A long pause (app in background) is shown as a break, not a slope.
    final gapLimit = math.max(2000000, 8 * duration ~/ (points.length - 1));
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = at(i);
      final isGap =
          i > 0 &&
          points[i].timestamp
                  .difference(points[i - 1].timestamp)
                  .inMicroseconds >
              gapLimit;
      if (i == 0 || isGap) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
    final last = at(points.length - 1);
    canvas.drawCircle(
      Offset(math.min(last.dx, size.width - 2.5), last.dy),
      2.5,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.color != color ||
      old.grid != grid ||
      old.points.length != points.length ||
      (points.isNotEmpty &&
          (!identical(old.points.first, points.first) ||
              !identical(old.points.last, points.last)));
}
