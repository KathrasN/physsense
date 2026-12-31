import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;

import '../models/models.dart';
import '../physics/physics.dart';
import '../services/sensor_bridge.dart';
import '../services/service_interfaces.dart';
import 'telemetry_controller.dart';

const Duration _notifyInterval = Duration(milliseconds: 50);
const Duration _historyInterval = Duration(milliseconds: 100);
const Duration _recordInterval = Duration(milliseconds: 200);
const int _maxHistory = 600;

/// Motion vectors older than this say nothing about the phone's pose now.
const Duration _vectorMaxAge = Duration(seconds: 1);
const Duration _vectorSmoothing = Duration(milliseconds: 100);
const Duration _headingSmoothing = Duration(milliseconds: 150);
const Duration _vibrationWindow = Duration(seconds: 1);
const Duration _vibrationMinSpan = Duration(milliseconds: 500);

const Duration _fixMaxAge = Duration(minutes: 2);
const double _unknownGnssSigmaM = 30;
const double _minGnssSigmaM = 3;

/// The geoid is up to about 106 m from the WGS84 ellipsoid.
const double _geoidOffsetM = 106;

/// Weather moves sea-level pressure by 20 to 35 hPa (170 to 300 m) at the
/// extremes, so an assumed standard value is only good to about 100 m.
const double _defaultQnhSigmaM = 100;
const double _manualQnhSigmaM = 10;
const double _autoQnhSigmaM = 8;
const double _staleQnhSigmaM = 25;
const Duration _qnhFreshFor = Duration(hours: 1);

/// Uncorrected offsets of 0.7 m/s² are common: one tested phone read 10.5 at
/// rest. The same offset turns the measured direction of gravity by about 4°.
const double _accelerationSigma = 0.8;
const double _tiltSigma = 4;

/// After the six-position calibration. What is left is noise, drift with
/// temperature, and the sensor not being exactly square to the case.
const double _calibratedAccelerationSigma = 0.1;
const double _calibratedTiltSigma = 1;

/// Several times what a good calibration leaves, plus the 0.3 % by which
/// gravity varies over the Earth.
const double _driftLimit = 0.3;

/// Longer than a lift or a car keeps a phone both steady and off 1 g.
const Duration _driftTime = Duration(seconds: 5);

/// RMS in m/s²; a phone lying on a table stays below it.
const double _restVibration = 0.08;
const String _driftNote =
    'The sensor has drifted since you calibrated it. Calibrate it again in '
    'Settings.';
const String _biasNote =
    'Not calibrated. At rest the true value is about 9.8 m/s², so any '
    'difference is the offset of this sensor. Settings can remove it.';

/// Satellite height wanders by metres from one fix to the next.
const Duration _altitudeAveraging = Duration(seconds: 15);

/// Sound level meters call this time weighting "fast".
const Duration _soundSmoothing = Duration(milliseconds: 125);

/// Longer than one audio frame, for finer frequency steps.
const int _spectrumSamples = 4096;
const double _noSignalLimitSeconds = 1;

/// Outdoor data follows the phone once it has moved this far.
const double _refreshDistanceKm = 1;
const Duration _refreshInterval = Duration(minutes: 10);
const Duration _refreshRetry = Duration(minutes: 1);
const String _simulatedNote =
    'This phone has no such sensor. It calculates the value from others.';

const int _minSampleRateHz = 8000;
const double _filterSettleSeconds = 0.15;

const Map<QuantityKind, String> _units = {
  QuantityKind.barometricPressure: 'hPa',
  QuantityKind.altitude: 'm',
  QuantityKind.acousticSpl: 'dB',
  QuantityKind.dominantFrequency: 'Hz',
  QuantityKind.ambientLight: 'lx',
  QuantityKind.thermalState: '',
  QuantityKind.batteryTemp: '°C',
  QuantityKind.acceleration: 'm/s²',
  QuantityKind.vibration: 'm/s²',
  QuantityKind.gyroscope: 'rad/s',
  QuantityKind.tilt: '°',
  QuantityKind.magnetometer: 'µT',
  QuantityKind.heading: '°',
  QuantityKind.stepCadence: 'steps/min',
  QuantityKind.wifiRssi: 'dBm',
  QuantityKind.cellularDbm: 'dBm',
  QuantityKind.airQuality: 'US AQI',
  QuantityKind.localAirQuality: '',
  QuantityKind.pm25: 'µg/m³',
  QuantityKind.pm10: 'µg/m³',
  QuantityKind.ambientTemp: '°C',
  QuantityKind.relativeHumidity: '%',
  QuantityKind.uvIndex: '',
};

const List<QuantityKind> _environmentKinds = [
  QuantityKind.airQuality,
  QuantityKind.localAirQuality,
  QuantityKind.pm25,
  QuantityKind.pm10,
  QuantityKind.ambientTemp,
  QuantityKind.relativeHumidity,
  QuantityKind.uvIndex,
];

/// [TelemetryController] over real (or replayed) sensors and services.
class LiveTelemetryController extends TelemetryController {
  LiveTelemetryController({
    required this._bridge,
    required this._permissionService,
    required this._locationService,
    required this._environmentClient,
    required this._calibrationStore,
    required this._exportService,
    this._clock = DateTime.now,
  });

  final SensorBridge _bridge;
  final PermissionService _permissionService;
  final LocationService _locationService;
  final EnvironmentClient _environmentClient;
  final CalibrationStore _calibrationStore;
  final ExportService _exportService;
  final DateTime Function() _clock;

  bool _ready = false;
  bool _foreground = true;
  bool _disposed = false;
  Future<void>? _initialization;

  /// Changes on every background or dispose. Async work compares it to know
  /// whether its result is still wanted.
  int _epoch = 0;

  CalibrationProfile _calibration = const CalibrationProfile();
  bool _calibrationChanged = false;
  Future<void> _pendingSave = Future.value();

  final Map<AppPermission, PermissionOutcome> _outcomes = {};
  final Map<AppPermission, int> _permissionRequests = {};

  Map<SensorSource, CapabilityStatus> _reported = {};
  final Map<SensorSource, CapabilityStatus> _errors = {};

  /// Running streams. Radio is keyed by wifi and thermal also carries battery.
  final Map<SensorSource, StreamSubscription<Object>> _subscriptions = {};
  // Cancelled by _stopLocation, which every shutdown calls.
  // ignore: cancel_subscriptions
  StreamSubscription<LocationFix>? _locationSubscription;

  PressureSample? _pressure;
  VectorSample? _acceleration;
  Set<SensorSource> _simulated = const {};
  VectorSample? _gyro;
  DateTime? _gyroAt;
  VectorSample? _magnetic;
  CompassSample? _compass;
  LightSample? _light;
  ({double lux, DateTime timestamp})? _cameraLight;
  StepSample? _step;
  ThermalSample? _thermal;
  RadioSample? _radio;

  final _gravity = _VectorLowPass(_vectorSmoothing);
  final _field = _VectorLowPass(_vectorSmoothing);
  final _heading = _VectorLowPass(_headingSmoothing);
  final Queue<({DateTime at, double magnitude})> _vibration = Queue();
  final _cadence = StepCadenceEstimator();

  int _microphoneRequest = 0;
  _WeightingBank? _weightingBank;
  List<double> _recentSound = const [];

  /// How long the microphone has given nothing but exact zeros, in seconds.
  double _noSignalSeconds = 0;
  AcousticWeighting _weighting = AcousticWeighting.aWeighted;
  AcousticSnapshot? _acoustic;
  AccelerometerCalibrator? _calibrator;
  bool _calibratorFailed = false;

  /// The last fix that had an altitude, averaged with those just before it.
  LocationFix? _altitudeFix;
  final Queue<LocationFix> _altitudeFixes = Queue();
  LocationFix? _latestFix;
  DateTime? _refreshStartedAt;
  EnvironmentalSnapshot? _outdoor;
  LocationFix? _environmentPlace;
  ({double hPa, DateTime fetchedAt, LocationFix place})? _onlineQnh;
  bool _refreshFailed = false;
  String? _environmentError;
  Future<void>? _refresh;

