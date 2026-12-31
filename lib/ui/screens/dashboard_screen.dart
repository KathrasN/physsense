import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_platform.dart';
import '../../core/controller/telemetry_controller.dart';
import '../../core/models/models.dart';
import '../../core/physics/physics.dart';
import '../../core/services/service_interfaces.dart';
import '../permission_flow.dart';
import '../quantity_presentation.dart';
import '../widgets/controller_selector.dart';
import '../widgets/instruments.dart';
import '../widgets/provenance_badge.dart' show provenanceLabel;
import '../widgets/reading_row.dart';
import '../widgets/record_panel.dart';
import '../widgets/web_link.dart';
import 'quantity_detail_screen.dart';

/// Which permission unlocks a reading that reports `permissionRequired`.
AppPermission? _permissionFor(QuantityReading r) => switch (r.kind) {
  _ when r.provenance == ProvenanceTier.externalApi => AppPermission.location,
  QuantityKind.acousticSpl ||
  QuantityKind.dominantFrequency => AppPermission.microphone,
  QuantityKind.ambientLight => AppPermission.camera,
  QuantityKind.altitude ||
  QuantityKind.wifiRssi ||
  QuantityKind.cellularDbm => AppPermission.location,
  // On iOS the barometer sits behind the same motion permission as steps.
  QuantityKind.stepCadence ||
  QuantityKind.barometricPressure => AppPermission.activityRecognition,
  // Safari asks before it shares any motion.
  QuantityKind.acceleration ||
  QuantityKind.vibration ||
  QuantityKind.tilt ||
  QuantityKind.gyroscope ||
  QuantityKind.heading when isWebApp => AppPermission.activityRecognition,
  _ => null,
};

