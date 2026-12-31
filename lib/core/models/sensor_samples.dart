import 'dart:typed_data';

import 'quantity.dart';

/// Raw samples produced by a SensorBridge. All use SI-style units and Android
/// device axes (x right, y up, z out of the screen); a phone at rest, face up,
/// has acceleration z = +9.81. The native iOS side converts to this.

class PressureSample {
  const PressureSample(this.hPa, this.timestamp);
  final double hPa;
  final DateTime timestamp;
}

/// Acceleration (m/s²), angular rate (rad/s) or magnetic field (µT).
class VectorSample {
  const VectorSample(this.x, this.y, this.z, this.timestamp, {this.accuracy});
  final double x;
  final double y;
  final double z;
  final DateTime timestamp;

  /// Android's own rating of the sensor's calibration: 0 unreliable, 1 low,
  /// 2 medium, 3 high. Null when the platform gives none.
  final int? accuracy;
}

/// A ready-made magnetic heading, from platforms that share the compass but
/// not the magnetic field.
class CompassSample {
  const CompassSample(this.headingDeg, this.timestamp, {this.accuracyDeg});

  /// Of the top of the phone, clockwise from magnetic north.
  final double headingDeg;
  final double? accuracyDeg;
  final DateTime timestamp;
}

class LightSample {
  const LightSample(this.lux, this.timestamp);
  final double lux;
  final DateTime timestamp;
}

/// iOS camera exposure metadata, for the opt-in light estimate.
class ExposureSample {
  const ExposureSample({
    required this.iso,
    required this.exposureSeconds,
    required this.aperture,
    required this.timestamp,
  });
  final double iso;
  final double exposureSeconds;
  final double aperture;
  final DateTime timestamp;
}

class StepSample {
  const StepSample({
    required this.totalSteps,
    required this.timestamp,
    this.cadenceStepsPerMinute,
  });

  /// Monotonic within a subscription; origin is arbitrary.
  final int totalSteps;

  /// Given by iOS. Null on Android, where Dart derives it from [totalSteps].
  final double? cadenceStepsPerMinute;
  final DateTime timestamp;
}

class ThermalSample {
  const ThermalSample({
    required this.severity,
    required this.timestamp,
    this.batteryCelsius,
  });
  final ThermalSeverity severity;

  /// Android only.
  final double? batteryCelsius;
  final DateTime timestamp;
}

class RadioSample {
  const RadioSample({
    required this.wifiStatus,
    required this.cellularStatus,
    required this.timestamp,
    this.wifiRssiDbm,
    this.cellularDbm,
  });
  final double? wifiRssiDbm;
  final double? cellularDbm;
  final CapabilityStatus wifiStatus;
  final CapabilityStatus cellularStatus;
  final DateTime timestamp;
}

/// A block of mono PCM normalised to [-1, 1]. Never stored or exported.
class AudioFrame {
  const AudioFrame({
    required this.samples,
    required this.sampleRateHz,
    required this.source,
    required this.nominalSplAtFullScale,
    required this.timestamp,
  });
  final Float32List samples;
  final int sampleRateHz;

  /// Native capture path, such as UNPROCESSED, VOICE_RECOGNITION, MIC or
  /// iOS_MEASUREMENT.
  final String source;

  /// dB SPL that corresponds to 0 dBFS (RMS relative to 1.0) for a nominal
  /// device using this [source]. Before any user trim.
  final double nominalSplAtFullScale;
  final DateTime timestamp;
}

/// A position fix. Coordinates only ever leave the phone rounded, for the
/// outdoor data services.
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    this.accuracyM,
    this.altitudeM,
    this.verticalAccuracyM,
    this.altitudeIsMsl = false,
    this.declinationDeg,
  });
  final double latitude;
  final double longitude;

  /// Horizontal, about 68% confidence. Null when unknown.
  final double? accuracyM;
  final double? altitudeM;
  final double? verticalAccuracyM;

  /// False when [altitudeM] is height above the WGS84 ellipsoid.
  final bool altitudeIsMsl;

  /// Angle from true north to magnetic north here, east positive. Android only.
  final double? declinationDeg;
  final DateTime timestamp;
}
