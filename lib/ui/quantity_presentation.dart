import 'package:material_ui/material_ui.dart';

import '../core/app_platform.dart';
import '../core/models/quantity.dart';
import '../core/physics/physics.dart';

/// Names, icons and plain-language notes for each quantity.
class QuantityPresentation {
  const QuantityPresentation({
    required this.title,
    required this.icon,
    required this.explanation,
    required this.limits,
    required this.decimals,
  });

  final String title;
  final IconData icon;

  /// What is measured and how.
  final String explanation;

  /// What the number cannot be trusted for.
  final String limits;

  /// Decimal places in the canonical metric unit.
  final int decimals;

  static QuantityPresentation of(QuantityKind k) => switch (k) {
    QuantityKind.barometricPressure => const QuantityPresentation(
      title: 'Air pressure',
      icon: Icons.speed_outlined,
      explanation:
          'Station pressure at the phone, from its barometer. It falls by '
          'about 1 hPa for every 8.3 m you climb near sea level.',
      limits:
          'Small changes are tracked well, but the absolute value is often '
          'about 1 hPa off. Wind, doors and air conditioning cause short '
          'spikes.',
      decimals: 1,
    ),
    QuantityKind.altitude => const QuantityPresentation(
      title: 'Altitude',
      icon: Icons.terrain_outlined,
      explanation:
          'Estimated from air pressure and a sea-level reference pressure, '
          'combined with satellite altitude when it is available.',
      limits:
          'Weather moves the barometric value by about 8.3 m per hPa unless '
          'the reference is current. Satellite altitude is often 10 to 30 m '
          'off, more indoors. Before Android 14 it may be height above an '
          'ellipsoid, not sea level. Not for navigation.',
      decimals: 0,
    ),
    QuantityKind.acousticSpl => const QuantityPresentation(
      title: 'Sound level',
      icon: Icons.graphic_eq,
      explanation:
          'Microphone level converted to an estimate of sound pressure level. '
          'Audio is analysed in memory and never stored.',
      limits:
          'Typically 3 to 10 dB off until calibrated against a real meter. '
          'Loud sound overloads phone microphones, at a level that differs '
          'by phone, and then reads too low. Not for hearing-safety decisions.',
      decimals: 1,
    ),
    QuantityKind.dominantFrequency => const QuantityPresentation(
      title: 'Dominant frequency',
      icon: Icons.music_note_outlined,
      explanation:
          'The strongest frequency in the current sound, found with a Fourier '
          'transform of the microphone signal.',
      limits:
          'For musical notes the strongest frequency may be an overtone, not '
          'the pitch you hear. Phone microphones are weak below about 100 Hz.',
      decimals: 0,
    ),
    QuantityKind.ambientLight => const QuantityPresentation(
      title: 'Light',
      icon: Icons.light_mode_outlined,
      explanation:
          'Illuminance at the phone. Android reads the light sensor. iOS does '
          'not allow that, so an optional estimate uses camera exposure.',
      limits:
          'The sensor sits behind the screen glass and depends on angle. The '
          'camera estimate measures light reflected by the scene, so a white '
          'wall and a dark carpet give different results.',
      decimals: 0,
    ),
    QuantityKind.thermalState => const QuantityPresentation(
      title: 'Phone heat state',
      icon: Icons.device_thermostat,
      explanation:
          'How hard the operating system says it is working to keep the phone '
          'cool.',
      limits:
          'This is a category, not a temperature, and says nothing about the '
          'air around you.',
      decimals: 0,
    ),
    QuantityKind.batteryTemp => const QuantityPresentation(
      title: 'Battery temperature',
      icon: Icons.battery_std,
      explanation:
          'Temperature of the battery, from the sensor that protects it.',
      limits:
          'Usually 3 to 15 °C warmer than the room, and slow to change. It is '
          'not air temperature.',
      decimals: 1,
    ),
    QuantityKind.acceleration => const QuantityPresentation(
      title: 'Acceleration',
      icon: Icons.open_with,
      explanation:
          'Total acceleration on the phone, including gravity. At rest it '
          'reads about 9.81 m/s².',
      limits:
          'Each axis can carry a constant error of up to about 1 m/s². The '
          'accelerometer calibration in Settings removes most of it. Hard '
          'impacts exceed the range of the sensor.',
      decimals: 2,
    ),
    QuantityKind.vibration => const QuantityPresentation(
      title: 'Vibration',
      icon: Icons.vibration,
      explanation:
          'How much the acceleration varies about its average over a short '
          'window (RMS).',
      limits:
          'Sampled about 50 times a second, so vibration above roughly 25 Hz '
          'is missed or misread. Cases and soft surfaces absorb it.',
      decimals: 3,
    ),
    QuantityKind.gyroscope => const QuantityPresentation(
      title: 'Rotation rate',
      icon: Icons.threesixty,
      explanation: 'How fast the phone is turning, about all three axes.',
      limits: 'A phone at rest may still show a very small rotation.',
      decimals: 2,
    ),
    QuantityKind.tilt => const QuantityPresentation(
      title: 'Tilt',
      icon: Icons.architecture,
      explanation:
          'Angle from lying flat, worked out from the direction of gravity.',
      limits:
          'Only correct while the phone is still or moving steadily. A camera '
          'bump tilts the phone on a table.',
      decimals: 1,
    ),
    QuantityKind.magnetometer => const QuantityPresentation(
      title: 'Magnetic field',
      icon: Icons.sensors,
      explanation:
          "Strength of the magnetic field at the phone. The Earth's field is "
          'about 25 to 65 µT.',
      limits:
          'Magnetic cases, speakers, steel furniture and cars all disturb it.',
      decimals: 1,
    ),
    QuantityKind.heading => const QuantityPresentation(
      title: 'Heading',
      icon: Icons.explore_outlined,
      explanation:
          'Compass direction of the top of the phone, corrected for tilt. It '
          'is relative to true north when the location is known on Android, '
          'and to magnetic north otherwise.',
      limits: 'Indoors, errors of 10 to 45° are common. Not for navigation.',
      decimals: 0,
    ),
    QuantityKind.stepCadence => const QuantityPresentation(
      title: 'Step cadence',
      icon: Icons.directions_walk,
      explanation: "Steps per minute, from the phone's step counter.",
      limits:
          'Lags by several seconds, and can miss slow steps or count other '
          'movements.',
      decimals: 0,
    ),
    QuantityKind.wifiRssi => const QuantityPresentation(
      title: 'Wi-Fi signal',
      icon: Icons.wifi,
      explanation:
          'Received strength of the connected Wi-Fi network. Closer to zero '
          'is stronger.',
      limits:
          'Rounded and smoothed by the phone. iOS does not offer it to apps.',
      decimals: 0,
    ),
    QuantityKind.cellularDbm => const QuantityPresentation(
      title: 'Mobile signal',
      icon: Icons.signal_cellular_alt,
      explanation:
          'Received strength of the mobile network. Closer to zero is '
          'stronger.',
      limits:
          'Values for 4G, 5G and older networks are not directly comparable. '
          'iOS does not offer it to apps.',
      decimals: 0,
    ),
    QuantityKind.airQuality => const QuantityPresentation(
      title: 'Air quality (international)',
      icon: Icons.public,
      explanation:
          'Air quality at your current location on the US AQI scale, 0 to '
          '500, lower is better. No index is official for the whole world. '
          'This is the one most used to compare countries.',
      limits:
          'Without a monitoring station nearby, it comes from a model with '
          'cells of roughly 10 to 45 km, which can be far too low or too high '
          'for one city. Phones cannot sense air quality.',
      decimals: 0,
    ),
    QuantityKind.localAirQuality => const QuantityPresentation(
      title: 'Air quality (local)',
      icon: Icons.air,
      explanation:
          'Air quality at your current location on the official scale of the '
          'country you are in: India, China, South Korea, Canada, the UK or '
          'Europe. Lower is better on all of them. Most follow averages of '
          'several hours, so they change slowly.',
      limits:
          'Without a monitoring station nearby, it comes from a model with '
          'cells of roughly 10 to 45 km, which can be far too low or too high '
          'for one city. Phones cannot sense air quality.',
      decimals: 0,
    ),
    QuantityKind.pm25 => const QuantityPresentation(
      title: 'Fine particles (PM2.5)',
      icon: Icons.grain,
      explanation:
          'Outdoor concentration of particles smaller than 2.5 µm at your '
          'location, from the nearest station if there is one, or a model.',
      limits:
          'The model covers a wide region. Neither source sees indoor air, smoke or '
          'traffic on your street.',
      decimals: 1,
    ),
    QuantityKind.pm10 => const QuantityPresentation(
      title: 'Coarse particles (PM10)',
      icon: Icons.blur_on,
      explanation:
          'Outdoor concentration of particles smaller than 10 µm at your '
          'location, from the nearest station if there is one, or a model.',
      limits:
          'The model covers a wide region. Neither source sees indoor air, dust or '
          'traffic on your street.',
      decimals: 1,
    ),
    QuantityKind.ambientTemp => const QuantityPresentation(
      title: 'Outdoor temperature',
      icon: Icons.thermostat,
      explanation: 'Outdoor air temperature for your area, from Open-Meteo.',
      limits:
          'A weather model for cells of roughly 1 to 11 km, not the '
          'temperature of the room you are in.',
      decimals: 1,
    ),
    QuantityKind.relativeHumidity => const QuantityPresentation(
      title: 'Outdoor humidity',
      icon: Icons.water_drop_outlined,
      explanation: 'Outdoor relative humidity for your area, from Open-Meteo.',
      limits:
          'A weather model, not a measurement. Indoor humidity is usually '
          'different.',
      decimals: 0,
    ),
    QuantityKind.uvIndex => const QuantityPresentation(
      title: 'UV index',
      icon: Icons.wb_sunny_outlined,
      explanation: 'Modelled ultraviolet index for your area, from Open-Meteo.',
      limits:
          'A regional model. Shade, altitude, snow and water change your '
          'actual exposure. Not for medical decisions.',
      decimals: 1,
    ),
  };
}