  final Map<QuantityKind, List<HistoryPoint>> _history = {};
  final Map<QuantityKind, DateTime> _historyAt = {};
  final Map<QuantityKind, DateTime> _recordedAt = {};
  TelemetrySession? _activeSession;
  TelemetrySession? _lastSession;

  Timer? _notifyTimer;
  bool _notifyPending = false;

  bool get _running => _ready && _foreground && !_disposed;

  // Lifecycle

  @override
  bool get isReady => _ready;

  @override
  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    await Future.wait([
      _loadCalibration(),
      _loadCapabilities(),
      ...AppPermission.values.map(_checkPermission),
    ]);
    if (_disposed) return;
    _ready = true;
    if (!_foreground) return;
    _startAll();
    _notify();
  }

  Future<void> _loadCalibration() async {
    try {
      final loaded = await _calibrationStore.load();
      if (!_calibrationChanged) _calibration = loaded;
    } on Object {
      // Unreadable settings must not stop the app; defaults stay in use.
    }
  }

  Future<void> _loadCapabilities() => Future.wait([
    _bridge.capabilities().then((r) => _reported = r),
    _bridge.simulatedSources().then((r) => _simulated = r),
  ]);

  @override
  Future<void> onForeground() async {
    if (_disposed || _foreground) return;
    _foreground = true;
    final epoch = _epoch;
    if (!_ready) {
      await _initialization;
      return;
    }
    await Future.wait([
      _loadCapabilities(),
      ...AppPermission.values.map(_checkPermission),
    ]);
    if (epoch != _epoch) return;
    _startAll();
    _notify();
  }

  @override
  Future<void> onBackground() async {
    if (_disposed || !_foreground) return;
    final stopped = _shutDown();
    _foreground = false;
    notifyListeners();
    await stopped;
  }

  @override
  void dispose() {
    if (_disposed) return;
    unawaited(_shutDown());
    _disposed = true;
    super.dispose();
  }

  Future<void> _shutDown() {
    _epoch++;
    _refresh = null;
    _calibrator = null;
    unawaited(_stopLocation());
    _notifyTimer?.cancel();
    _notifyTimer = null;
    _notifyPending = false;
    _finishRecording();
    return Future.wait(_subscriptions.keys.toList().map(_stop));
  }

  /// At most one call per [_notifyInterval], and always one after the last
  /// change.
  void _notify() {
    if (_disposed || !_foreground) return;
    if (_notifyTimer != null) {
      _notifyPending = true;
      return;
    }
    _notifyTimer = Timer(_notifyInterval, () {
      _notifyTimer = null;
      if (!_notifyPending) return;
      _notifyPending = false;
      _notify();
    });
    notifyListeners();
  }

  // Sources

  void _startAll() {
    _errors.clear();
    const [
      SensorSource.pressure,
      SensorSource.accelerometer,
      SensorSource.gyroscope,
      SensorSource.magnetometer,
      SensorSource.compass,
      SensorSource.light,
      SensorSource.thermal,
      SensorSource.wifi,
      SensorSource.steps,
    ].forEach(_start);
    _syncCamera();
    if (_isGranted(AppPermission.location)) {
      _startLocation();
      unawaited(refreshEnvironment());
    }
  }

  void _startLocation() {
    if (!_running || _locationSubscription != null) return;
    _locationSubscription = _locationService.watch().listen((fix) {
      _onFix(fix);
      final place = _environmentPlace;
      final last = _refreshStartedAt;
      if (last != null && _isWithin(last, _clock(), _refreshRetry)) return;
      final isDue =
          place == null ||
          _outdoor == null ||
          // The air quality service can fail while the weather answers.
          _outdoor!.airQuality == null && _outdoor!.pm25 == null ||
          !_isWithin(_outdoor!.fetchedAt, _clock(), _refreshInterval) ||
          _distanceKm(place, fix) > _refreshDistanceKm;
      if (isDue) unawaited(refreshEnvironment());
    });
  }

  Future<void> _stopLocation() async {
    final subscription = _locationSubscription;
    _locationSubscription = null;
    _altitudeFixes.clear();
    await subscription?.cancel();
  }

  void _onFix(LocationFix fix) {
    if (identical(fix, _latestFix)) return;
    _latestFix = fix;
    final altitude = fix.altitudeM;
    if (altitude == null || !altitude.isFinite) return;
    _altitudeFixes
      ..removeWhere(
        (f) =>
            f.altitudeIsMsl != fix.altitudeIsMsl ||
            fix.timestamp.difference(f.timestamp).abs() > _altitudeAveraging,
      )
      ..add(fix);
    var weights = 0.0;
    var sum = 0.0;
    for (final f in _altitudeFixes) {
      final sigma = _gnssSigma(f);
      weights += 1 / (sigma * sigma);
      sum += f.altitudeM! / (sigma * sigma);
    }
    _altitudeFix = LocationFix(
      latitude: fix.latitude,
      longitude: fix.longitude,
      timestamp: fix.timestamp,
      altitudeM: sum / weights,
      // Errors of nearby fixes are alike, so averaging does not shrink them.
      verticalAccuracyM: fix.verticalAccuracyM,
      altitudeIsMsl: fix.altitudeIsMsl,
    );
    _updated(const [QuantityKind.altitude]);
  }

  static double _gnssSigma(LocationFix fix) {
    final accuracy = fix.verticalAccuracyM ?? 0;
    return accuracy > 0 && accuracy.isFinite
        ? math.max(accuracy, _minGnssSigmaM)
        : _unknownGnssSigmaM;
  }

  static double _distanceKm(LocationFix a, LocationFix b) =>
      kilometresBetween(a.latitude, a.longitude, b.latitude, b.longitude);

  void _start(SensorSource source) {
    if (!_running || _subscriptions.containsKey(source)) return;
    final permission = _permissionFor(source);
    if (permission != null && !_isGranted(permission)) return;
    final blocked = switch (source) {
      SensorSource.wifi =>
        _isBlocked(SensorSource.wifi) && _isBlocked(SensorSource.cellular),
      SensorSource.thermal =>
        _isBlocked(SensorSource.thermal) && _isBlocked(SensorSource.battery),
      _ => _isBlocked(source),
    };
    if (blocked || source == SensorSource.compass && !_usesCompass) return;
    switch (source) {
      case SensorSource.pressure:
        _listen(source, () => _bridge.pressure, _onPressure);
      case SensorSource.accelerometer:
        _listen(source, () => _bridge.accelerometer, _onAccelerometer);
      case SensorSource.gyroscope:
        _listen(source, () => _bridge.gyroscope, (s) {
          if (!_isFinite(s)) return;
          _gyro = s;
          _gyroAt = _clock();
          _updated(const [QuantityKind.gyroscope]);
        });
      case SensorSource.magnetometer:
        _listen(source, () => _bridge.magnetometer, _onMagnetometer);
      case SensorSource.compass:
        _listen(source, () => _bridge.compass, _onCompass);
      case SensorSource.light:
        _listen(source, () => _bridge.light, (s) {
          if (!s.lux.isFinite) return;
          _light = s;
          _updated(const [QuantityKind.ambientLight]);
        });
      case SensorSource.cameraExposure:
        _listen(source, () => _bridge.cameraExposure, _onExposure);
      case SensorSource.steps:
        _listen(source, () => _bridge.steps, (s) {
          _step = s;
          _cadence.add(s.totalSteps, s.timestamp);
          _updated(const [QuantityKind.stepCadence]);
        });
      case SensorSource.thermal:
        _listen(source, () => _bridge.thermal, (s) {
          _thermal = s;
          _updated(const [QuantityKind.thermalState, QuantityKind.batteryTemp]);
        });
      case SensorSource.wifi:
        _listen(source, () => _bridge.radio, (s) {
          _radio = s;
          _updated(const [QuantityKind.wifiRssi, QuantityKind.cellularDbm]);
        });
      case SensorSource.microphone:
        _listen(source, () => _bridge.audio, _onAudio);
      case SensorSource.battery || SensorSource.cellular:
        break;
    }
  }

  void _listen<T extends Object>(
    SensorSource source,
    Stream<T> Function() open,
    void Function(T) onData,
  ) {
    _errors.remove(source);
    StreamSubscription<T>? subscription;
    bool isCurrent() =>
        subscription != null && identical(_subscriptions[source], subscription);
    try {
      subscription = open().listen(
        (event) {
          if (isCurrent()) onData(event);
        },
        onError: (Object error) {
          if (isCurrent()) _fail(source, _statusFromError(error));
        },
        onDone: () {
          if (isCurrent()) _fail(source, CapabilityStatus.offlineOrUnavailable);
        },
      );
      _subscriptions[source] = subscription;
    } on Object catch (error) {
      _fail(source, _statusFromError(error));
    }
  }

  static CapabilityStatus _statusFromError(Object error) =>
      error is SensorUnavailableException
      ? error.status
      : CapabilityStatus.offlineOrUnavailable;

  void _fail(SensorSource source, CapabilityStatus status) {
    _errors[source] = status;
    unawaited(_stop(source));
    if (source == SensorSource.light) _syncCamera();
    _notify();
  }

  /// Releases the hardware and forgets its values, so that nothing old is
  /// shown as live after a restart.
  Future<void> _stop(SensorSource source) async {
    final subscription = _subscriptions.remove(source);
    switch (source) {
      case SensorSource.pressure:
        _pressure = null;
      case SensorSource.accelerometer:
        _acceleration = null;
        _gravity.reset();
        _heading.reset();
        _vibration.clear();
      case SensorSource.gyroscope:
        _gyro = null;
      case SensorSource.magnetometer:
        _magnetic = null;
        _field.reset();
        _heading.reset();
      case SensorSource.compass:
        _compass = null;
        _heading.reset();
      case SensorSource.light:
        _light = null;
      case SensorSource.cameraExposure:
        _cameraLight = null;
      case SensorSource.steps:
        _step = null;
        _cadence.reset();
      case SensorSource.thermal:
        _thermal = null;
      case SensorSource.wifi:
        _radio = null;
      case SensorSource.microphone:
        _acoustic = null;
        _weightingBank = null;
        _recentSound = const [];
        _noSignalSeconds = 0;
      case SensorSource.battery || SensorSource.cellular:
        break;
    }
    try {
      await subscription?.cancel();
    } on Object {
      // Nothing more can be done to release it.
    }
  }

  /// The camera stands in for a missing light sensor, and only by choice.
  void _syncCamera() {
    final wanted =
        _running &&
        _calibration.enableCameraLuxProxy &&
        _isGranted(AppPermission.camera) &&
        _lightSensorMissing;
    if (!wanted) {
      unawaited(_stop(SensorSource.cameraExposure));
    } else if (!_errors.containsKey(SensorSource.cameraExposure)) {
      _start(SensorSource.cameraExposure);
    }
  }

  bool get _lightSensorMissing =>
      _statusOf(SensorSource.light) != CapabilityStatus.available;

  static bool _isBlocking(CapabilityStatus? status) =>
      status == CapabilityStatus.unavailableHardware ||
      status == CapabilityStatus.restrictedByOs;

  /// Browsers share a heading but not the magnetic field behind it.
  bool get _usesCompass =>
      _reported.containsKey(SensorSource.compass) &&
      _isBlocked(SensorSource.magnetometer);

  bool _isBlocked(SensorSource source) => _isBlocking(_reported[source]);

  static AppPermission? _permissionFor(SensorSource source) => switch (source) {
    SensorSource.microphone => AppPermission.microphone,
    SensorSource.steps => AppPermission.activityRecognition,
    SensorSource.cameraExposure => AppPermission.camera,
    _ => null,
  };

  CapabilityStatus _statusOf(SensorSource source) {
    final reported = _reported[source];
    if (reported != null && _isBlocking(reported)) return reported;
    final stream = switch (source) {
      SensorSource.cellular => SensorSource.wifi,
      SensorSource.battery => SensorSource.thermal,
      _ => source,
    };
    if (_errors[stream] case final error?) return error;
    final permission = _permissionFor(source);
    if (permission != null) {
      return _isGranted(permission)
          ? CapabilityStatus.available
          : CapabilityStatus.permissionRequired;
    }
    if (_subscriptions.containsKey(stream)) return CapabilityStatus.available;
    return reported ?? CapabilityStatus.offlineOrUnavailable;
  }

  @override
  Map<SensorSource, CapabilityStatus> get capabilities => {
    for (final source in {..._reported.keys, ..._errors.keys})
      source: switch (source) {
        SensorSource.wifi => _radio?.wifiStatus ?? _statusOf(source),
        SensorSource.cellular => _radio?.cellularStatus ?? _statusOf(source),
        _ => _statusOf(source),
      },
  };

  // Sensor events

  static bool _isFinite(VectorSample s) =>
      s.x.isFinite && s.y.isFinite && s.z.isFinite;

  void _onPressure(PressureSample sample) {
    if (!sample.hPa.isFinite || sample.hPa <= 0) return;
    _pressure = sample;
    _updated(const [QuantityKind.barometricPressure, QuantityKind.altitude]);
  }

  void _onAccelerometer(VectorSample raw) {
    if (!_isFinite(raw)) return;
    final now = _clock();
    _calibrate(raw, now);
    final corrected = _calibration.accelerometer?.apply(raw.x, raw.y, raw.z);
    final s = corrected == null
        ? raw
        : VectorSample(corrected.x, corrected.y, corrected.z, raw.timestamp);
    _acceleration = s;
    _gravity.add(s.x, s.y, s.z, now);
    final last = _vibration.lastOrNull;
    if (last != null && !_isWithin(last.at, now, _vectorMaxAge)) {
      _vibration.clear();
      _offGravitySince = null;
    }
    _vibration.add((at: now, magnitude: magnitude(s.x, s.y, s.z)));
    while (now.difference(_vibration.first.at) > _vibrationWindow) {
      _vibration.removeFirst();
    }
    _checkDrift(now);
    _updated(const [
      QuantityKind.acceleration,
      QuantityKind.vibration,
      QuantityKind.tilt,
    ]);
  }

  DateTime? _offGravitySince;
  bool _motionDrifted = false;

  @override
  bool get motionCalibrationDrifted => _motionDrifted;

  void _checkDrift(DateTime now) {
    if (_calibration.accelerometer == null || _motionDrifted) return;
    final off = magnitude(_gravity.x, _gravity.y, _gravity.z) - standardGravity;
    if (off.abs() < _driftLimit ||
        vibrationRms([for (final v in _vibration) v.magnitude]) >
            _restVibration) {
      _offGravitySince = null;
      return;
    }
    final since = _offGravitySince ??= now;
    if (now.difference(since) < _driftTime) return;
    _motionDrifted = true;
    _notify();
  }

  /// Whether readings can claim the accuracy of a calibrated sensor.
  bool get _motionCalibrated =>
      _calibration.accelerometer != null && !_motionDrifted;

  @override
  Set<PhoneSide>? get motionCalibration => _calibrator?.captured;
  @override
  bool get motionCalibrationFailed => _calibratorFailed;

  @override
  void startMotionCalibration() {
    if (!_running) return;
    _calibrator = AccelerometerCalibrator();
    _calibratorFailed = false;
    _notify();
  }

  @override
  void cancelMotionCalibration() {
    if (_calibrator == null) return;
    _calibrator = null;
    _notify();
  }

  void _calibrate(VectorSample raw, DateTime now) {
    final calibrator = _calibrator;
    if (calibrator == null) return;
    if (calibrator.add(raw.x, raw.y, raw.z, now) == null) return;
    if (calibrator.isComplete) {
      final correction = calibrator.solve();
      _calibrator = null;
      _calibratorFailed = correction == null;
      if (correction != null) {
        unawaited(
          updateCalibration(_calibration.copyWith(accelerometer: correction)),
        );
      }
    }
    _notify();
  }

  void _onMagnetometer(VectorSample s) {
    if (!_isFinite(s)) return;
    final now = _clock();
    _magnetic = s;
    _field.add(s.x, s.y, s.z, now);
    if (_gravity.isFresh(now)) {
      final degrees = magneticHeading(
        ax: _gravity.x,
        ay: _gravity.y,
        az: _gravity.z,
        mx: _field.x,
        my: _field.y,
        mz: _field.z,
      );
      if (degrees == null) {
        _heading.reset();
      } else {
        _addHeading(degrees, now);
      }
    }
    _updated(const [QuantityKind.magnetometer, QuantityKind.heading]);
  }

  /// Averaging the direction as a vector is what makes 359 to 0 smooth.
  void _addHeading(double degrees, DateTime now) {
    final radians = degrees * math.pi / 180;
    _heading.add(math.cos(radians), math.sin(radians), 0, now);
  }

  double get _headingDegrees {
    final degrees = math.atan2(_heading.y, _heading.x) * 180 / math.pi % 360;
    return degrees >= 360 ? 0 : degrees;
  }

  void _onCompass(CompassSample s) {
    if (!s.headingDeg.isFinite) return;
    _compass = s;
    _addHeading(s.headingDeg, _clock());
    _updated(const [QuantityKind.heading]);
  }

  void _onExposure(ExposureSample s) {
    final double lux;
    try {
      lux = illuminanceFromEv100(
        exposureValue100(
          iso: s.iso,
          exposureSeconds: s.exposureSeconds,
          aperture: s.aperture,
        ),
      );
    } on ArgumentError {
      return;
    }
    _cameraLight = (lux: lux, timestamp: s.timestamp);
    _updated(const [QuantityKind.ambientLight]);
  }

  void _onAudio(AudioFrame frame) {
    if (frame.samples.isEmpty || !frame.nominalSplAtFullScale.isFinite) return;
    if (frame.sampleRateHz < _minSampleRateHz) {
      _fail(SensorSource.microphone, CapabilityStatus.offlineOrUnavailable);
      return;
    }
    // Even a silent room has noise. Exact zeros mean the system muted the input.
    if (frame.samples.every((s) => s == 0)) {
      _noSignalSeconds += frame.samples.length / frame.sampleRateHz;
      if (_acoustic == null || isMicrophoneSilent) {
        _acoustic = null;
        _weightingBank = null;
        _recentSound = const [];
        _notify();
        return;
      }
    } else {
      _noSignalSeconds = 0;
    }
    var bank = _weightingBank;
    if (bank == null || bank.sampleRateHz != frame.sampleRateHz) {
      bank = _weightingBank = _WeightingBank(frame.sampleRateHz);
      _recentSound = const [];
    }
    final sound = [..._recentSound, ...frame.samples];
    _recentSound = sound.length > _spectrumSamples
        ? sound.sublist(sound.length - _spectrumSamples)
        : sound;
    final settled = bank.isSettled;
    final instant = bank.process(frame.samples);
    if (!settled) return;
    final levels = bank.smooth(
      instant,
      frame.samples.length / frame.sampleRateHz,
    );

    final offset = frame.nominalSplAtFullScale + _calibration.micTrimDb;
    final spl = {
      for (final entry in levels.entries) entry.key: entry.value + offset,
    };
    // Short peaks would vanish in the average.
    final current = instant[_weighting]! + offset;
    _acoustic = AcousticSnapshot(
      dbfs: levels[AcousticWeighting.zWeighted]!,
      splA: spl[AcousticWeighting.aWeighted]!,
      splC: spl[AcousticWeighting.cWeighted]!,
      splZ: spl[AcousticWeighting.zWeighted]!,
      peakHoldSpl: math.max(_acoustic?.peakHoldSpl ?? current, current),
      isClipped: isClipped(frame.samples),
      spectrum: computeSpectrum(_recentSound, frame.sampleRateHz),
      source: frame.source,
      timestamp: frame.timestamp,
    );
    _updated(const [QuantityKind.acousticSpl, QuantityKind.dominantFrequency]);
  }

  /// Whether [at] lies in the last [limit]. A clock set back makes data old.
  static bool _isWithin(DateTime at, DateTime now, Duration limit) {
    final age = now.difference(at);
    return !age.isNegative && age <= limit;
  }

  // History and recording

  void _updated(Iterable<QuantityKind> kinds) {
    final now = _clock();
    for (final kind in kinds) {
      final session = _activeSession;
      final toHistory = _isDue(_historyAt[kind], now, _historyInterval);
      final toSession =
          session != null && _isDue(_recordedAt[kind], now, _recordInterval);
      if (!toHistory && !toSession) continue;
      final reading = readingFor(kind);
      if (!reading.hasValue) continue;
      if (toSession) {
        _recordedAt[kind] = now;
        session.addSample(reading);
      }
      final value = reading.value;
      if (toHistory && value != null) {
        _historyAt[kind] = now;
        final points = _history[kind] ??= [];
        points.add(HistoryPoint(reading.timestamp, value));
        if (points.length > _maxHistory) points.removeAt(0);
      }
    }
    _notify();
  }

  static bool _isDue(DateTime? last, DateTime now, Duration interval) =>
      last == null || now.isBefore(last) || now.difference(last) >= interval;

  @override
  List<HistoryPoint> historyFor(QuantityKind kind) =>
      List.unmodifiable(_history[kind] ?? const <HistoryPoint>[]);

  @override
  bool get isRecording => _activeSession != null;
  @override
  TelemetrySession? get activeSession => _activeSession;
  @override
  TelemetrySession? get lastSession => _lastSession;

  @override
  void startRecording() {
    if (!_running || isRecording) return;
    final now = _clock();
    final id = now.toUtc().toIso8601String().replaceAll(RegExp('[:.]'), '-');
    final session = _activeSession = TelemetrySession(
      sessionId: 'physsense-$id',
      startedAt: now,
    );
    // Values that rarely change would otherwise be missing altogether.
    _recordedAt.clear();
    for (final kind in QuantityKind.values) {
      final reading = readingFor(kind);
      if (!reading.hasValue) continue;
      _recordedAt[kind] = now;
      session.addSample(reading);
    }
    _notify();
  }

  @override
  TelemetrySession? stopRecording() {
    final session = _finishRecording();
    if (session != null) _notify();
    return session;
  }

  TelemetrySession? _finishRecording() {
    final session = _activeSession;
    if (session == null) return null;
    session.endedAt = _clock();
    _activeSession = null;
    return _lastSession = session;
  }

  @override
  Future<void> exportLastSession(ExportFormat format) async {
    final session = _lastSession;
    if (session != null) await _exportService.share(session, format);
  }

  // Permissions

  @override
  PermissionOutcome? permissionState(AppPermission permission) =>
      _outcomes[permission];

  bool _isGranted(AppPermission permission) =>
      _outcomes[permission] == PermissionOutcome.granted;

  Future<void> _checkPermission(AppPermission permission) async {
    final request = _permissionRequests[permission];
    try {
      final outcome = await _permissionService.check(permission);
      // A request answered in the meantime is newer than this result.
      if (request != _permissionRequests[permission]) return;
      // Android reveals a permanent denial only when asked, never here.
      if (outcome == PermissionOutcome.denied &&
          _outcomes[permission] == PermissionOutcome.permanentlyDenied) {
        return;
      }
      _outcomes[permission] = outcome;
    } on Object {
      // Unknown counts as not granted.
    }
  }

  @override
  Future<PermissionOutcome> requestPermission(AppPermission permission) async {
    final outcome = await _permissionService.request(permission);
    if (_disposed) return outcome;
    _outcomes[permission] = outcome;
    _permissionRequests.update(permission, (n) => n + 1, ifAbsent: () => 1);
    if (outcome != PermissionOutcome.granted || !_running) {
      _notify();
      return outcome;
    }
    await _loadCapabilities();
    if (!_running) return outcome;
    switch (permission) {
      case AppPermission.location:
        // Restarted because it may be running without cellular access.
        unawaited(_stop(SensorSource.wifi));
        _start(SensorSource.wifi);
        _startLocation();
        unawaited(refreshEnvironment());
      case AppPermission.activityRecognition:
        _start(SensorSource.steps);
        // On iOS the barometer needs the same motion permission, and in
        // Safari every motion sensor does.
        for (final source in const [
          SensorSource.pressure,
          SensorSource.accelerometer,
          SensorSource.gyroscope,
          SensorSource.compass,
        ]) {
          if (_errors[source] == CapabilityStatus.permissionRequired) {
            _start(source);
          }
        }
      case AppPermission.camera:
        _errors.remove(SensorSource.cameraExposure);
        _syncCamera();
      case AppPermission.microphone:
        _errors.remove(SensorSource.microphone);
    }
    _notify();
    return outcome;
  }

  @override
  Future<void> openPermissionSettings() async {
    await _permissionService.openSettings();
  }

  // Sound

  @override
  bool get isMicrophoneActive =>
      _subscriptions.containsKey(SensorSource.microphone);
  @override
  bool get isMicrophoneSilent =>
      isMicrophoneActive && _noSignalSeconds >= _noSignalLimitSeconds;
  @override
  AcousticSnapshot? get acoustic => _acoustic;
  @override
  AcousticWeighting get weighting => _weighting;

  @override
  Future<void> startMicrophone() async {
    if (!_running || isMicrophoneActive) return;
    final epoch = _epoch;
    final request = ++_microphoneRequest;
    await _checkPermission(AppPermission.microphone);
    if (epoch != _epoch || request != _microphoneRequest) return;
    _start(SensorSource.microphone);
    _notify();
  }

  @override
  Future<void> stopMicrophone() async {
    _microphoneRequest++;
    if (!isMicrophoneActive) return;
    final stopped = _stop(SensorSource.microphone);
    _notify();
    await stopped;
  }

  @override
  void setWeighting(AcousticWeighting weighting) {
    if (weighting == _weighting) return;
    _weighting = weighting;
    // Levels in different weightings do not belong on one graph.
    _history.remove(QuantityKind.acousticSpl);
    _historyAt.remove(QuantityKind.acousticSpl);
    resetPeakHold();
  }

  @override
  void resetPeakHold() {
    final sound = _acoustic;
    _acoustic = sound?._adjusted(peakHoldSpl: sound.splFor(_weighting));
    _notify();
  }

  // Environment

  @override
  bool get isRefreshingEnvironment => _refresh != null;
  @override
  DateTime? get environmentFetchedAt => _outdoor?.fetchedAt;
  @override
  LocationFix? get environmentLocation =>
      _outdoor == null ? null : _environmentPlace;
  @override
  StationInfo? get environmentStation => _outdoor?.station;
  @override
  String? get environmentError => _environmentError;

  @override
  Future<void> refreshEnvironment({bool force = false}) {
    if (!_running) return Future.value();
    if (_refresh case final running?) return running;
    final epoch = _epoch;
    final refresh = _refresh = _refreshEnvironment(epoch, force: force)
        .whenComplete(() {
          if (epoch != _epoch) return;
          _refresh = null;
          _notify();
        });
    _notify();
    return refresh;
  }

  Future<void> _refreshEnvironment(int epoch, {required bool force}) async {
    if (!_isGranted(AppPermission.location)) {
      await _checkPermission(AppPermission.location);
      if (epoch != _epoch) return;
      if (!_isGranted(AppPermission.location)) {
        _environmentError = 'Outdoor data needs location permission.';
        return;
      }
    }

    _refreshStartedAt = _clock();
    _startLocation();
    LocationFix? fix;
    try {
      fix = await _locationService.currentFix();
    } on Object {
      fix = null;
    }
    if (epoch != _epoch) return;
    if (fix == null) {
      _refreshFailed = true;
      _environmentError = 'No location found. Check that location is on.';
      return;
    }
    _onFix(fix);

    EnvironmentalSnapshot? snapshot;
    try {
      snapshot = await _environmentClient.fetch(
        fix.latitude,
        fix.longitude,
        forceRefresh: force,
      );
    } on Object {
      snapshot = null;
    }
    if (epoch != _epoch) return;
    if (!_isNear(_onlineQnh?.place, fix, 10)) _onlineQnh = null;
    if (snapshot == null) {
      _refreshFailed = true;
      _environmentError = 'Outdoor data unavailable. Check your connection.';
      if (!_isNear(_environmentPlace, fix, _refreshDistanceKm)) {
        _outdoor = null;
      }
      return;
    }
    _outdoor = snapshot;
    _environmentPlace = fix;
    // A partial result without pressure keeps the last known QNH.
    final qnh = snapshot.pressureMslHpa;
    if (qnh != null && _isValidQnh(qnh)) {
      _onlineQnh = (hPa: qnh, fetchedAt: snapshot.fetchedAt, place: fix);
    }
    _refreshFailed = false;
    _environmentError = snapshot.isStale
        ? 'Could not update. Showing earlier data.'
        : null;
    _updated(const [..._environmentKinds, QuantityKind.altitude]);
  }

  static bool _isNear(LocationFix? a, LocationFix b, double km) =>
      a != null && _distanceKm(a, b) <= km;

  // Calibration

  @override
  CalibrationProfile get calibration => _calibration;

  static bool _isValidQnh(double qnh) =>
      qnh >= CalibrationProfile.minQnhHpa &&
      qnh <= CalibrationProfile.maxQnhHpa;

  @override
  double get effectiveQnhHpa =>
      isQnhAutomatic ? _onlineQnh!.hPa : _calibration.qnhPressureHpa;
  @override
  bool get isQnhAutomatic => _calibration.useAutoQnh && _onlineQnh != null;

  bool get _isQnhAssumed =>
      !isQnhAutomatic &&
      _calibration.qnhPressureHpa == const CalibrationProfile().qnhPressureHpa;

  double get _barometricSigmaM {
    if (!isQnhAutomatic) {
      return _isQnhAssumed ? _defaultQnhSigmaM : _manualQnhSigmaM;
    }
    return _isWithin(_onlineQnh!.fetchedAt, _clock(), _qnhFreshFor)
        ? _autoQnhSigmaM
        : _staleQnhSigmaM;
  }

  @override
  Future<void> updateCalibration(CalibrationProfile profile) {
    // Replaces invalid numbers, which would otherwise poison every reading.
    final valid = CalibrationProfile.fromJson(profile.toJson());
    _applyCalibration(valid);
    return _persist(() => _calibrationStore.save(valid));
  }

  @override
  Future<void> resetCalibration() {
    _applyCalibration(
      CalibrationProfile(
        acknowledgedDisclaimer: _calibration.acknowledgedDisclaimer,
      ),
    );
    final applied = _calibration;
    return _persist(() async {
      final stored = await _calibrationStore.reset();
      if (!_disposed && identical(_calibration, applied)) {
        _applyCalibration(stored);
      }
    });
  }

  /// Runs store operations one at a time, so the last change wins on disk. If
  /// one fails, the profile in memory stays in use until the app closes.
  Future<void> _persist(Future<void> Function() operation) =>
      _pendingSave = _pendingSave.then((_) async {
        try {
          await operation();
        } on Object catch (error) {
          debugPrint('Calibration was not saved: $error');
        }
      });

  void _applyCalibration(CalibrationProfile profile) {
    final previous = _calibration;
    _calibration = profile;
    _calibrationChanged = true;
    final trimChange = profile.micTrimDb - previous.micTrimDb;
    if (trimChange != 0) _acoustic = _acoustic?._adjusted(shiftDb: trimChange);
    // Any settings change makes a new object. Forgetting drift too often only
    // costs another five seconds at rest.
    if (!identical(profile.accelerometer, previous.accelerometer)) {
      _offGravitySince = null;
      _motionDrifted = false;
    }
    if (profile.enableCameraLuxProxy != previous.enableCameraLuxProxy) {
      _errors.remove(SensorSource.cameraExposure);
      _syncCamera();
    }
    _notify();
  }

  @override
  Future<bool> calibrateToKnownAltitude(double altitudeM) async {
    final pressure = _pressure;
    if (pressure == null || !altitudeM.isFinite) return false;
    final double qnh;
    try {
      qnh = qnhFromKnownAltitude(pressure.hPa, altitudeM);
    } on ArgumentError {
      return false;
    }
    if (!_isValidQnh(qnh)) return false;
    await updateCalibration(
      _calibration.copyWith(qnhPressureHpa: qnh, useAutoQnh: false),
    );
    return true;
  }

  // Readings

  @override
  QuantityReading readingFor(QuantityKind kind) => switch (kind) {
    QuantityKind.barometricPressure => _pressureReading(),
    QuantityKind.altitude => _altitudeReading(),
    QuantityKind.acousticSpl => _soundReading(),
    QuantityKind.dominantFrequency => _frequencyReading(),
    QuantityKind.ambientLight => _lightReading(),
    QuantityKind.thermalState => _thermalReading(),
    QuantityKind.batteryTemp => _batteryReading(),
    QuantityKind.acceleration => _vectorReading(
      kind,
      SensorSource.accelerometer,
      _acceleration,
      _gravity.at,
      'Accelerometer',
      uncertainty: _motionCalibrated
          ? _calibratedAccelerationSigma
          : _accelerationSigma,
      note: _motionDrifted
          ? _driftNote
          : _motionCalibrated
          ? null
          : _biasNote,
    ),
    QuantityKind.gyroscope => _vectorReading(
      kind,
      SensorSource.gyroscope,
      _gyro,
      _gyroAt,
      'Gyroscope',
    ),
    QuantityKind.magnetometer => _vectorReading(
      kind,
      SensorSource.magnetometer,
      _magnetic,
      _field.at,
      'Magnetometer',
      note: _hasInterference ? _interferenceNote : null,
    ),
    QuantityKind.vibration => _vibrationReading(),
    QuantityKind.tilt => _tiltReading(),
    QuantityKind.heading => _headingReading(),
    QuantityKind.stepCadence => _cadenceReading(),
    QuantityKind.wifiRssi => _radioReading(
      kind,
      SensorSource.wifi,
      _radio?.wifiRssiDbm,
      _radio?.wifiStatus,
      'Wi-Fi radio',
    ),
    QuantityKind.cellularDbm => _radioReading(
      kind,
      SensorSource.cellular,
      _radio?.cellularDbm,
      _radio?.cellularStatus,
      'Mobile radio',
    ),
    QuantityKind.airQuality => _environmentReading(
      kind,
      _outdoor?.airQuality,
      detail: _airQualityDetail(_outdoor?.airQuality, AirQualityScale.us),
    ),
    QuantityKind.localAirQuality => _localAirQualityReading(),
    QuantityKind.pm25 => _environmentReading(kind, _outdoor?.pm25),
    QuantityKind.pm10 => _environmentReading(kind, _outdoor?.pm10),
    QuantityKind.ambientTemp => _environmentReading(
      kind,
      _outdoor?.temperatureC,
    ),
    QuantityKind.relativeHumidity => _environmentReading(
      kind,
      _outdoor?.relativeHumidity,
    ),
    QuantityKind.uvIndex => _environmentReading(kind, _outdoor?.uvIndex),
  };

  QuantityReading _reading(
    QuantityKind kind,
    double value,
    String source,
    DateTime timestamp, {
    ProvenanceTier provenance = ProvenanceTier.onDeviceHardware,
    Map<String, double> secondary = const {},
    double? uncertainty,
    String? note,
    String? unit,
    bool isClipped = false,
    bool isStale = false,
  }) => QuantityReading(
    kind: kind,
    value: value,
    unit: unit ?? _units[kind]!,
    provenance: provenance,
    status: CapabilityStatus.available,
    sourceLabel: source,
    timestamp: timestamp,
    secondaryValues: secondary,
    uncertaintyEstimate: uncertainty,
    confidenceNote: note,
    isClipped: isClipped,
    isStale: isStale,
  );

  /// A reading with no value. [CapabilityStatus.available] here means that the
  /// source works but has not delivered yet, or is switched off.
  QuantityReading _empty(
    QuantityKind kind,
    CapabilityStatus status,
    String source, {
    ProvenanceTier provenance = ProvenanceTier.onDeviceHardware,
    String? note,
    Map<String, double> secondary = const {},
  }) => QuantityReading(
    kind: kind,
    value: null,
    unit: _units[kind]!,
    provenance: provenance,
    status: status,
    sourceLabel: source,
    timestamp: _clock(),
    secondaryValues: secondary,
    confidenceNote:
        note ??
        (status == CapabilityStatus.available
            ? 'Waiting for the first reading.'
            : null),
  );

  QuantityReading _stalled(QuantityKind kind, String label) => _empty(
    kind,
    CapabilityStatus.offlineOrUnavailable,
    label,
    note: 'The sensor stopped sending data.',
  );

  QuantityReading _pressureReading() {
    const kind = QuantityKind.barometricPressure;
    final sample = _pressure;
    if (sample == null) {
      return _empty(kind, _statusOf(SensorSource.pressure), 'Barometer');
    }
    return _reading(
      kind,
      sample.hPa,
      'Barometer',
      sample.timestamp,
      uncertainty: 1,
    );
  }

  static const String _datumNote =
      'Satellite height has an unknown reference: it may be above sea level or '
      'above the GPS ellipsoid, up to about 100 m apart.';

  QuantityReading _altitudeReading() {
    const kind = QuantityKind.altitude;
    final pressure = _pressure;
    final baro = pressure == null
        ? null
        : pressureToAltitude(pressure.hPa, qnhHpa: effectiveQnhHpa);

    final fix = _usableAltitudeFix;
    final gnss = fix?.altitudeM;
    final gnssSigma = fix == null ? _unknownGnssSigmaM : _gnssSigma(fix);
    final isMsl = fix?.altitudeIsMsl ?? false;
    final secondary = {'barometric': ?baro, 'gnss': ?gnss};

    final fused = fuseAltitude(
      baroM: baro,
      baroSigmaM: _barometricSigmaM,
      gnssM: isMsl ? gnss : null,
      gnssSigmaM: gnssSigma,
    );
    if (fused != null) {
      final notes = [
        if (fused.usedBaro && _isQnhAssumed)
          'Assumes standard sea-level pressure, so weather can shift the '
              'barometric height by 100 m or more.',
        if (gnss != null && !isMsl) '$_datumNote It is not used here.',
      ];
      return _reading(
        kind,
        fused.altitudeM,
        [
          if (fused.usedBaro) 'Barometer',
          if (fused.usedGnss) 'GNSS',
        ].join(' + '),
        fused.usedBaro ? pressure!.timestamp : fix!.timestamp,
        secondary: secondary,
        uncertainty: fused.sigmaM,
        note: notes.isEmpty ? null : notes.join(' '),
      );
    }

    final barometer = _statusOf(SensorSource.pressure);
    if (barometer == CapabilityStatus.available) {
      return _empty(kind, barometer, 'Barometer', secondary: secondary);
    }
    if (gnss != null) {
      return _reading(
        kind,
        gnss,
        'GNSS (reference unknown)',
        fix!.timestamp,
        secondary: secondary,
        uncertainty: math.sqrt(
          gnssSigma * gnssSigma + _geoidOffsetM * _geoidOffsetM,
        ),
        note: _datumNote,
      );
    }
    return _empty(
      kind,
      _isGranted(AppPermission.location)
          ? CapabilityStatus.offlineOrUnavailable
          : CapabilityStatus.permissionRequired,
      'GNSS',
      note: 'No barometer reading, and no recent satellite altitude.',
    );
  }

  LocationFix? get _usableAltitudeFix {
    final fix = _altitudeFix;
    if (fix == null || !fix.altitudeM!.isFinite) return null;
    final accuracy = fix.verticalAccuracyM;
    if (accuracy != null && !(accuracy >= 0 && accuracy.isFinite)) return null;
    // GNSS time may run slightly ahead of the phone clock, which is fine.
    return _clock().difference(fix.timestamp) <= _fixMaxAge ? fix : null;
  }

  QuantityReading _emptySound(QuantityKind kind) {
    final status = _statusOf(SensorSource.microphone);
    return _empty(
      kind,
      status,
      'Microphone',
      note: isMicrophoneSilent
          ? 'No sound is reaching the app.'
          : status == CapabilityStatus.available && !isMicrophoneActive
          ? 'The microphone is off.'
          : null,
    );
  }

  QuantityReading _soundReading() {
    final sound = _acoustic;
    if (sound == null) return _emptySound(QuantityKind.acousticSpl);
    final isTrimmed = _calibration.micTrimDb != 0;
    final trimmedError = _calibration.micReference.errorDb;
    final letter = switch (_weighting) {
      AcousticWeighting.aWeighted => 'A',
      AcousticWeighting.cWeighted => 'C',
      AcousticWeighting.zWeighted => 'Z',
    };
    return _reading(
      QuantityKind.acousticSpl,
      sound.splFor(_weighting),
      'Microphone (${sound.source}), $letter-weighted',
      sound.timestamp,
      secondary: {
        'dBFS': sound.dbfs,
        'dBA': sound.splA,
        'dBC': sound.splC,
        'dBZ': sound.splZ,
      },
      uncertainty: isTrimmed ? trimmedError : 10,
      isClipped: sound.isClipped,
      note: [
        if (sound.isClipped) 'Too loud for the microphone: reads low.',
        if (isTrimmed)
          'Adjusted by you. Still about ±${trimmedError.round()} dB, and more '
              'at other pitches or levels.'
        else
          'Not calibrated: can be off by 10 dB.',
      ].join(' '),
    );
  }

  QuantityReading _frequencyReading() {
    const kind = QuantityKind.dominantFrequency;
    final sound = _acoustic;
    if (sound == null) return _emptySound(kind);
    final hz = sound.spectrum.dominantFrequencyHz;
    if (hz == null) {
      return _empty(
        kind,
        CapabilityStatus.available,
        'Microphone (${sound.source})',
        note: 'Too quiet to find a dominant frequency.',
      );
    }
    final bins = sound.spectrum.frequenciesHz;
    return _reading(
      kind,
      hz,
      'Microphone (${sound.source})',
      sound.timestamp,
      uncertainty: bins.length > 1 ? (bins[1] - bins[0]) / 2 : null,
      isClipped: sound.isClipped,
      note: sound.isClipped ? 'Clipping adds false overtones.' : null,
    );
  }

  QuantityReading _lightReading() {
    const kind = QuantityKind.ambientLight;
    final sample = _light;
    if (sample != null) {
      return _reading(kind, sample.lux, 'Light sensor', sample.timestamp);
    }
    final camera = _cameraLight;
    if (camera != null) {
      return _reading(
        kind,
        camera.lux,
        'Camera exposure',
        camera.timestamp,
        provenance: ProvenanceTier.platformProxy,
        note:
            'Estimated from light reflected by the scene. It can be several '
            'times too high or too low, depending on what the camera sees.',
      );
    }
    final sensor = _statusOf(SensorSource.light);
    final cameraStatus = _statusOf(SensorSource.cameraExposure);
    if (!_lightSensorMissing || _isBlocking(cameraStatus)) {
      return _empty(kind, sensor, 'Light sensor');
    }
    if (_calibration.enableCameraLuxProxy) {
      return _empty(
        kind,
        cameraStatus,
        'Camera exposure',
        provenance: ProvenanceTier.platformProxy,
      );
    }
    return _empty(
      kind,
      sensor,
      'Light sensor',
      note: _reported.containsKey(SensorSource.cameraExposure)
          ? 'A camera-based estimate can be turned on in calibration.'
          : null,
    );
  }

  QuantityReading _thermalReading() {
    const kind = QuantityKind.thermalState;
    const source = 'Operating system';
    final sample = _thermal;
    if (sample == null || _isBlocked(SensorSource.thermal)) {
      return _empty(
        kind,
        _statusOf(SensorSource.thermal),
        source,
        provenance: ProvenanceTier.platformProxy,
      );
    }
    return QuantityReading(
      kind: kind,
      value: null,
      unit: _units[kind]!,
      provenance: ProvenanceTier.platformProxy,
      status: CapabilityStatus.available,
      sourceLabel: source,
      timestamp: sample.timestamp,
      thermalSeverity: sample.severity,
      confidenceNote: 'A category from the system, not a temperature.',
    );
  }

  QuantityReading _batteryReading() {
    const kind = QuantityKind.batteryTemp;
    const source = 'Battery';
    final sample = _thermal;
    final celsius = sample?.batteryCelsius;
    if (celsius != null) {
      return _reading(
        kind,
        celsius,
        source,
        sample!.timestamp,
        provenance: ProvenanceTier.platformProxy,
        note: 'Battery temperature, not air temperature.',
      );
    }
    final status = _statusOf(SensorSource.battery);
    return _empty(
      kind,
      sample != null && status == CapabilityStatus.available
          ? CapabilityStatus.unavailableHardware
          : status,
      source,
      provenance: ProvenanceTier.platformProxy,
    );
  }

  QuantityReading _vectorReading(
    QuantityKind kind,
    SensorSource source,
    VectorSample? sample,
    DateTime? receivedAt,
    String label, {
    double? uncertainty,
    String? note,
  }) {
    if (sample == null) return _empty(kind, _statusOf(source), label);
    final isSimulated = _simulated.contains(source);
    if (!_isWithin(receivedAt!, _clock(), _vectorMaxAge)) {
      return _stalled(kind, label);
    }
    return _reading(
      kind,
      magnitude(sample.x, sample.y, sample.z),
      isSimulated ? 'Simulated ${label.toLowerCase()}' : label,
      sample.timestamp,
      provenance: isSimulated
          ? ProvenanceTier.platformProxy
          : ProvenanceTier.onDeviceHardware,
      secondary: {'x': sample.x, 'y': sample.y, 'z': sample.z},
      uncertainty: uncertainty,
      note: note ?? (isSimulated ? _simulatedNote : null),
    );
  }

  bool get _hasInterference =>
      _field.at != null &&
      hasMagneticInterference(magnitude(_field.x, _field.y, _field.z));

  static const String _interferenceNote =
      'Unusual field strength: a magnet or metal is probably nearby.';

  QuantityReading _vibrationReading() {
    const kind = QuantityKind.vibration;
    const label = 'Accelerometer';
    if (_acceleration == null) {
      return _empty(kind, _statusOf(SensorSource.accelerometer), label);
    }
    if (!_gravity.isFresh(_clock())) return _stalled(kind, label);
    if (_vibration.last.at.difference(_vibration.first.at) <
        _vibrationMinSpan) {
      return _empty(kind, CapabilityStatus.available, label);
    }
    return _reading(
      kind,
      vibrationRms([for (final v in _vibration) v.magnitude]),
      label,
      _acceleration!.timestamp,
    );
  }

  QuantityReading _tiltReading() {
    const kind = QuantityKind.tilt;
    const label = 'Accelerometer';
    if (_acceleration == null) {
      return _empty(kind, _statusOf(SensorSource.accelerometer), label);
    }
    if (!_gravity.isFresh(_clock())) return _stalled(kind, label);
    final angles = tiltAngles(_gravity.x, _gravity.y, _gravity.z);
    if (angles == null) {
      return _empty(
        kind,
        CapabilityStatus.available,
        label,
        note: 'No clear direction of gravity.',
      );
    }
    return _reading(
      kind,
      angles.inclination,
      label,
      _acceleration!.timestamp,
      secondary: {'pitch': angles.pitch, 'roll': angles.roll},
      uncertainty: _motionCalibrated ? _calibratedTiltSigma : _tiltSigma,
      note: _motionDrifted ? _driftNote : null,
    );
  }

  QuantityReading _compassReading() {
    const kind = QuantityKind.heading;
    const label = 'Compass';
    final sample = _compass;
    if (sample == null) {
      return _empty(kind, _statusOf(SensorSource.compass), label);
    }
    if (!_heading.isFresh(_clock())) return _stalled(kind, label);
    return _reading(
      kind,
      _headingDegrees,
      label,
      sample.timestamp,
      uncertainty: math.max(sample.accuracyDeg ?? 15, 10),
      note: 'Relative to magnetic north.',
    );
  }

  QuantityReading _headingReading() {
    if (_usesCompass) return _compassReading();
    const kind = QuantityKind.heading;
    const label = 'Magnetometer + accelerometer';
    if (_acceleration == null || _magnetic == null) {
      final accelerometer = _statusOf(SensorSource.accelerometer);
      return _empty(
        kind,
        accelerometer == CapabilityStatus.available
            ? _statusOf(SensorSource.magnetometer)
            : accelerometer,
        label,
      );
    }
    final now = _clock();
    if (!_gravity.isFresh(now) || !_field.isFresh(now)) {
      return _stalled(kind, label);
    }
    if (!_heading.isFresh(now)) {
      return _empty(
        kind,
        CapabilityStatus.available,
        label,
        note: 'No clear direction in this position.',
      );
    }
    final magnetic = _headingDegrees;
    final declination = _latestFix?.declinationDeg;
    final degrees = (magnetic + (declination ?? 0)) % 360;
    final interference = _hasInterference;
    final needsMoving = (_magnetic!.accuracy ?? 3) <= 1;
    return _reading(
      kind,
      degrees >= 360 ? 0 : degrees,
      label,
      _magnetic!.timestamp,
      secondary: {if (declination != null) 'magnetic': magnetic},
      uncertainty: interference
          ? 45
          : switch (_magnetic!.accuracy) {
              0 => 45,
              1 => 30,
              2 => 15,
              _ => 10,
            },
      note: [
        if (interference) _interferenceNote,
        if (needsMoving)
          'The compass needs calibrating: move the phone in a figure of eight.',
        declination == null
            ? 'Relative to magnetic north.'
            : 'Relative to true north.',
      ].join(' '),
    );
  }

  QuantityReading _cadenceReading() {
    const kind = QuantityKind.stepCadence;
    const label = 'Step counter';
    final sample = _step;
    if (sample == null) {
      return _empty(kind, _statusOf(SensorSource.steps), label);
    }
    final now = _clock();
    final given = sample.cadenceStepsPerMinute;
    // iOS sends nothing when walking stops, so its last value must expire.
    final isCurrent = _isWithin(
      sample.timestamp,
      now,
      const Duration(seconds: 10),
    );
    return _reading(
      kind,
      given == null ? _cadence.current(now) : (isCurrent ? given : 0),
      label,
      sample.timestamp,
    );
  }

  QuantityReading _radioReading(
    QuantityKind kind,
    SensorSource source,
    double? dbm,
    CapabilityStatus? sampled,
    String label,
  ) {
    final status = sampled ?? _statusOf(source);
    if (dbm != null && status == CapabilityStatus.available) {
      return _reading(
        kind,
        dbm,
        label,
        _radio!.timestamp,
        provenance: ProvenanceTier.platformProxy,
      );
    }
    return _empty(
      kind,
      sampled == CapabilityStatus.available
          ? CapabilityStatus.offlineOrUnavailable
          : status,
      label,
      provenance: ProvenanceTier.platformProxy,
    );
  }

  QuantityReading _localAirQualityReading() {
    const kind = QuantityKind.localAirQuality;
    final scale = _outdoor?.localScale;
    if (scale == AirQualityScale.us) {
      return _empty(
        kind,
        CapabilityStatus.available,
        'Open-Meteo',
        provenance: ProvenanceTier.externalApi,
        note: 'The app uses the international scale for this country.',
      );
    }
    return _environmentReading(
      kind,
      _outdoor?.localAirQuality,
      unit: scale?.label,
      detail: _airQualityDetail(_outdoor?.localAirQuality, scale),
    );
  }

  static String? _airQualityDetail(double? value, AirQualityScale? scale) {
    if (value == null || scale == null) return null;
    final category = airQualityCategory(scale, value);
    final hours = particleHours(scale);
    return '$category on the ${scale.label} scale'
        '${hours > 1 ? ', from $hours-hour averages' : ''}.';
  }

  QuantityReading _environmentReading(
    QuantityKind kind,
    double? value, {
    String? unit,
    String? detail,
  }) {
    final station = _outdoor?.stationKinds.contains(kind) ?? false
        ? _outdoor!.station
        : null;
    // Goes into exports, so it must not name the station: that is a place
    // near the user.
    final label = station == null ? 'Open-Meteo' : 'OpenAQ station';
    const provenance = ProvenanceTier.externalApi;
    if (!_isGranted(AppPermission.location)) {
      return _empty(
        kind,
        CapabilityStatus.permissionRequired,
        label,
        provenance: provenance,
      );
    }
    if (value == null || !value.isFinite) {
      return _empty(
        kind,
        CapabilityStatus.offlineOrUnavailable,
        label,
        provenance: provenance,
      );
    }
    return _reading(
      kind,
      value,
      label,
      station?.measuredAt ?? _outdoor!.fetchedAt,
      provenance: provenance,
      unit: unit,
      isStale: _refreshFailed || (station == null && _outdoor!.isStale),
      note: [
        ?detail,
        station == null
            ? 'Outdoor model for your location, not measured there.'
            : 'Measured by a station ${station.distanceKm.toStringAsFixed(1)} '
                  'km from you.',
      ].join(' '),
    );
  }
}

