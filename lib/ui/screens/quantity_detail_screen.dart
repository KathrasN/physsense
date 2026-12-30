import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/controller/telemetry_controller.dart';
import '../../core/models/models.dart';
import '../../core/physics/physics.dart';
import '../../core/services/service_interfaces.dart';
import '../permission_flow.dart';
import '../quantity_presentation.dart';
import '../theme/app_theme.dart';
import '../widgets/controller_selector.dart';
import '../widgets/provenance_badge.dart';
import '../widgets/sparkline.dart';
import 'calibration_screen.dart' show formatQnh, parseUserNumber;

/// Everything known about one quantity.
class QuantityDetailScreen extends StatelessWidget {
  const QuantityDetailScreen({
    super.key,
    required this.controller,
    required this.kind,
  });
  final TelemetryController controller;
  final QuantityKind kind;

  @override
  Widget build(BuildContext context) {
    final presentation = QuantityPresentation.of(kind);
    final usesField =
        kind == QuantityKind.magnetometer || kind == QuantityKind.heading;
    return Scaffold(
      appBar: AppBar(title: Text(presentation.title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) =>
                  _Live(controller: controller, kind: kind),
            ),
            if (usesField) _InterferenceWarning(controller: controller),
            if (kind == QuantityKind.altitude)
              _QnhControls(controller: controller),
            const SizedBox(height: 24),
            const _Heading('What this is'),
            Text(presentation.explanation),
            const SizedBox(height: 16),
            const _Heading('Limits'),
            Text(presentation.limits),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class _Live extends StatelessWidget {
  const _Live({required this.controller, required this.kind});
  final TelemetryController controller;
  final QuantityKind kind;

  AppPermission get _permission => switch (kind) {
    QuantityKind.acousticSpl ||
    QuantityKind.dominantFrequency => AppPermission.microphone,
    // On iOS the barometer sits behind the same motion permission as steps.
    QuantityKind.stepCadence ||
    QuantityKind.barometricPressure ||
    // Safari asks before it shares any motion.
    QuantityKind.acceleration ||
    QuantityKind.vibration ||
    QuantityKind.tilt ||
    QuantityKind.gyroscope ||
    QuantityKind.heading => AppPermission.activityRecognition,
    QuantityKind.ambientLight => AppPermission.camera,
    _ => AppPermission.location,
  };

  Future<void> _grant(BuildContext context) async {
    final granted = await ensurePermission(context, controller, _permission);
    if (granted && _permission == AppPermission.camera) {
      await controller.updateCalibration(
        controller.calibration.copyWith(enableCameraLuxProxy: true),
      );
    }
  }

  static ({String label, String unit}) _secondary(String key, String unit) =>
      switch (key) {
        'x' || 'y' || 'z' => (label: '${key.toUpperCase()} axis', unit: unit),
        'magnetic' => (label: 'From magnetic north', unit: '°'),
        'pitch' => (label: 'Pitch', unit: '°'),
        'roll' => (label: 'Roll', unit: '°'),
        'barometric' => (label: 'From air pressure', unit: 'm'),
        'gnss' => (label: 'From satellites', unit: 'm'),
        'dBFS' => (label: 'Digital level', unit: 'dBFS'),
        'dBA' => (label: 'A-weighted', unit: 'dBA'),
        'dBC' => (label: 'C-weighted', unit: 'dBC'),
        'dBZ' => (label: 'Unweighted', unit: 'dBZ'),
        _ => (label: key, unit: unit),
      };

  static String _join(({String value, String unit}) f) =>
      f.unit.isEmpty ? f.value : '${f.value} ${f.unit}';

  /// Converted as a difference: 2 °C of uncertainty is 3.6 °F, not 35.6.
  static String _uncertainty(QuantityReading r, UnitSystem units) {
    final base = r.value ?? 0;
    final low = convertForDisplay(base, r.unit, units);
    final high = convertForDisplay(
      base + r.uncertaintyEstimate!,
      r.unit,
      units,
    );
    final delta = (high.value - low.value).abs();
    var decimals = low.unit == 'inHg'
        ? 2
        : QuantityPresentation.of(r.kind).decimals;
    while (delta > 0 &&
        decimals < 4 &&
        double.parse(delta.toStringAsFixed(decimals)) == 0) {
      decimals++;
    }
    return '±${_join((value: delta.toStringAsFixed(decimals), unit: low.unit))}';
  }

  static String _time(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} '
        '${two(l.hour)}:${two(l.minute)}:${two(l.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final units = controller.calibration.unitSystem;
    final reading = controller.readingFor(kind);
    final shown = formatReading(reading, units);
    final history = [
      for (final p in controller.historyFor(kind))
        if (p.value.isFinite) p,
    ];
    final note = reading.confidenceNote;
    // 'Available' would be a poor explanation for a missing value.
    final why = reading.status == CapabilityStatus.available
        ? 'No reading yet'
        : statusLabel(reading.status);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            label: reading.hasValue ? _join(shown) : 'No value, $why',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(shown.value, style: theme.textTheme.displayLarge),
                  if (shown.unit.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      shown.unit,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ProvenanceBadge(tier: reading.provenance),
        ),
        if (!reading.hasValue) ...[
          const SizedBox(height: 12),
          Text(why, style: theme.textTheme.titleMedium),
          if (reading.status == CapabilityStatus.permissionRequired) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                onPressed: () => unawaited(_grant(context)),
                child: const Text('Allow access'),
              ),
            ),
          ],
        ],
        if (reading.isStale) ...[
          const SizedBox(height: 12),
          const Text('Out of date. The last refresh failed.'),
        ],
        if (reading.isClipped) ...[
          const SizedBox(height: 12),
          Text(
            'Too loud for this microphone. The true level is higher.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (note != null) ...[
          const SizedBox(height: 12),
          Text(note, style: muted),
        ],
        if (history.length >= 2) ...[
          const SizedBox(height: 16),
          Sparkline(
            points: [
              for (final p in history)
                HistoryPoint(
                  p.timestamp,
                  convertForDisplay(p.value, reading.unit, units).value,
                ),
            ],
            color: context.provenanceColor(reading.provenance),
            height: 160,
            showGrid: true,
          ),
        ],
        if (history.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final (label, value) in _statistics(history))
            _Row(label, _join(formatValue(kind, value, reading.unit, units))),
        ],
        const Divider(height: 24),
        for (final e in reading.secondaryValues.entries)
          _Row(
            _secondary(e.key, reading.unit).label,
            _join(
              formatValue(
                kind,
                e.value,
                _secondary(e.key, reading.unit).unit,
                units,
              ),
            ),
          ),
        if (reading.uncertaintyEstimate != null)
          _Row('Uncertainty', _uncertainty(reading, units)),
        _Row('Source', reading.sourceLabel),
        if (reading.hasValue) _Row('Updated', _time(reading.timestamp)),
      ],
    );
  }

  List<(String, double)> _statistics(List<HistoryPoint> history) {
    final values = [for (final p in history) p.value];
    double mean(Iterable<double> v) =>
        v.reduce((a, b) => a + b) / values.length;
    if (kind == QuantityKind.heading) {
      // Angles wrap: the mean of 350 and 10 is 0, and min and max mean
      // nothing.
      final radians = values.map((v) => v * math.pi / 180);
      final angle = math.atan2(
        mean(radians.map(math.sin)),
        mean(radians.map(math.cos)),
      );
      return [('Mean direction', angle * 180 / math.pi % 360)];
    }
    final average = kind == QuantityKind.acousticSpl
        ? 10 *
              math.log(
                mean(values.map((v) => math.pow(10, v / 10).toDouble())),
              ) /
              math.ln10
        : mean(values);
    return [
      ('Minimum', values.reduce(math.min)),
      ('Maximum', values.reduce(math.max)),
      (
        kind == QuantityKind.acousticSpl ? 'Mean (sound energy)' : 'Mean',
        average,
      ),
    ];
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Text(value, style: theme.textTheme.titleSmall),
          ],
        ),
      ),
    );
  }
}