const String _placeholder = '—';

/// Shows an em dash when there is nothing valid to show.
({String value, String unit}) formatReading(QuantityReading r, UnitSystem u) {
  final value = r.value;
  if (value != null) return formatValue(r.kind, value, r.unit, u);
  final severity = r.thermalSeverity;
  if (severity != null) return (value: _severityWord(severity), unit: '');
  return (value: _placeholder, unit: '');
}

({String value, String unit}) formatValue(
  QuantityKind k,
  double value,
  String canonicalUnit,
  UnitSystem u,
) {
  if (!value.isFinite) return (value: _placeholder, unit: '');
  final shown = convertForDisplay(value, canonicalUnit, u);
  final decimals = switch (shown.unit) {
    'inHg' => 2,
    _ => QuantityPresentation.of(k).decimals,
  };
  var text = shown.value.toStringAsFixed(decimals);
  if (double.parse(text) == 0 && text.startsWith('-')) text = text.substring(1);
  if (k == QuantityKind.heading && text == '360') text = '0';
  return (value: text, unit: shown.unit);
}

String _severityWord(ThermalSeverity s) => switch (s) {
  ThermalSeverity.nominal => 'Normal',
  ThermalSeverity.light => 'Warm',
  ThermalSeverity.moderate => 'Hot',
  ThermalSeverity.severe => 'Very hot',
  ThermalSeverity.critical => 'Critical',
  ThermalSeverity.emergency => 'Emergency',
  ThermalSeverity.unknown => 'Unknown',
};

String statusLabel(CapabilityStatus s) => switch (s) {
  CapabilityStatus.available => 'Available',
  CapabilityStatus.unavailableHardware => 'Not on this device',
  CapabilityStatus.permissionRequired => 'Permission needed',
  CapabilityStatus.restrictedByOs =>
    isWebApp ? 'Not available in a browser' : 'Not allowed by the system',
  CapabilityStatus.offlineOrUnavailable => 'No data right now',
};