/// Exponential smoothing that tolerates uneven sampling and starts again after
/// a gap.
class _VectorLowPass {
  _VectorLowPass(this.timeConstant);

  final Duration timeConstant;
  double x = 0, y = 0, z = 0;
  DateTime? at;

  void add(double nx, double ny, double nz, DateTime now) {
    final elapsed = isFresh(now) ? now.difference(at!) : null;
    final weight = elapsed == null
        ? 1.0
        : 1 - math.exp(-elapsed.inMicroseconds / timeConstant.inMicroseconds);
    x += (nx - x) * weight;
    y += (ny - y) * weight;
    z += (nz - z) * weight;
    at = now;
  }

  bool isFresh(DateTime now) =>
      at != null && LiveTelemetryController._isWithin(at!, now, _vectorMaxAge);

  void reset() => at = null;
}

/// All three weightings for one sample rate, with state kept across frames.
class _WeightingBank {
  _WeightingBank(this.sampleRateHz)
    : _filters = {
        for (final w in AcousticWeighting.values)
          w: WeightingFilter(w, sampleRateHz),
      };

  final int sampleRateHz;
  final Map<AcousticWeighting, WeightingFilter> _filters;
  int _processed = 0;

  /// Whether the start-up transient is over.
  bool get isSettled => _processed >= sampleRateHz * _filterSettleSeconds;

