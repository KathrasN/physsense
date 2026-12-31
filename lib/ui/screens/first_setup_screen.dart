import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app_platform.dart';
import '../../core/controller/telemetry_controller.dart';
import '../../core/models/models.dart';
import '../../core/services/sensor_bridge.dart';
import '../../core/services/service_interfaces.dart';
import '../permission_flow.dart';
import '../widgets/controller_selector.dart';
import 'calibration_screen.dart';
import 'hardware_matrix_screen.dart' show sensorName;

enum _Step { sensors, location, motion, compass, sound }

/// Calibrates this device, one optional step at a time. Steps whose sensor is
/// missing are left out.
class FirstSetupScreen extends StatefulWidget {
  const FirstSetupScreen({super.key, required this.controller});
  final TelemetryController controller;

  @override
  State<FirstSetupScreen> createState() => _FirstSetupScreenState();
}

class _FirstSetupScreenState extends State<FirstSetupScreen> {
  int _index = 0;

  TelemetryController get _c => widget.controller;

  bool _has(SensorSource s) => _c.capabilities[s] == CapabilityStatus.available;

  // Fixed after the first step, where a permission can still add some, so that
  // a step cannot vanish under the user.
  late List<_Step> _steps;

  List<_Step> _findSteps() => [
    _Step.sensors,
    _Step.location,
    if (_has(SensorSource.accelerometer)) _Step.motion,
    if (_has(SensorSource.magnetometer) || _has(SensorSource.compass))
      _Step.compass,
    if (switch (_c.capabilities[SensorSource.microphone]) {
      CapabilityStatus.available || CapabilityStatus.permissionRequired => true,
      _ => false,
    })
      _Step.sound,
  ];

  void _next() {
    final steps = _index == 0 ? _findSteps() : _steps;
    setState(() {
      _steps = steps;
      _index++;
    });
  }

  void _finish() =>
      unawaited(_c.updateCalibration(_c.calibration.copyWith(setupDone: true)));