enum _Place { dial, card, unavailable, needsMotion, hidden }

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.controller});
  final TelemetryController controller;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  TelemetryController get _c => widget.controller;

  Future<void> _refresh() => _c.refreshEnvironment(force: true);

  Future<void> _allow(AppPermission permission) async {
    final granted = await ensurePermission(context, _c, permission);
    if (granted && permission == AppPermission.location) {
      await _c.refreshEnvironment();
    }
  }

  Future<void> _measureSound() async {
    if (await ensurePermission(context, _c, AppPermission.microphone)) {
      // The user may have moved to another tab while the prompt was open.
      if (mounted) await _c.startMicrophone();
    }
  }

  void _open(QuantityKind kind) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuantityDetailScreen(controller: _c, kind: kind),
      ),
    ),
  );

  _Place _placeOf(QuantityReading r) {
    if (r.hasValue) {
      return r.kind == QuantityKind.tilt || r.kind == QuantityKind.heading
          ? _Place.dial
          : _Place.card;
    }
    if (r.status == CapabilityStatus.unavailableHardware ||
        r.status == CapabilityStatus.restrictedByOs) {
      return _Place.unavailable;
    }
    // One prompt covers them all, so one button does too.
    if (isWebApp &&
        r.status == CapabilityStatus.permissionRequired &&
        _permissionFor(r) == AppPermission.activityRecognition) {
      return _Place.needsMotion;
    }
    // Covered by the sound level card and by the outdoor notice.
    if (r.kind == QuantityKind.dominantFrequency && !_c.isMicrophoneActive ||
        r.provenance == ProvenanceTier.externalApi) {
      return _Place.hidden;
    }
    return _Place.card;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('PhysSense'),
      actions: [_UnitToggle(controller: _c)],
    ),
    body: SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gutter = 20.0;
            const maxContent = 1100.0;
            final width = math.min(
              constraints.maxWidth - 2 * gutter,
              maxContent,
            );
            final side = (constraints.maxWidth - width) / 2;
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final columns = width >= 700 * math.max(1, scale) ? 2 : 1;
            return SingleChildScrollView(
              key: const PageStorageKey('dashboard'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(side, 4, side, 32),
              child: _groups(columns),
            );
          },
        ),
      ),
    ),
  );

  Widget _groups(int columns) => ControllerSelector<String>(
    listenable: _c,
    // Changes only when a card moves between groups, not with every value.
    select: () => [
      for (final k in QuantityKind.values)
        () {
          final r = _c.readingFor(k);
          return '${r.provenance.index}${_placeOf(r).index}';
        }(),
    ].join(','),
    builder: (context, _) {
      final cards = <ProvenanceTier, List<QuantityKind>>{};
      final dials = <QuantityKind>[];
      final unavailable = <QuantityReading>[];
      final missingOutdoor = <QuantityKind>[];
      var needsMotion = false;
      for (final kind in QuantityKind.values) {
        final r = _c.readingFor(kind);
        switch (_placeOf(r)) {
          case _Place.dial:
            dials.add(kind);
          case _Place.card:
            (cards[r.provenance] ??= []).add(kind);
          case _Place.unavailable:
            unavailable.add(r);
          case _Place.needsMotion:
            needsMotion = true;
          case _Place.hidden:
            // An available one without a value has nothing to add here.
            if (r.provenance == ProvenanceTier.externalApi &&
                r.status != CapabilityStatus.available) {
              missingOutdoor.add(kind);
            }
        }
      }
      final onDevice = cards[ProvenanceTier.onDeviceHardware] ?? const [];
      final estimates = cards[ProvenanceTier.platformProxy] ?? const [];
      final outdoor = cards[ProvenanceTier.externalApi] ?? const [];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (dials.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, kind) in dials.indexed) ...[
                  if (i > 0) const SizedBox(width: 20),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: _Dial(
                          controller: _c,
                          kind: kind,
                          onOpen: () => _open(kind),
                        ),
                      ),
                    ),
                  ),
                ],
                // Alone, a dial would fill the whole width.
                if (dials.length == 1) const Expanded(child: SizedBox()),
              ],
            ),
          const SizedBox(height: 12),
          if (needsMotion) ...[
            _MotionNotice(
              onAllow: () => _allow(AppPermission.activityRecognition),
            ),
            const SizedBox(height: 12),
          ],
          ControllerSelector<bool>(
            listenable: _c,
            select: () => _c.motionCalibrationDrifted,
            builder: (context, drifted) => drifted
                ? const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'Acceleration and tilt have drifted since you '
                          'calibrated them. Calibrate the accelerometer again '
                          'in Settings.',
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          RecordPanel(controller: _c),
          if (onDevice.isNotEmpty) ...[
            const _SectionHeader(
              title: 'Measured by this phone',
              subtitle: 'Read directly from its sensors.',
            ),
            _grid(onDevice, columns),
          ],
          if (estimates.isNotEmpty) ...[
            const _SectionHeader(
              title: 'Estimated by this phone',
              subtitle: 'Calculated from sensors, so less certain.',
            ),
            _grid(estimates, columns),
          ],
          _OutdoorHeader(controller: _c, onRefresh: _refresh),
          if (outdoor.isEmpty)
            _OutdoorNotice(
              controller: _c,
              onAllow: () => _allow(AppPermission.location),
              onRetry: _refresh,
            )
          else ...[
            _grid(outdoor, columns),
            if (missingOutdoor.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _Muted(
                  'No data right now: '
                  '${missingOutdoor.map((k) => QuantityPresentation.of(k).title).join(', ')}.',
                ),
              ),
          ],
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: _Muted(
              'Weather and air quality data by Open-Meteo.com, licensed under '
              'CC BY 4.0 (creativecommons.org/licenses/by/4.0). Units may be '
              'converted and values rounded.',
            ),
          ),
          ControllerSelector<String?>(
            listenable: _c,
            select: () => _c.environmentStation?.provider,
            builder: (context, provider) => provider == null
                ? const SizedBox.shrink()
                : _Muted('Station data by $provider, through OpenAQ.org.'),
          ),
          const OpenMeteoLink(),
          if (unavailable.isNotEmpty) ...[
            const SizedBox(height: 24),
            _Unavailable(readings: unavailable, onOpen: _open),
          ],
        ],
      );
    },
  );

  Widget _grid(List<QuantityKind> kinds, int columns) {
    const gap = 32.0;
    return Column(
      children: [
        for (var i = 0; i < kinds.length; i += columns)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = i; j < i + columns; j++) ...[
                if (j > i) const SizedBox(width: gap),
                Expanded(
                  child: j < kinds.length
                      ? _row(kinds[j])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
      ],
    );
  }

  /// Everything a row shows. The controller builds a new reading on each
  /// call, so readings themselves cannot be compared.
  Object _rowContent(QuantityKind kind) {
    final r = _c.readingFor(kind);
    final history = _c.historyFor(kind);
    return (
      (r.value, r.unit, r.status, r.provenance, r.thermalSeverity),
      (r.uncertaintyEstimate, r.isClipped, r.confidenceNote),
      _staleAge(r),
      _c.calibration.unitSystem,
      history.length,
      history.isEmpty ? null : history.last,
      _c.isMicrophoneActive,
    );
  }

  String? _staleAge(QuantityReading r) => r.isStale
      ? formatAge(
          DateTime.now().difference(_c.environmentFetchedAt ?? r.timestamp),
        )
      : null;

  Widget _row(QuantityKind kind) => ControllerSelector<Object>(
    key: ValueKey(kind),
    listenable: _c,
    select: () => _rowContent(kind),
    builder: (context, _) {
      final reading = _c.readingFor(kind);
      final (message, label, action) = _actionFor(
        reading,
        _c.isMicrophoneActive,
      );
      final scale = _scaleOf(reading);
      final index = reading.value;
      final band = scale == null || index == null
          ? null
          : airQualityBand(scale, index);
      return ReadingRow(
        reading: reading,
        history: _c.historyFor(kind),
        units: _c.calibration.unitSystem,
        onOpen: () => _open(kind),
        message: message,
        staleAge: _staleAge(reading),
        caption: band == null ? null : airQualityCategory(scale!, index!),
        footer: band == null
            ? null
            : BandStrip(band: band.band, count: band.count),
        actionLabel: label,
        onAction: action,
      );
    },
  );

  static AirQualityScale? _scaleOf(QuantityReading r) => switch (r.kind) {
    QuantityKind.airQuality => AirQualityScale.us,
    QuantityKind.localAirQuality =>
      AirQualityScale.values.where((s) => s.label == r.unit).firstOrNull,
    _ => null,
  };

  (String, String?, VoidCallback?) _actionFor(
    QuantityReading r,
    bool micActive,
  ) {
    if (r.kind == QuantityKind.acousticSpl) {
      return micActive
          ? (
              _c.isMicrophoneSilent
                  ? 'No sound is reaching the app'
                  : 'Listening',
              'Stop microphone',
              () => unawaited(_c.stopMicrophone()),
            )
          : (
              r.status == CapabilityStatus.offlineOrUnavailable
                  ? 'The microphone could not be used'
                  : 'Microphone is off',
              'Measure sound',
              () => unawaited(_measureSound()),
            );
    }
    if (r.status == CapabilityStatus.permissionRequired) {
      final permission = _permissionFor(r);
      return (
        statusLabel(r.status),
        permission == null ? null : 'Allow access',
        permission == null ? null : () => unawaited(_allow(permission)),
      );
    }
    return (
      r.confidenceNote ??
          (r.status == CapabilityStatus.available
              ? 'Waiting for a reading'
              : statusLabel(r.status)),
      null,
      null,
    );
  }
}

