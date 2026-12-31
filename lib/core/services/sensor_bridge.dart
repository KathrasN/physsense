import '../models/models.dart';

/// Physical sources a device may offer. Names are channel wire values.
enum SensorSource {
  pressure,
  accelerometer,
  gyroscope,
  magnetometer,
  light,
  cameraExposure,
  steps,
  thermal,
  battery,
  wifi,
  cellular,
  microphone,

  /// Browsers only: a heading in place of the magnetic field.
  compass,
}

/// Emitted as a stream error when a source cannot deliver.
class SensorUnavailableException implements Exception {
  const SensorUnavailableException(this.source, this.status, [this.message]);
  final SensorSource source;
  final CapabilityStatus status;
  final String? message;

  @override
  String toString() =>
      'SensorUnavailableException(${source.name}, ${status.name}, $message)';
}

/// Access to on-device sensors. Streams are cold: hardware runs only while a
/// stream has a listener, and is released on cancel. Failures arrive as
/// [SensorUnavailableException] stream errors.
abstract interface class SensorBridge {
  /// Never throws. Sources the platform does not report are omitted.
  Future<Map<SensorSource, CapabilityStatus>> capabilities();

  /// Sources that the phone calculates from other sensors although it lists
  /// them as hardware, such as the gyroscope of many budget phones. Never
  /// throws.
  Future<Set<SensorSource>> simulatedSources();

  Stream<PressureSample> get pressure;
  Stream<VectorSample> get accelerometer;
  Stream<VectorSample> get gyroscope;
  Stream<VectorSample> get magnetometer;
  Stream<CompassSample> get compass;
  Stream<LightSample> get light;
  Stream<ExposureSample> get cameraExposure;
  Stream<StepSample> get steps;
  Stream<ThermalSample> get thermal;
  Stream<RadioSample> get radio;
  Stream<AudioFrame> get audio;
}
