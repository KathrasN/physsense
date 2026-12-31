import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../models/models.dart';
import 'sensor_bridge.dart';

const String _prefix = 'com.physsense.phys_sense/';

/// [SensorBridge] over the native channels described in ARCHITECTURE.md.
class PlatformSensorBridge implements SensorBridge {
  PlatformSensorBridge({this._messenger, this._clock = DateTime.now});

  final BinaryMessenger? _messenger;
  final DateTime Function() _clock;

  late final _pressure = _hub('pressure', SensorSource.pressure, (m, t) {
    final hPa = _positive(m['hPa']);
    return hPa == null ? null : PressureSample(hPa, t);
  });
  late final _accelerometer = _hub(
    'accelerometer',
    SensorSource.accelerometer,
    _vector,
  );
  late final _gyroscope = _hub('gyroscope', SensorSource.gyroscope, _vector);
  late final _magnetometer = _hub(
    'magnetometer',
    SensorSource.magnetometer,
    _vector,
  );
  late final _light = _hub('light', SensorSource.light, (m, t) {
    final lux = _finite(m['lux']);
    return lux == null || lux < 0 ? null : LightSample(lux, t);
  });
  late final _cameraExposure = _hub(
    'cameraExposure',
    SensorSource.cameraExposure,
    (m, t) {
      final iso = _positive(m['iso']);
      final seconds = _positive(m['exposureSeconds']);
      final aperture = _positive(m['aperture']);
      if (iso == null || seconds == null || aperture == null) return null;
      return ExposureSample(
        iso: iso,
        exposureSeconds: seconds,
        aperture: aperture,
        timestamp: t,
      );
    },
  );
  late final _steps = _hub('steps', SensorSource.steps, (m, t) {
    final total = m['totalSteps'];
    final cadence = _finite(m['cadence']);
    if (total is! int || total < 0) return null;
    if (_malformedOptional(m['cadence']) || (cadence ?? 0) < 0) return null;
    return StepSample(
      totalSteps: total,
      cadenceStepsPerMinute: cadence,
      timestamp: t,
    );
  });
  late final _thermal = _hub('thermal', SensorSource.thermal, (m, t) {
    final severity = m['severity'];
    if (severity is! String || _malformedOptional(m['batteryCelsius'])) {
      return null;
    }
    return ThermalSample(
      severity:
          ThermalSeverity.values.asNameMap()[severity] ??
          ThermalSeverity.unknown,
      batteryCelsius: _finite(m['batteryCelsius']),
      timestamp: t,
    );
  }, replaysLast: true);
  late final _radio = _hub('radio', SensorSource.wifi, (m, t) {
    final wifi = _status(m['wifiStatus']);
    final cellular = _status(m['cellularStatus']);
    if (wifi == null ||
        cellular == null ||
        _malformedOptional(m['wifiRssiDbm']) ||
        _malformedOptional(m['cellularDbm'])) {
      return null;
    }
    return RadioSample(
      wifiRssiDbm: _finite(m['wifiRssiDbm']),
      cellularDbm: _finite(m['cellularDbm']),
      wifiStatus: wifi,
      cellularStatus: cellular,
      timestamp: t,
    );
  });
  late final _audio = _hub('audio', SensorSource.microphone, (m, t) {
    final samples = m['samples'];
    final rate = m['sampleRate'];
    final source = m['source'];
    final nominal = _finite(m['nominalSplAtFullScale']);
    if (samples is! Float32List ||
        samples.isEmpty ||
        rate is! int ||
        rate <= 0 ||
        source is! String ||
        nominal == null) {
      return null;
    }
    for (var i = 0; i < samples.length; i++) {
      if (!samples[i].isFinite) return null;
    }
    return AudioFrame(
      samples: samples,
      sampleRateHz: rate,
      source: source,
      nominalSplAtFullScale: nominal,
      timestamp: t,
    );
  });

  @override
  Future<Set<SensorSource>> simulatedSources() async {
    try {
      final raw = await MethodChannel(
        '${_prefix}methods',
        const StandardMethodCodec(),
        _messenger,
      ).invokeMethod<Object?>('getSimulatedSources');
      if (raw is! List<Object?>) return {};
      final sources = SensorSource.values.asNameMap();
      return {for (final name in raw) ?sources[name]};
    } on Object {
      // iOS does not implement this: its sensors are real.
      return {};
    }
  }

  @override
  Future<Map<SensorSource, CapabilityStatus>> capabilities() async {
    try {
      final raw = await MethodChannel(
        '${_prefix}methods',
        const StandardMethodCodec(),
        _messenger,
      ).invokeMethod<Object?>('getCapabilities');
      if (raw is! Map<Object?, Object?>) return {};
      final sources = SensorSource.values.asNameMap();
      final result = <SensorSource, CapabilityStatus>{};
      raw.forEach((key, value) {
        final source = sources[key];
        final status = _status(value);
        if (source != null && status != null) result[source] = status;
      });
      return result;
    } on Object {
      return {};
    }
  }

  @override
  Stream<PressureSample> get pressure => _pressure.stream;
  @override
  Stream<VectorSample> get accelerometer => _accelerometer.stream;
  @override
  Stream<VectorSample> get gyroscope => _gyroscope.stream;
  @override
  Stream<VectorSample> get magnetometer => _magnetometer.stream;

