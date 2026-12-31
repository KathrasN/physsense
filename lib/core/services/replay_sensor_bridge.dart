import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/models.dart';
import 'sensor_bridge.dart';

/// One source of a [ReplaySensorBridge]. Emits what [script] yields for each
/// listener, plus anything passed to [add] or [fail].
class ReplayFeed<T> {
  ReplayFeed(this.source);

  final SensorSource source;

  /// Called for each new listener; the stream is cancelled with it.
  Stream<T> Function()? script;

  /// When set, listening fails with this status, as native code does for a
  /// source that is missing, restricted or lacks permission.
  CapabilityStatus? fault;

  final Set<MultiStreamController<T>> _listeners = {};
  int _listenCount = 0;

  int get activeListeners => _listeners.length;

  /// How many times the source was started.
  int get listenCount => _listenCount;

  late final Stream<T> stream = Stream<T>.multi((controller) {
    _listenCount++;
    _listeners.add(controller);
    StreamSubscription<T>? scripted;
    controller.onCancel = () {
      _listeners.remove(controller);
      return scripted?.cancel();
    };
    final status = fault;
    if (status != null) {
      _listeners.remove(controller);
      controller
        ..addError(SensorUnavailableException(source, status, 'Injected fault'))
        ..close();
      return;
    }
    scripted = script?.call().listen(
      controller.addSync,
      onError: controller.addErrorSync,
    );
  }, isBroadcast: true);

  /// Sends [value] to current listeners at once.
  void add(T value) {
    for (final listener in _listeners.toList()) {
      listener.addSync(value);
    }
  }

  /// Breaks the running stream. A later listener starts normally unless
  /// [fault] is set.
  void fail(CapabilityStatus status) {
    final ended = _listeners.toList();
    _listeners.clear();
    for (final listener in ended) {
      listener
        ..addErrorSync(
          SensorUnavailableException(source, status, 'Injected fault'),
        )
        ..closeSync();
    }
  }
}

/// Deterministic [SensorBridge] for tests and demos. Without a script a source
/// is silent.
class ReplaySensorBridge implements SensorBridge {
  ReplaySensorBridge({
    Map<SensorSource, CapabilityStatus>? capabilities,
    this._clock = DateTime.now,
  }) : reportedCapabilities =
           capabilities ??
           {
             for (final s in SensorSource.values)
               if (s != SensorSource.compass) s: CapabilityStatus.available,
           };

  /// A phone lying almost flat in a quiet room with a 440 Hz tone playing.
  factory ReplaySensorBridge.demo({DateTime Function() clock = DateTime.now}) {
    final bridge = ReplaySensorBridge(clock: clock);
    double wave(int i, double period, double amplitude) =>
        amplitude * math.sin(2 * math.pi * i / period);
    bridge.pressureFeed.script = () => bridge.every(
      const Duration(milliseconds: 200),
      (i, t) => PressureSample(1008.5 + wave(i, 150, 0.05), t),
    );
    bridge.accelerometerFeed.script = () => bridge.every(
      const Duration(milliseconds: 20),
      (i, t) => VectorSample(wave(i, 400, 0.5), wave(i, 550, 0.4), 9.79, t),
    );
    bridge.gyroscopeFeed.script = () => bridge.every(
      const Duration(milliseconds: 20),
      (i, t) => VectorSample(wave(i, 400, 0.01), wave(i, 550, 0.01), 0, t),
    );
    bridge.magnetometerFeed.script = () => bridge.every(
      const Duration(milliseconds: 20),
      (i, t) => VectorSample(wave(i, 900, 6), 22, -40, t),
    );
    bridge.lightFeed.script = () => bridge.every(
      const Duration(milliseconds: 500),
      (i, t) => LightSample(320 + wave(i, 40, 12), t),
    );
    bridge.stepsFeed.script = () => bridge.every(
      const Duration(milliseconds: 600),
      (i, t) => StepSample(totalSteps: i, timestamp: t),
    );
    bridge.thermalFeed.script = () => bridge.every(
      const Duration(seconds: 10),
      (i, t) => ThermalSample(
        severity: ThermalSeverity.nominal,
        batteryCelsius: 31.5,
        timestamp: t,
      ),
    );
    bridge.radioFeed.script = () => bridge.every(
      const Duration(seconds: 2),
      (i, t) => RadioSample(
        wifiStatus: CapabilityStatus.available,
        cellularStatus: CapabilityStatus.available,
        wifiRssiDbm: -56 + wave(i, 12, 3),
        cellularDbm: -94 + wave(i, 17, 4),
        timestamp: t,
      ),
    );
    bridge.scriptSine(frequencyHz: 440, amplitude: 0.01);
    return bridge;
  }