/// Tilt or heading, drawn as the instrument that measures it.
class _Dial extends StatelessWidget {
  const _Dial({
    required this.controller,
    required this.kind,
    required this.onOpen,
  });
  final TelemetryController controller;
  final QuantityKind kind;
  final VoidCallback onOpen;

  static const _points = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final theme = Theme.of(context);
      final r = controller.readingFor(kind);
      final value = r.value ?? 0;
      final shown = formatReading(r, controller.calibration.unitSystem);
      final isHeading = kind == QuantityKind.heading;
      final title = QuantityPresentation.of(kind).title;
      final point = isHeading ? _points[(value / 45).round() % 8] : null;
      return Semantics(
        container: true,
        button: true,
        label: [
          '$title, ${shown.value} ${shown.unit}',
          ?point,
          'Source: ${provenanceLabel(r.provenance)}',
        ].join(', '),
        hint: 'Opens details',
        onTap: onOpen,
        excludeSemantics: true,
        child: InkWell(
          onTap: onOpen,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(4),
                child: isHeading
                    ? CompassDial(heading: value)
                    : SpiritLevel(
                        pitch: r.secondaryValues['pitch'] ?? 0,
                        roll: r.secondaryValues['roll'] ?? 0,
                      ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${shown.value}${shown.unit}${point == null ? '' : ' $point'}',
                  style: theme.textTheme.headlineLarge,
                ),
              ),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _UnitToggle extends StatelessWidget {
  const _UnitToggle({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => ControllerSelector<UnitSystem>(
    listenable: controller,
    select: () => controller.calibration.unitSystem,
    builder: (context, units) {
      final isMetric = units == UnitSystem.metric;
      return Tooltip(
        message: isMetric ? 'Switch to imperial' : 'Switch to metric',
        child: TextButton.icon(
          onPressed: () => unawaited(
            controller.updateCalibration(
              controller.calibration.copyWith(
                unitSystem: isMetric ? UnitSystem.imperial : UnitSystem.metric,
              ),
            ),
          ),
          icon: const Icon(Icons.swap_horiz, size: 18),
          // The app bar has a fixed height, so its text is capped.
          label: Text(
            isMetric ? 'Metric' : 'Imperial',
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.3),
          ),
        ),
      );
    },
  );
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 32, bottom: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        _Muted(subtitle),
      ],
    ),
  );
}

