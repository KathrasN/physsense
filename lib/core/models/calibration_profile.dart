import '../physics/accelerometer_calibration.dart';
import 'quantity.dart';

/// What the microphone trim was matched to, with how far off a matched level
/// can still be.
enum MicReference {
  meter(3),

  /// The NIOSH app on an iPhone, an Apple Watch, or a phone matched to a meter.
  /// Their own few decibels of error add to those of this phone.
  phoneOrWatch(5);

  const MicReference(this.errorDb);
  final double errorDb;
}

/// User-adjustable settings, persisted by CalibrationStore.
class CalibrationProfile {
  const CalibrationProfile({
    this.micTrimDb = 0,
    this.micReference = MicReference.meter,
    this.qnhPressureHpa = 1013.25,
    this.useAutoQnh = true,
    this.unitSystem = UnitSystem.metric,
    this.enableCameraLuxProxy = false,
    this.acknowledgedDisclaimer = false,
    this.setupDone = false,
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
      micReference: MicReference.values.firstWhere(
        (r) => r.name == json['micReference'],
        orElse: () => d.micReference,
      ),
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
      setupDone: flag('setupDone', d.setupDone),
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

  /// Means nothing while [micTrimDb] is zero.
  final MicReference micReference;

  /// Manual sea-level pressure, used when [useAutoQnh] is false or no online
  /// value is known.
  final double qnhPressureHpa;
  final bool useAutoQnh;
  final UnitSystem unitSystem;

  /// iOS only: opt in to estimating light from camera exposure.
  final bool enableCameraLuxProxy;
  final bool acknowledgedDisclaimer;

  /// Whether the first-time setup was finished or skipped. A reset clears it.
  final bool setupDone;

  /// Null until the user has done the six-position calibration.
  final AccelerometerCorrection? accelerometer;

  CalibrationProfile copyWith({
    double? micTrimDb,
    MicReference? micReference,
    double? qnhPressureHpa,
    bool? useAutoQnh,
    UnitSystem? unitSystem,
    bool? enableCameraLuxProxy,
    bool? acknowledgedDisclaimer,
    bool? setupDone,
    AccelerometerCorrection? accelerometer,
  }) => CalibrationProfile(
    micTrimDb: micTrimDb ?? this.micTrimDb,
    micReference: micReference ?? this.micReference,
    qnhPressureHpa: qnhPressureHpa ?? this.qnhPressureHpa,
    useAutoQnh: useAutoQnh ?? this.useAutoQnh,
    unitSystem: unitSystem ?? this.unitSystem,
    enableCameraLuxProxy: enableCameraLuxProxy ?? this.enableCameraLuxProxy,
    acknowledgedDisclaimer:
        acknowledgedDisclaimer ?? this.acknowledgedDisclaimer,
    setupDone: setupDone ?? this.setupDone,
    accelerometer: accelerometer ?? this.accelerometer,
  );

  Map<String, Object?> toJson() => {
    'micTrimDb': micTrimDb,
    'micReference': micReference.name,
    'qnhPressureHpa': qnhPressureHpa,
    'useAutoQnh': useAutoQnh,
    'unitSystem': unitSystem.name,
    'enableCameraLuxProxy': enableCameraLuxProxy,
    'acknowledgedDisclaimer': acknowledgedDisclaimer,
    'setupDone': setupDone,
    'accelerometer': ?accelerometer?.toJson(),
  };
}