  final DateTime Function() _clock;

  /// What [capabilities] returns. Change it to simulate a changed device.
  Map<SensorSource, CapabilityStatus> reportedCapabilities;

  final pressureFeed = ReplayFeed<PressureSample>(SensorSource.pressure);
  final accelerometerFeed = ReplayFeed<VectorSample>(
    SensorSource.accelerometer,
  );
  final gyroscopeFeed = ReplayFeed<VectorSample>(SensorSource.gyroscope);
  final magnetometerFeed = ReplayFeed<VectorSample>(SensorSource.magnetometer);
  final compassFeed = ReplayFeed<CompassSample>(SensorSource.compass);
  final lightFeed = ReplayFeed<LightSample>(SensorSource.light);
  final cameraExposureFeed = ReplayFeed<ExposureSample>(
    SensorSource.cameraExposure,
  );
  final stepsFeed = ReplayFeed<StepSample>(SensorSource.steps);
  final thermalFeed = ReplayFeed<ThermalSample>(SensorSource.thermal);
  final radioFeed = ReplayFeed<RadioSample>(SensorSource.wifi);
  final audioFeed = ReplayFeed<AudioFrame>(SensorSource.microphone);

  List<ReplayFeed<Object>> get feeds => [
    pressureFeed,
    accelerometerFeed,
    gyroscopeFeed,
    magnetometerFeed,
    compassFeed,
    lightFeed,
    cameraExposureFeed,
    stepsFeed,
    thermalFeed,
    radioFeed,
    audioFeed,
  ];

  /// Makes a source fail the way native code reports it: in the capability map
  /// and when listened to. Battery and cellular have no stream of their own.
  void injectFault(SensorSource source, CapabilityStatus status) {
    reportedCapabilities = {...reportedCapabilities, source: status};
    for (final feed in feeds) {
      if (feed.source == source) feed.fault = status;
    }
  }

  /// First event at once, then one every [period].
  Stream<T> every<T>(
    Duration period,
    T Function(int index, DateTime now) build,
  ) => Stream<T>.multi((controller) {
    var i = 0;
    void emit() => controller.add(build(i++, _clock()));
    emit();
    final timer = Timer.periodic(period, (_) => emit());
    controller.onCancel = timer.cancel;
  });

  /// Makes the microphone hear a phase-continuous sine in real time.
  void scriptSine({
    required double frequencyHz,
    required double amplitude,
    int sampleRateHz = 48000,
    int frameLength = 4096,
    String source = 'REPLAY',
    double nominalSplAtFullScale = 120,
  }) {
    audioFeed.script = () => every(
      Duration(microseconds: frameLength * 1000000 ~/ sampleRateHz),
      (i, t) => AudioFrame(
        samples: sine(
          frequencyHz: frequencyHz,
          amplitude: amplitude,
          sampleRateHz: sampleRateHz,
          length: frameLength,
          startIndex: i * frameLength,
        ),
        sampleRateHz: sampleRateHz,
        source: source,
        nominalSplAtFullScale: nominalSplAtFullScale,
        timestamp: t,
      ),
    );
  }

  static Float32List sine({
    required double frequencyHz,
    required double amplitude,
    required int sampleRateHz,
    required int length,
    int startIndex = 0,
  }) {
    final out = Float32List(length);
    for (var i = 0; i < length; i++) {
      out[i] =
          amplitude *
          math.sin(2 * math.pi * frequencyHz * (startIndex + i) / sampleRateHz);
    }
    return out;
  }

  @override
  Future<Map<SensorSource, CapabilityStatus>> capabilities() async =>
      Map.of(reportedCapabilities);

  Set<SensorSource> simulated = {};

  @override
  Future<Set<SensorSource>> simulatedSources() async => Set.of(simulated);

  @override
  Stream<PressureSample> get pressure => pressureFeed.stream;
  @override
  Stream<VectorSample> get accelerometer => accelerometerFeed.stream;
  @override
  Stream<VectorSample> get gyroscope => gyroscopeFeed.stream;
  @override
  Stream<VectorSample> get magnetometer => magnetometerFeed.stream;
  @override
  Stream<CompassSample> get compass => compassFeed.stream;
  @override
  Stream<LightSample> get light => lightFeed.stream;
  @override
  Stream<ExposureSample> get cameraExposure => cameraExposureFeed.stream;
  @override
  Stream<StepSample> get steps => stepsFeed.stream;
  @override
  Stream<ThermalSample> get thermal => thermalFeed.stream;
  @override
  Stream<RadioSample> get radio => radioFeed.stream;
  @override
  Stream<AudioFrame> get audio => audioFeed.stream;
}