class _InterferenceWarning extends StatelessWidget {
  const _InterferenceWarning({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => ControllerSelector<bool>(
    listenable: controller,
    select: () {
      final field = controller.readingFor(QuantityKind.magnetometer).value;
      return field != null && hasMagneticInterference(field);
    },
    builder: (context, disturbed) {
      if (!disturbed) return const SizedBox.shrink();
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(3),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    "Magnetic interference. The Earth's field is 25 to 65 µT, "
                    'and this reading is outside that. Heading will be '
                    'wrong. Move away from metal and magnets, or remove a '
                    'magnetic case.',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _QnhControls extends StatelessWidget {
  const _QnhControls({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => ControllerSelector(
    listenable: controller,
    select: () => (
      qnh: controller.effectiveQnhHpa,
      isAuto: controller.isQnhAutomatic,
      wantsAuto: controller.calibration.useAutoQnh,
      units: controller.calibration.unitSystem,
      hasPressure:
          controller.readingFor(QuantityKind.barometricPressure).value != null,
    ),
    builder: (context, s) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Heading('Sea-level pressure (QNH)'),
              Text(
                formatQnh(s.qnh, s.units),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                s.isAuto
                    ? 'Automatic, from Open-Meteo'
                    : s.wantsAuto
                    ? 'Automatic, but there is no online value yet'
                    : 'Manual',
              ),
              if (!s.wantsAuto) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: () => unawaited(
                      controller.updateCalibration(
                        controller.calibration.copyWith(useAutoQnh: true),
                      ),
                    ),
                    child: const Text('Use automatic'),
                  ),
                ),
              ],
              const Divider(height: 32),
              if (s.hasPressure)
                _KnownAltitude(
                  key: ValueKey(s.units),
                  controller: controller,
                  units: s.units,
                )
              else
                const Text(
                  'To calibrate with a known altitude, the app needs a '
                  'reading from the barometer. There is none right now.',
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _KnownAltitude extends StatefulWidget {
  const _KnownAltitude({
    super.key,
    required this.controller,
    required this.units,
  });
  final TelemetryController controller;
  final UnitSystem units;

  @override
  State<_KnownAltitude> createState() => _KnownAltitudeState();
}

class _KnownAltitudeState extends State<_KnownAltitude> {
  // Just beyond the lowest shore and the highest summit on land.
  static const double _minM = -450;
  static const double _maxM = 9000;

  final TextEditingController _text = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final typed = parseUserNumber(_text.text);
    final one = convertForDisplay(1, 'm', widget.units);
    if (typed == null) {
      setState(() => _error = 'Enter your altitude as a number');
      return;
    }
    final metres = typed / one.value;
    if (metres < _minM || metres > _maxM) {
      setState(
        () => _error =
            'Enter an altitude from ${(_minM * one.value).ceil()} to '
            '${(_maxM * one.value).floor()} ${one.unit}',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await widget.controller.calibrateToKnownAltitude(metres);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (!ok) {
            _error =
                'That does not fit the current air pressure. Check the '
                'altitude and the unit.';
          }
        });
      }
    }
    if (!ok || !mounted) return;
    _text.clear();
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Altitude calibrated')));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('I know my altitude', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      const Text(
        'Type the height above sea level from a map or sign. The app works '
        'out the sea-level pressure from it.',
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _text,
        keyboardType: const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        textInputAction: TextInputAction.done,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: 'Altitude',
          suffixText: convertForDisplay(1, 'm', widget.units).unit,
          errorText: _error,
          errorMaxLines: 6,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => unawaited(_submit()),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: _busy ? null : _submit,
          child: const Text('Calibrate'),
        ),
      ),
    ],
  );
}
