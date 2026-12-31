import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app_platform.dart';
import '../../core/controller/telemetry_controller.dart';
import '../../core/models/models.dart';
import '../../core/services/sensor_bridge.dart';
import '../../core/services/service_interfaces.dart';
import '../permission_flow.dart';
import '../quantity_presentation.dart';
import '../widgets/controller_selector.dart';
import '../widgets/provenance_badge.dart';

typedef _SourceInfo = ({
  String name,
  IconData icon,
  String powers,
  String missing,
});

_SourceInfo _infoFor(SensorSource s) => switch (s) {
  SensorSource.pressure => (
    name: 'Barometer',
    icon: Icons.speed_outlined,
    powers: 'Air pressure and altitude',
    missing:
        'Many budget phones and tablets have no barometer. On iPhone it needs '
        'motion permission.',
  ),
  SensorSource.accelerometer => (
    name: 'Accelerometer',
    icon: Icons.open_with,
    powers: 'Acceleration, vibration, tilt and heading',
    missing: 'Nearly every phone has one, so a missing one may be a fault.',
  ),
  SensorSource.gyroscope => (
    name: 'Gyroscope',
    icon: Icons.threesixty,
    powers: 'Rotation rate',
    missing: 'Some budget phones leave it out.',
  ),
  SensorSource.magnetometer => (
    name: 'Magnetometer',
    icon: Icons.sensors,
    powers: 'Magnetic field and heading',
    missing: 'Some budget phones and tablets leave it out.',
  ),
  SensorSource.light => (
    name: 'Light sensor',
    icon: Icons.light_mode_outlined,
    powers: 'Light',
    missing: 'iPhones have a light sensor, but iOS does not let apps read it.',
  ),
  SensorSource.cameraExposure => (
    name: 'Camera exposure',
    icon: Icons.photo_camera_outlined,
    powers: 'Optional light estimate on iPhone',
    missing:
        'Used only on iPhone, and only if you turn it on. Android phones use '
        'their light sensor instead.',
  ),
  SensorSource.steps => (
    name: 'Step counter',
    icon: Icons.directions_walk,
    powers: 'Step cadence',
    missing:
        'Needs a motion chip, which tablets often lack, and your permission.',
  ),
  SensorSource.thermal => (
    name: 'Heat state',
    icon: Icons.device_thermostat,
    powers: 'Phone heat state',
    missing: 'Older Android versions do not report it.',
  ),
  SensorSource.battery => (
    name: 'Battery sensor',
    icon: Icons.battery_std,
    powers: 'Battery temperature',
    missing: 'iOS does not share battery temperature with apps.',
  ),
  SensorSource.wifi => (
    name: 'Wi-Fi radio',
    icon: Icons.wifi,
    powers: 'Wi-Fi signal',
    missing:
        'iOS does not share signal strength. On Android it needs a Wi-Fi '
        'connection.',
  ),
  SensorSource.cellular => (
    name: 'Mobile radio',
    icon: Icons.signal_cellular_alt,
    powers: 'Mobile signal',
    missing:
        'iOS does not share signal strength. On Android it needs a SIM and '
        'coverage.',
  ),
  SensorSource.microphone => (
    name: 'Microphone',
    icon: Icons.mic_none,
    powers: 'Sound level, dominant frequency and spectrum',
    missing: 'Needs your permission, and may be busy during a call.',
  ),
  SensorSource.compass => (
    name: 'Compass',
    icon: Icons.explore_outlined,
    powers: 'Heading',
    missing: 'Computers and some tablets have none.',
  ),
};

String sensorName(SensorSource s) => _infoFor(s).name;

String _missingText(SensorSource source, CapabilityStatus? status) {
  if (!isWebApp || source == SensorSource.microphone) {
    return _infoFor(source).missing;
  }
  return switch (status) {
    CapabilityStatus.restrictedByOs => 'Browsers do not let web pages read it.',
    CapabilityStatus.permissionRequired =>
      'Your browser asks before it shares motion.',
    _ => 'This device or browser does not share it. Most computers have none.',
  };
}

AppPermission? _permissionFor(SensorSource s) => switch (s) {
  SensorSource.microphone => AppPermission.microphone,
  // On iOS the barometer sits behind the same motion permission as steps.
  SensorSource.steps ||
  SensorSource.pressure => AppPermission.activityRecognition,
  // Safari asks before it shares any motion.
  SensorSource.accelerometer ||
  SensorSource.gyroscope ||
  SensorSource.compass when isWebApp => AppPermission.activityRecognition,
  SensorSource.cameraExposure => AppPermission.camera,
  SensorSource.wifi || SensorSource.cellular => AppPermission.location,
  _ => null,
};