  /// The phones share the magnetic field itself.
  @override
  Stream<CompassSample> get compass => const Stream.empty();
  @override
  Stream<LightSample> get light => _light.stream;
  @override
  Stream<ExposureSample> get cameraExposure => _cameraExposure.stream;
  @override
  Stream<StepSample> get steps => _steps.stream;
  @override
  Stream<ThermalSample> get thermal => _thermal.stream;
  @override
  Stream<RadioSample> get radio => _radio.stream;
  @override
  Stream<AudioFrame> get audio => _audio.stream;

  _ChannelHub<T> _hub<T>(
    String name,
    SensorSource source,
    T? Function(Map<Object?, Object?> payload, DateTime t) parse, {
    bool replaysLast = false,
  }) => _ChannelHub<T>(
    channel: MethodChannel(
      '$_prefix$name',
      const StandardMethodCodec(),
      _messenger,
    ),
    source: source,
    parse: (payload) => parse(payload, _clock()),
    replaysLast: replaysLast,
  );

  static VectorSample? _vector(Map<Object?, Object?> m, DateTime t) {
    final x = _finite(m['x']), y = _finite(m['y']), z = _finite(m['z']);
    if (x == null || y == null || z == null) return null;
    final accuracy = m['accuracy'];
    return VectorSample(
      x,
      y,
      z,
      t,
      accuracy: accuracy is int ? accuracy : null,
    );
  }

  static double? _finite(Object? v) =>
      v is num && v.isFinite ? v.toDouble() : null;

  static double? _positive(Object? v) {
    final d = _finite(v);
    return d == null || d <= 0 ? null : d;
  }

  static bool _malformedOptional(Object? v) => v != null && _finite(v) == null;
}

CapabilityStatus? _status(Object? name) =>
    name is String ? CapabilityStatus.values.asNameMap()[name] : null;

/// Shares one native stream handler between any number of Dart listeners.
///
/// Speaks the EventChannel wire protocol directly, because EventChannel sends
/// a failed `listen` (including a missing plugin) to FlutterError and never to
/// the stream.
class _ChannelHub<T> {
  _ChannelHub({
    required this.channel,
    required this.source,
    required this.parse,
    required this.replaysLast,
  });

  final MethodChannel channel;
  final SensorSource source;
  final T? Function(Map<Object?, Object?> payload) parse;

  /// For channels that send only on change, so that a second listener does not
  /// wait for the next change.
  final bool replaysLast;

  final Set<MultiStreamController<T>> _listeners = {};
  T? _last;

  /// Identifies the current activation; replies to older ones are ignored.
  Object? _activation;

  late final Stream<T> stream = Stream<T>.multi((controller) {
    _listeners.add(controller);
    controller.onCancel = () => _remove(controller);
    if (_activation == null) {
      _activate();
    } else if (_last case final last?) {
      controller.add(last);
    }
  }, isBroadcast: true);

  void _activate() {
    final activation = _activation = Object();
    channel.binaryMessenger.setMessageHandler(channel.name, (message) async {
      if (identical(activation, _activation)) _onMessage(message);
      return null;
    });
    unawaited(
      channel
          .invokeMethod<void>('listen')
          .then<void>(
            (_) {},
            onError: (Object error) {
              if (identical(activation, _activation)) _fail(error);
            },
          ),
    );
  }

  void _onMessage(ByteData? message) {
    if (message == null) return _finish(null);
    final Object? payload;
    try {
      payload = channel.codec.decodeEnvelope(message);
    } on PlatformException catch (e) {
      return _fail(e);
    } on Object {
      return;
    }
    if (payload is! Map<Object?, Object?>) return;
    final sample = parse(payload);
    if (sample == null) return;
    if (replaysLast) _last = sample;
    for (final listener in _listeners.toList()) {
      listener.addSync(sample);
    }
  }

  void _fail(Object error) => _finish(switch (error) {
    PlatformException(:final code, :final message) =>
      SensorUnavailableException(
        source,
        _status(code) ?? CapabilityStatus.offlineOrUnavailable,
        message,
      ),
    MissingPluginException() => SensorUnavailableException(
      source,
      CapabilityStatus.unavailableHardware,
      'Not implemented on this platform',
    ),
    _ => SensorUnavailableException(
      source,
      CapabilityStatus.offlineOrUnavailable,
      '$error',
    ),
  });

  /// Ends every listener, so that listening again activates afresh.
  void _finish(SensorUnavailableException? error) {
    final ended = _listeners.toList();
    _listeners.clear();
    _deactivate();
    for (final listener in ended) {
      if (error != null) listener.addErrorSync(error);
      listener.closeSync();
    }
  }

  void _remove(MultiStreamController<T> controller) {
    if (_listeners.remove(controller) && _listeners.isEmpty) _deactivate();
  }

  void _deactivate() {
    _activation = null;
    _last = null;
    channel.binaryMessenger.setMessageHandler(channel.name, null);
    // A failed cancel means that nothing was running natively.
    unawaited(
      channel
          .invokeMethod<void>('cancel')
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }
}