  @override
  Widget build(BuildContext context) {
    final step = _index == 0 ? _Step.sensors : _steps[_index];
    final isLast = _index > 0 && _index == _steps.length - 1;
    final theme = Theme.of(context);
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _index--);
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Quick setup'),
        ),
        body: SingleChildScrollView(
          // A new step starts at the top.
          key: ValueKey(step),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ControllerSelector(
                listenable: _c,
                select: () => (_index == 0 ? _findSteps() : _steps).length,
                builder: (context, count) => Text(
                  'Step ${_index + 1} of $count',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 4),
              Semantics(
                header: true,
                child: Text(switch (step) {
                  _Step.sensors => 'What this device can measure',
                  _Step.location => 'Altitude and outdoor data',
                  _Step.motion => 'Acceleration and tilt',
                  _Step.compass => 'Compass',
                  _Step.sound => 'Sound level',
                }, style: theme.textTheme.titleLarge),
              ),
              const SizedBox(height: 16),
              switch (step) {
                _Step.sensors => _Sensors(controller: _c),
                _Step.location => _Location(controller: _c),
                _Step.motion => MotionCalibration(controller: _c),
                _Step.compass => _Compass(controller: _c),
                _Step.sound => _Sound(controller: _c),
              },
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: isLast ? _finish : _next,
                child: Text(isLast ? 'Start measuring' : 'Next'),
              ),
              if (!isLast)
                TextButton(onPressed: _finish, child: const Text('Skip setup')),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sensors extends StatelessWidget {
  const _Sensors({required this.controller});
  final TelemetryController controller;

  String _names(bool Function(CapabilityStatus status) test) => [
    for (final MapEntry(:key, :value) in controller.capabilities.entries)
      if (test(value)) sensorName(key),
  ].join(', ');

  static bool _missing(CapabilityStatus s) =>
      s == CapabilityStatus.unavailableHardware ||
      s == CapabilityStatus.restrictedByOs;

  /// Safari asks before it shares motion, and iPhones before the barometer.
  bool get _mustAsk =>
      const [
        SensorSource.accelerometer,
        SensorSource.compass,
        SensorSource.pressure,
      ].any(
        (s) =>
            controller.capabilities[s] == CapabilityStatus.permissionRequired,
      );

  @override
  Widget build(BuildContext context) => ControllerSelector(
    listenable: controller,
    select: () => (_names((s) => !_missing(s)), _names(_missing), _mustAsk),
    builder: (context, s) {
      final (found, absent, mustAsk) = s;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (found.isNotEmpty) 'Found: $found.',
              if (absent.isNotEmpty) 'Not available here: $absent.',
              'The next steps make the readings more accurate on this device. '
                  'They take about three minutes. Each one is optional, and '
                  'you can do them later in Settings.',
              if (mustAsk)
                isWebApp
                    ? 'Your browser asks before it shares the motion sensors. '
                          'Allow them now to calibrate them.'
                    : 'The barometer and step counter need your permission.',
            ].join('\n\n'),
          ),
          if (mustAsk) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => unawaited(
                ensurePermission(
                  context,
                  controller,
                  AppPermission.activityRecognition,
                ),
              ),
              child: Text(
                isWebApp ? 'Use motion sensors' : 'Use barometer and steps',
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _Location extends StatelessWidget {
  const _Location({required this.controller});
  final TelemetryController controller;

  /// Only a barometer reading needs the sea-level pressure.
  bool get _hasBarometer =>
      controller.capabilities[SensorSource.pressure] ==
      CapabilityStatus.available;

  @override
  Widget build(BuildContext context) => ControllerSelector(
    listenable: controller,
    select: () => (
      controller.permissionState(AppPermission.location) ==
          PermissionOutcome.granted,
      controller.isRefreshingEnvironment,
      controller.isQnhAutomatic,
      controller.effectiveQnhHpa,
      controller.calibration.unitSystem,
      controller.environmentError,
    ),
    builder: (context, s) {
      final (granted, refreshing, automatic, qnh, units, error) = s;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _hasBarometer
                ? 'Air pressure changes with the weather, so altitude needs '
                      'the sea-level pressure near you. With your location the '
                      'app looks it up and keeps it current. Outdoor '
                      'temperature and air quality use it too.'
                : 'There is no barometer reading here, so altitude comes from '
                      'your location. Outdoor temperature and air quality use '
                      'it too.',
          ),
          const SizedBox(height: 16),
          if (!granted)
            OutlinedButton(
              onPressed: () => unawaited(
                ensurePermission(context, controller, AppPermission.location),
              ),
              child: const Text('Use my location'),
            )
          else
            Text(
              !_hasBarometer
                  ? 'Done. Location is on.'
                  : automatic
                  ? 'Done. Sea-level pressure near you: '
                        '${formatQnh(qnh, units)}.'
                  : refreshing
                  ? 'Looking up the pressure near you.'
                  : error ??
                        'Location is on. The pressure is looked up when it is '
                            'available.',
            ),
        ],
      );
    },
  );
}

class _Compass extends StatelessWidget {
  const _Compass({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Step away from metal and magnets, and take off a magnetic case. Then '
        'move the phone in a figure of eight for about ten seconds, turning it '
        'as you go. The phone adjusts its own compass.',
      ),
      const SizedBox(height: 16),
      ControllerSelector(
        listenable: controller,
        select: () {
          final r = controller.readingFor(QuantityKind.heading);
          return (
            r.value?.round(),
            r.uncertaintyEstimate?.round(),
            r.confidenceNote,
          );
        },
        builder: (context, s) {
          final (heading, error, note) = s;
          return Text(
            [
              heading == null
                  ? 'No heading yet.'
                  : 'Heading ${heading % 360}°'
                        '${error == null ? '' : ', give or take $error°'}.',
              ?note,
            ].join(' '),
          );
        },
      ),
    ],
  );
}

class _Sound extends StatelessWidget {
  const _Sound({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ControllerSelector(
        listenable: controller,
        select: () => (
          controller.calibration.micTrimDb != 0,
          controller.calibration.micReference,
        ),
        builder: (context, s) {
          final (matched, reference) = s;
          return Text(
            matched
                ? 'Matched. Levels are good to about '
                      '±${reference.errorDb.round()} dB.'
                : 'No phone can work out its own microphone error. Until you '
                      'compare it with a better device, levels can be off by '
                      '10 dB. With no such device at hand, skip this step.',
          );
        },
      ),
      const SizedBox(height: 16),
      MicrophoneMatch(controller: controller),
    ],
  );
}
