import '../physics/accelerometer_calibration.dart';
import 'quantity.dart';

/// User-adjustable settings, persisted by CalibrationStore.
class CalibrationProfile {
  const CalibrationProfile({
    this.micTrimDb = 0,
    this.qnhPressureHpa = 1013.25,
    this.useAutoQnh = true,
    this.unitSystem = UnitSystem.metric,
    this.enableCameraLuxProxy = false,
    this.acknowledgedDisclaimer = false,
    this.accelerometer,
  });

  /// Tolerant of missing, mistyped or out-of-range values: each bad field
  /// falls back to its default.
  factory CalibrationProfile.fromJson(Map<String, Object?> json) {
    const d = CalibrationProfile();
    double number(String key, double fallback, double min, double max) {
      final v = json[key];
      if (v is! num || !v.isFinite || v < min || v > max) return fallback;
      return v.toDouble();
    }

    bool flag(String key, bool fallback) {
      final v = json[key];
      return v is bool ? v : fallback;
    }

    return CalibrationProfile(
      micTrimDb: number('micTrimDb', d.micTrimDb, minMicTrimDb, maxMicTrimDb),
      qnhPressureHpa: number(
        'qnhPressureHpa',
        d.qnhPressureHpa,
        minQnhHpa,
        maxQnhHpa,
      ),
      useAutoQnh: flag('useAutoQnh', d.useAutoQnh),
      unitSystem: UnitSystem.values.firstWhere(
        (u) => u.name == json['unitSystem'],
        orElse: () => d.unitSystem,
      ),
      enableCameraLuxProxy: flag(
        'enableCameraLuxProxy',
        d.enableCameraLuxProxy,
      ),
      acknowledgedDisclaimer: flag(
        'acknowledgedDisclaimer',
        d.acknowledgedDisclaimer,
      ),
      accelerometer: AccelerometerCorrection.fromJson(json['accelerometer']),
    );
  }

  static const double minMicTrimDb = -40;
  static const double maxMicTrimDb = 40;
  static const double minQnhHpa = 870;
  static const double maxQnhHpa = 1085;

  /// Added to the audio source's nominal sensitivity
  /// (AudioFrame.nominalSplAtFullScale). Zero means uncalibrated.
  final double micTrimDb;

  /// Manual sea-level pressure, used when [useAutoQnh] is false or no online
  /// value is known.
  final double qnhPressureHpa;
  final bool useAutoQnh;
  final UnitSystem unitSystem;

  /// iOS only: opt in to estimating light from camera exposure.
  final bool enableCameraLuxProxy;
  final bool acknowledgedDisclaimer;

  /// Null until the user has done the six-position calibration.
  final AccelerometerCorrection? accelerometer;

  CalibrationProfile copyWith({
    double? micTrimDb,
    double? qnhPressureHpa,
    bool? useAutoQnh,
    UnitSystem? unitSystem,
    bool? enableCameraLuxProxy,
    bool? acknowledgedDisclaimer,
    AccelerometerCorrection? accelerometer,
  }) => CalibrationProfile(
    micTrimDb: micTrimDb ?? this.micTrimDb,
    qnhPressureHpa: qnhPressureHpa ?? this.qnhPressureHpa,
    useAutoQnh: useAutoQnh ?? this.useAutoQnh,
    unitSystem: unitSystem ?? this.unitSystem,
    enableCameraLuxProxy: enableCameraLuxProxy ?? this.enableCameraLuxProxy,
    acknowledgedDisclaimer:
        acknowledgedDisclaimer ?? this.acknowledgedDisclaimer,
    accelerometer: accelerometer ?? this.accelerometer,
  );

  Map<String, Object?> toJson() => {
    'micTrimDb': micTrimDb,
    'qnhPressureHpa': qnhPressureHpa,
    'useAutoQnh': useAutoQnh,
    'unitSystem': unitSystem.name,
    'enableCameraLuxProxy': enableCameraLuxProxy,
    'acknowledgedDisclaimer': acknowledgedDisclaimer,
    'accelerometer': ?accelerometer?.toJson(),
  };
}
