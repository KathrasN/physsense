import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Glides to each new value, so that dials move at the frame rate of the
/// screen between readings.
class _Glide extends StatelessWidget {
  const _Glide({required this.target, required this.builder});
  final Offset target;
  final Widget Function(Offset value) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Offset>(
    tween: Tween(end: target),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 90),
    builder: (_, value, _) => builder(value),
  );
}

/// Faint squares, as on engineering paper.
void paintGrid(Canvas canvas, Rect area, Color color, {double step = 16}) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1;
  for (var x = area.left + step; x < area.right; x += step) {
    canvas.drawLine(Offset(x, area.top), Offset(x, area.bottom), paint);
  }
  for (var y = area.top + step; y < area.bottom; y += step) {
    canvas.drawLine(Offset(area.left, y), Offset(area.right, y), paint);
  }
}

/// A round spirit level. The bubble floats to the raised side.
class SpiritLevel extends StatelessWidget {
  const SpiritLevel({super.key, required this.pitch, required this.roll});

  /// Degrees, positive with the top edge raised.
  final double pitch;

  /// Degrees, positive with the right edge lowered.
  final double roll;

  /// Tilt at the rim.
  static const double _range = 30;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AspectRatio(
      aspectRatio: 1,
      child: _Glide(
        target: Offset(-roll, -pitch),
        builder: (value) =>
            CustomPaint(painter: _SpiritLevelPainter(value / _range, scheme)),
      ),
    );
  }
}

class _SpiritLevelPainter extends CustomPainter {
  _SpiritLevelPainter(this.offset, this.scheme);
  final Offset offset;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    final bubble = radius * 0.17;
    final travel = radius - bubble - 3;
    final line = Paint()
      ..color = scheme.outline
      ..style = PaintingStyle.stroke;
    canvas
      ..drawCircle(centre, radius, Paint()..color = scheme.surfaceContainer)
      ..drawCircle(centre, radius, line..strokeWidth = 1.5);
    line
      ..strokeWidth = 1
      ..color = scheme.outlineVariant;
    // Every 10 degrees.
    for (final ring in const [1 / 3, 2 / 3]) {
      canvas.drawCircle(centre, travel * ring, line);
    }
    canvas
      ..drawLine(centre - Offset(radius, 0), centre + Offset(radius, 0), line)
      ..drawLine(centre - Offset(0, radius), centre + Offset(0, radius), line)
      ..drawCircle(
        centre,
        bubble + 3,
        line
          ..color = scheme.onSurface
          ..strokeWidth = 1.5,
      );
    final reach = offset.distance;
    final at = centre + (reach > 1 ? offset / reach : offset) * travel;
    canvas
      ..drawCircle(at, bubble, Paint()..color = scheme.primary)
      ..drawCircle(
        at - Offset(bubble * 0.35, bubble * 0.35),
        bubble * 0.2,
        Paint()..color = scheme.onPrimary.withValues(alpha: 0.35),
      );
  }

  @override
  bool shouldRepaint(_SpiritLevelPainter old) =>
      old.offset != offset || old.scheme != scheme;
}

/// A compass card that turns under a fixed mark.
class CompassDial extends StatefulWidget {
  const CompassDial({super.key, required this.heading});

  /// Degrees clockwise from north.
  final double heading;

  @override
  State<CompassDial> createState() => _CompassDialState();
}

class _CompassDialState extends State<CompassDial> {
  /// Not limited to a full turn, so that 359 to 0 is one step, not a spin.
  late double _turned = widget.heading;

  @override
  void didUpdateWidget(CompassDial old) {
    super.didUpdateWidget(old);
    _turned += (widget.heading - _turned + 180) % 360 - 180;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AspectRatio(
      aspectRatio: 1,
      child: _Glide(
        target: Offset(_turned, 0),
        builder: (value) => CustomPaint(
          painter: _CompassPainter(
            value.dx,
            theme.colorScheme,
            theme.textTheme.titleSmall!,
          ),
        ),
      ),
    );
  }
}