IconData _statusIcon(CapabilityStatus? s) => switch (s) {
  CapabilityStatus.available => Icons.check_circle_outline,
  CapabilityStatus.unavailableHardware => Icons.remove_circle_outline,
  CapabilityStatus.permissionRequired => Icons.lock_outline,
  CapabilityStatus.restrictedByOs => Icons.block,
  CapabilityStatus.offlineOrUnavailable => Icons.cloud_off_outlined,
  null => Icons.help_outline,
};

/// Every sensor the app knows, whether this phone offers it, and why not.
class HardwareMatrixScreen extends StatelessWidget {
  const HardwareMatrixScreen({super.key, required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) {
    final heading = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: const Text('Sensors')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(header: true, child: Text('In this phone', style: heading)),
          const SizedBox(height: 8),
          for (final source in SensorSource.values)
            if (source != SensorSource.compass || isWebApp)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: ControllerSelector(
                  listenable: controller,
                  select: () => (
                    ready: controller.isReady,
                    status: controller.capabilities[source],
                  ),
                  builder: (context, s) => _SourceCard(
                    controller: controller,
                    source: source,
                    ready: s.ready,
                    status: s.status,
                  ),
                ),
              ),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text('From online services', style: heading),
          ),
          const SizedBox(height: 8),
          _OnlineCard(controller: controller),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.controller,
    required this.source,
    required this.ready,
    required this.status,
  });
  final TelemetryController controller;
  final SensorSource source;
  final bool ready;
  final CapabilityStatus? status;

  Future<void> _grant(BuildContext context, AppPermission permission) async {
    final granted = await ensurePermission(context, controller, permission);
    if (granted && source == SensorSource.cameraExposure) {
      await controller.updateCalibration(
        controller.calibration.copyWith(enableCameraLuxProxy: true),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = _infoFor(source);
    final status = this.status;
    final permission = status == CapabilityStatus.permissionRequired
        ? _permissionFor(source)
        : null;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(info.icon, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(info.name, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 2),
                        _Status(
                          icon: ready
                              ? _statusIcon(status)
                              : Icons.hourglass_empty,
                          text: !ready
                              ? 'Checking'
                              : status == null
                              ? 'Not reported by this phone'
                              : statusLabel(status),
                        ),
                        const SizedBox(height: 4),
                        Text(info.powers, style: muted),
                        if (ready && status != CapabilityStatus.available)
                          Text(_missingText(source, status), style: muted),
                      ],
                    ),
                  ),
                  if (permission != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => unawaited(_grant(context, permission)),
                      child: Text(
                        'Allow',
                        semanticsLabel: 'Allow ${info.name}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text, style: Theme.of(context).textTheme.labelLarge),
      ),
    ],
  );
}

class _OnlineCard extends StatelessWidget {
  const _OnlineCard({required this.controller});
  final TelemetryController controller;

  static const _kinds = [
    QuantityKind.airQuality,
    QuantityKind.localAirQuality,
    QuantityKind.pm25,
    QuantityKind.pm10,
    QuantityKind.uvIndex,
    QuantityKind.ambientTemp,
    QuantityKind.relativeHumidity,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ProvenanceBadge(tier: ProvenanceTier.externalApi),
            const SizedBox(height: 8),
            const Text(
              'Phones have no sensor for these. The values are outdoor data '
              'for your current location from online services, not '
              'measurements by this phone.',
            ),
            const SizedBox(height: 8),
            for (final kind in _kinds)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      QuantityPresentation.of(kind).icon,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(QuantityPresentation.of(kind).title)),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            ControllerSelector<bool>(
              listenable: controller,
              select: () =>
                  controller.permissionState(AppPermission.location) ==
                  PermissionOutcome.granted,
              builder: (context, granted) => granted
                  ? const _Status(
                      icon: Icons.check_circle_outline,
                      text: 'Location allowed',
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _Status(
                          icon: Icons.lock_outline,
                          text: 'Needs your approximate location',
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () => unawaited(
                            ensurePermission(
                              context,
                              controller,
                              AppPermission.location,
                            ),
                          ),
                          child: const Text('Allow location'),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
