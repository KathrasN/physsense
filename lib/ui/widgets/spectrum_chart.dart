import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models/analysis_results.dart';
import '../../core/models/quantity.dart';
import '../theme/app_theme.dart';

/// Level against frequency, 20 Hz to 20 kHz on a log axis, in dBFS.
class SpectrumChart extends StatelessWidget {
  const SpectrumChart({super.key, required this.spectrum, this.height = 220});

  final SpectrumResult? spectrum;
  final double height;

  static const double minHz = 20;
  static const double maxHz = 20000;
  static const double minDb = -120;
  static const double maxDb = 0;

  /// Position of [hz] along the axis, 0 at 20 Hz and 1 at 20 kHz.
  static double frequencyFraction(double hz) =>
      math.log(hz / minHz) / math.log(maxHz / minHz);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final peak = spectrum?.dominantFrequencyHz;
    final label = spectrum == null
        ? 'Frequency spectrum, no signal'
        : peak == null
        ? 'Frequency spectrum, no clear peak'
        : 'Frequency spectrum, strongest at ${peak.round()} hertz';
    return Semantics(
      label: label,
      image: true,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _SpectrumPainter(
              spectrum: spectrum,
              line: context.provenanceColor(ProvenanceTier.onDeviceHardware),
              grid: theme.colorScheme.outlineVariant,
              marker: theme.colorScheme.onSurface,
              labelStyle: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              // Axis labels would collide on narrow phones at full scale.
              scaler: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: 1.4),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.spectrum,
    required this.line,
    required this.grid,
    required this.marker,
    required this.labelStyle,
    required this.scaler,
  });

  final SpectrumResult? spectrum;
  final Color line;
  final Color grid;
  final Color marker;
  final TextStyle labelStyle;
  final TextScaler scaler;

  TextPainter _text(String s, [Color? color]) => TextPainter(
    text: TextSpan(
      text: s,
      style: color == null ? labelStyle : labelStyle.copyWith(color: color),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final unitLabel = _text('dBFS');
    final widest = _text('-120');
    final left = math.max(widest.width, unitLabel.width) + 6;
    final top = unitLabel.height + 4;
    final plot = Rect.fromLTRB(
      left,
      top,
      size.width - 2,
      size.height - widest.height - 6,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    double x(double hz) =>
        plot.left + SpectrumChart.frequencyFraction(hz) * plot.width;
    double y(double db) {
      final f =
          (db - SpectrumChart.minDb) /
          (SpectrumChart.maxDb - SpectrumChart.minDb);
      return plot.bottom - f.clamp(0.0, 1.0) * plot.height;
    }

    final gridPaint = Paint()..color = grid;
    unitLabel.paint(canvas, Offset.zero);
    for (final db in const [0.0, -40.0, -80.0, -120.0]) {
      canvas.drawLine(
        Offset(plot.left, y(db)),
        Offset(plot.right, y(db)),
        gridPaint,
      );
      final t = _text(db.toStringAsFixed(0));
      t.paint(canvas, Offset(left - 6 - t.width, y(db) - t.height / 2));
    }
    final ticks = {20.0: '20 Hz', 100.0: '100', 1000.0: '1k', 10000.0: '10k'};
    for (final e in ticks.entries) {
      canvas.drawLine(
        Offset(x(e.key), plot.top),
        Offset(x(e.key), plot.bottom),
        gridPaint,
      );
      final t = _text(e.value);
      final tx = e.key == 20.0 ? plot.left : x(e.key) - t.width / 2;
      t.paint(
        canvas,
        Offset(math.min(tx, size.width - t.width), plot.bottom + 4),
      );
    }

    final s = spectrum;
    if (s == null) {
      final t = _text('No signal');
      t.paint(canvas, plot.center - Offset(t.width / 2, t.height / 2));
      return;
    }

    // Many bins share a pixel at the high end; keep the loudest of each.
    final path = Path();
    double? column;
    var columnDb = double.negativeInfinity;
    var started = false;
    var firstX = plot.left;
    var lastX = plot.left;
    void flush() {
      final c = column;
      if (c == null) return;
      if (started) {
        path.lineTo(c, y(columnDb));
      } else {
        path.moveTo(c, y(columnDb));
        firstX = c;
        started = true;
      }
      lastX = c;
    }

    final n = math.min(s.frequenciesHz.length, s.magnitudesDbfs.length);
    for (var i = 0; i < n; i++) {
      final hz = s.frequenciesHz[i];
      final db = s.magnitudesDbfs[i];
      if (hz < SpectrumChart.minHz || hz > SpectrumChart.maxHz || db.isNaN) {
        continue;
      }
      final px = x(hz).roundToDouble();
      if (px != column) {
        flush();
        column = px;
        columnDb = db;
      } else {
        columnDb = math.max(columnDb, db);
      }
    }
    flush();
    if (started) {
      final area = Path.from(path)
        ..lineTo(lastX, plot.bottom)
        ..lineTo(firstX, plot.bottom)
        ..close();
      canvas.drawPath(area, Paint()..color = line.withValues(alpha: 0.14));
      canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
    }

    final peak = s.dominantFrequencyHz;
    if (peak != null &&
        peak >= SpectrumChart.minHz &&
        peak <= SpectrumChart.maxHz) {
      final px = x(peak);
      canvas.drawLine(
        Offset(px, plot.top),
        Offset(px, plot.bottom),
        Paint()..color = marker.withValues(alpha: 0.6),
      );
      final t = _text('${peak.round()} Hz', marker);
      final tx = px + 4 + t.width > plot.right ? px - 4 - t.width : px + 4;
      t.paint(canvas, Offset(tx, plot.top));
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      !identical(old.spectrum, spectrum) ||
      old.line != line ||
      old.grid != grid ||
      old.marker != marker ||
      old.labelStyle != labelStyle ||
      old.scaler != scaler;
}