  final Map<AcousticWeighting, double> _power = {};

  /// Averages the energy, not the decibels.
  Map<AcousticWeighting, double> smooth(
    Map<AcousticWeighting, double> dbfs,
    double seconds,
  ) => dbfs.map((w, level) {
    final power = math.pow(10, level / 10).toDouble();
    final last = _power[w];
    final weight =
        1 -
        math.exp(
          -seconds *
              Duration.microsecondsPerSecond /
              _soundSmoothing.inMicroseconds,
        );
    final next = last == null ? power : last + (power - last) * weight;
    _power[w] = next;
    return MapEntry(w, 10 * math.log(next) / math.ln10);
  });

  Map<AcousticWeighting, double> process(List<double> samples) {
    _processed += samples.length;
    return _filters.map((w, f) => MapEntry(w, rmsDbfs(f.process(samples))));
  }
}

extension on AcousticSnapshot {
  AcousticSnapshot _adjusted({double shiftDb = 0, double? peakHoldSpl}) =>
      AcousticSnapshot(
        dbfs: dbfs,
        splA: splA + shiftDb,
        splC: splC + shiftDb,
        splZ: splZ + shiftDb,
        peakHoldSpl: peakHoldSpl ?? this.peakHoldSpl + shiftDb,
        isClipped: this.isClipped,
        spectrum: spectrum,
        source: source,
        timestamp: timestamp,
      );
}