class _CompassPainter extends CustomPainter {
  _CompassPainter(this.heading, this.scheme, this.style);
  final double heading;
  final ColorScheme scheme;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2 - 1;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..drawCircle(
        Offset.zero,
        radius,
        Paint()..color = scheme.surfaceContainer,
      )
      ..drawCircle(
        Offset.zero,
        radius,
        Paint()
          ..color = scheme.outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..save()
      ..rotate(-heading * math.pi / 180);
    for (var degrees = 0; degrees < 360; degrees += 10) {
      final isMain = degrees % 30 == 0;
      canvas
        ..drawLine(
          Offset(0, -radius + 3),
          Offset(0, -radius + (isMain ? 12 : 7)),
          Paint()
            ..color = isMain ? scheme.onSurface : scheme.outline
            ..strokeWidth = isMain ? 1.5 : 1,
        )
        ..rotate(10 * math.pi / 180);
    }
    for (final (name, turn) in const [('N', 0), ('E', 1), ('S', 2), ('W', 3)]) {
      final text = TextPainter(
        text: TextSpan(
          text: name,
          style: style.copyWith(
            fontSize: radius * 0.27,
            color: name == 'N' ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas
        ..save()
        ..rotate(turn * math.pi / 2);
      text.paint(canvas, Offset(-text.width / 2, -radius + 14));
      canvas.restore();
      text.dispose();
    }
    canvas.restore();
    // The fixed mark, and the direction the top of the phone points.
    final mark = Path()
      ..moveTo(-6, -radius - 1)
      ..lineTo(6, -radius - 1)
      ..lineTo(0, -radius + 11)
      ..close();
    canvas
      ..drawPath(mark, Paint()..color = scheme.error)
      ..drawCircle(Offset.zero, 2.5, Paint()..color = scheme.onSurface)
      ..restore();
  }

  @override
  bool shouldRepaint(_CompassPainter old) =>
      old.heading != heading || old.scheme != scheme || old.style != style;
}

/// A meter with a needle for sound level, 20 to 120 dB. The figure goes in
/// [child], under the needle.
class SoundMeter extends StatelessWidget {
  const SoundMeter({
    super.key,
    required this.level,
    required this.peak,
    required this.child,
  });
  final double? level;
  final double? peak;
  final Widget child;

  static const double _min = 20;
  static const double _max = 120;

  static double _fraction(double? db) => db == null || !db.isFinite
      ? 0
      : ((db - _min) / (_max - _min)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AspectRatio(
            aspectRatio: 1.75,
            child: _Glide(
              target: Offset(_fraction(level), _fraction(peak)),
              builder: (value) => CustomPaint(
                painter: _SoundMeterPainter(
                  level: value.dx,
                  peak: peak == null ? null : value.dy,
                  isOn: level != null,
                  scheme: theme.colorScheme,
                  style: theme.textTheme.labelMedium!,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _SoundMeterPainter extends CustomPainter {
  _SoundMeterPainter({
    required this.level,
    required this.peak,
    required this.isOn,
    required this.scheme,
    required this.style,
  });
  final double level;
  final double? peak;
  final bool isOn;
  final ColorScheme scheme;
  final TextStyle style;

  static const double _start = -math.pi * 0.82;
  static const double _sweep = math.pi * 0.64;

  @override
  void paint(Canvas canvas, Size size) {
    final face = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas
      ..drawRRect(face, Paint()..color = scheme.surfaceContainerLow)
      ..save()
      ..clipRRect(face);
    paintGrid(
      canvas,
      Offset.zero & size,
      scheme.outlineVariant.withValues(alpha: 0.45),
    );
    final pivot = Offset(size.width / 2, size.height * 1.04);
    final radius = size.height * 0.8;
    Offset at(double fraction, double r) {
      final angle = _start + _sweep * fraction;
      return pivot + Offset(math.cos(angle), math.sin(angle)) * r;
    }

    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: radius),
      _start,
      _sweep,
      false,
      Paint()
        ..color = scheme.onSurface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    // From 85 dB, where hearing protection rules commonly begin.
    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: radius - 5),
      _start + _sweep * 0.65,
      _sweep * 0.35,
      false,
      Paint()
        ..color = scheme.error
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
    for (var db = 20; db <= 120; db += 5) {
      final f = (db - 20) / 100;
      final isMain = db % 20 == 0;
      canvas.drawLine(
        at(f, radius),
        at(
          f,
          radius +
              (isMain
                  ? 12
                  : db % 10 == 0
                  ? 8
                  : 5),
        ),
        Paint()
          ..color = scheme.onSurface
          ..strokeWidth = isMain ? 2 : 1,
      );
      if (!isMain) continue;
      final text = TextPainter(
        text: TextSpan(
          text: '$db',
          style: style.copyWith(color: scheme.onSurface),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        at(f, radius + 22) - Offset(text.width / 2, text.height / 2),
      );
      text.dispose();
    }
    final peak = this.peak;
    if (peak != null) {
      canvas.drawLine(
        at(peak, radius - 14),
        at(peak, radius + 4),
        Paint()
          ..color = scheme.error
          ..strokeWidth = 3,
      );
    }
    canvas
      ..drawLine(
        at(level, size.height * 0.12),
        at(level, radius - 3),
        Paint()
          ..color = isOn ? scheme.primary : scheme.outline
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(
        pivot,
        size.height * 0.16,
        Paint()..color = scheme.surfaceContainerHighest,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SoundMeterPainter old) =>
      old.level != level ||
      old.peak != peak ||
      old.isOn != isOn ||
      old.scheme != scheme ||
      old.style != style;
}

/// The bands of an air quality scale, with a mark on the current one.
class BandStrip extends StatelessWidget {
  const BandStrip({super.key, required this.band, required this.count});
  final int band;
  final int count;

  static const List<Color> _ramp = [
    Color(0xFF4CAF50),
    Color(0xFFF2D21B),
    Color(0xFFF08A1D),
    Color(0xFFD93A2B),
    Color(0xFF8E4A9E),
    Color(0xFF6E1F2E),
  ];

  static Color _colorOf(int i, int count) => count < 2
      ? _ramp.first
      : _ramp[(i * (_ramp.length - 1) / (count - 1)).round()];

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 14,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(
            child: SizedBox(
              height: i == band ? 14 : 4,
              child: ColoredBox(
                color: _colorOf(
                  i,
                  count,
                ).withValues(alpha: i == band ? 1 : 0.55),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}