class _OutdoorHeader extends StatelessWidget {
  const _OutdoorHeader({required this.controller, required this.onRefresh});
  final TelemetryController controller;
  final Future<void> Function() onRefresh;

  /// No coordinates: people share screenshots.
  static String? _place(LocationFix? fix, UnitSystem units) {
    if (fix == null) return null;
    final accuracy = fix.accuracyM;
    final shown = accuracy == null
        ? null
        : convertForDisplay(accuracy, 'm', units);
    return 'For your current location'
        '${shown == null ? '' : ' (± ${shown.value.round()} ${shown.unit})'}.';
  }

  static String? _stationText(StationInfo? s, UnitSystem units) {
    if (s == null) return null;
    final distance = units == UnitSystem.metric
        ? '${s.distanceKm.toStringAsFixed(1)} km'
        : '${(s.distanceKm / 1.609344).toStringAsFixed(1)} mi';
    return 'Air quality measured at ${s.name}, $distance away, '
        '${formatAge(DateTime.now().difference(s.measuredAt))}.';
  }

  @override
  Widget build(BuildContext context) =>
      ControllerSelector<(bool, String?, String?, String?, String?)>(
        listenable: controller,
        select: () {
          final at = controller.environmentFetchedAt;
          final units = controller.calibration.unitSystem;
          return (
            controller.isRefreshingEnvironment,
            at == null ? null : formatAge(DateTime.now().difference(at)),
            controller.environmentError,
            _place(controller.environmentLocation, units),
            _stationText(controller.environmentStation, units),
          );
        },
        builder: (context, s) {
          final (refreshing, age, error, place, station) = s;
          final theme = Theme.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: _SectionHeader(
                      title: 'Outdoor conditions here',
                      subtitle: refreshing
                          ? 'Updating'
                          : age == null
                          ? 'From online services, not measured by this phone.'
                          : 'From online services, not measured by this '
                                'phone. Updated $age.',
                    ),
                  ),
                  if (age != null)
                    IconButton(
                      tooltip: 'Refresh outdoor data',
                      onPressed: refreshing
                          ? null
                          : () => unawaited(onRefresh()),
                      icon: const Icon(Icons.refresh),
                    ),
                ],
              ),
              if (place != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _Muted([place, ?station].join(' ')),
                ),
              // Without any data the notice below carries the error.
              if (error != null && age != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    error,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

class _OutdoorNotice extends StatelessWidget {
  const _OutdoorNotice({
    required this.controller,
    required this.onAllow,
    required this.onRetry,
  });
  final TelemetryController controller;
  final Future<void> Function() onAllow;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) =>
      ControllerSelector<(bool, bool, String?)>(
        listenable: controller,
        select: () => (
          controller.isRefreshingEnvironment,
          controller.permissionState(AppPermission.location) ==
              PermissionOutcome.granted,
          controller.environmentError,
        ),
        builder: (context, s) {
          final (refreshing, granted, error) = s;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    refreshing
                        ? 'Fetching outdoor data'
                        : !granted
                        ? 'Temperature, humidity, UV and air quality need your '
                              'location.'
                        : error ?? 'No outdoor data yet.',
                  ),
                  if (!refreshing) ...[
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () =>
                          unawaited(granted ? onRetry() : onAllow()),
                      child: Text(granted ? 'Try again' : 'Use my location'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
}

class _MotionNotice extends StatelessWidget {
  const _MotionNotice({required this.onAllow});
  final Future<void> Function() onAllow;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tilt, heading, acceleration, vibration and rotation need the '
            'motion sensors.',
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => unawaited(onAllow()),
            child: const Text('Use motion sensors'),
          ),
        ],
      ),
    ),
  );
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.readings, required this.onOpen});
  final List<QuantityReading> readings;
  final void Function(QuantityKind) onOpen;

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      // Its own, or it would share the scroll position's storage slot.
      key: const PageStorageKey('unavailable'),
      shape: const Border(),
      title: Text(
        'Not available ${isWebApp ? 'in this browser' : 'on this phone'} '
        '(${readings.length})',
      ),
      children: [
        for (final r in readings)
          ListTile(
            leading: Icon(QuantityPresentation.of(r.kind).icon),
            title: Text(QuantityPresentation.of(r.kind).title),
            subtitle: Text(statusLabel(r.status)),
            onTap: () => onOpen(r.kind),
          ),
      ],
    ),
  );
}
