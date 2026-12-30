import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/platform_sensor_bridge.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';

const _codec = StandardMethodCodec();
const _prefix = 'com.physsense.phys_sense/';

/// Stands in for the native side of one EventChannel, at byte level.
class _Native {
  _Native(this.name, {List<String> listenErrors = const []}) {
    final errors = [...listenErrors];
    _messenger.setMockMessageHandler('$_prefix$name', (message) async {
      final method = _codec.decodeMethodCall(message).method;
      calls.add(method);
      if (method == 'listen' && errors.isNotEmpty) {
        return _codec.encodeErrorEnvelope(
          code: errors.removeAt(0),
          message: 'no',
        );
      }
      return _codec.encodeSuccessEnvelope(null);
    });
  }

  final String name;
  final List<String> calls = [];

  static TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> _deliver(ByteData data) async =>
      _messenger.handlePlatformMessage('$_prefix$name', data, (_) {});

  Future<void> send(Object? event) =>
      _deliver(_codec.encodeSuccessEnvelope(event));

  /// Android's EventSink.error.
  Future<void> sendError(String code) =>
      _deliver(_codec.encodeErrorEnvelope(code: code, message: 'no'));
}

Matcher _unavailable(SensorSource source, CapabilityStatus status) =>
    isA<SensorUnavailableException>()
        .having((e) => e.source, 'source', source)
        .having((e) => e.status, 'status', status);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 5, 1);
  late PlatformSensorBridge bridge;
  setUp(() => bridge = PlatformSensorBridge(clock: () => now));

  /// Sends [events] and returns what reached Dart.
  Future<List<T>> receive<T>(
    String channel,
    Stream<T> stream,
    List<Object?> events,
  ) async {
    final native = _Native(channel);
    final got = <T>[];
    final sub = stream.listen(got.add);
    await pumpEventQueue();
    for (final e in events) {
      await native.send(e);
    }
    await sub.cancel();
    return got;
  }

  group('payloads', () {
    test('pressure is stamped on receipt; bad events are dropped', () async {
      final got = await receive('pressure', bridge.pressure, [
        {'hPa': 1001.5},
        {'hPa': double.nan},
        {'hPa': double.infinity},
        {'hPa': '1000'},
        {'hPa': 0.0},
        <String, Object?>{},
        null,
        'text',
        {'hPa': 1002},
      ]);
      expect(got.map((s) => s.hPa), [1001.5, 1002]);
      expect(got.first.timestamp, now);
    });

    test('vectors need three finite numbers', () async {
      final got = await receive('accelerometer', bridge.accelerometer, [
        {'x': 1.0, 'y': 2.0},
        {'x': 1.0, 'y': 2.0, 'z': double.nan},
        {'x': 0.1, 'y': -0.2, 'z': 9.81},
      ]);
      expect(got, hasLength(1));
      expect((got[0].x, got[0].y, got[0].z), (0.1, -0.2, 9.81));
    });

    test('light may be zero but not negative', () async {
      final got = await receive('light', bridge.light, [
        {'lux': -1.0},
        {'lux': 0.0},
      ]);
      expect(got.map((s) => s.lux), [0]);
    });

    test('camera exposure must be positive', () async {
      final got = await receive('cameraExposure', bridge.cameraExposure, [
        {'iso': 100.0, 'exposureSeconds': 0.0, 'aperture': 1.8},
        {'iso': 100.0, 'exposureSeconds': 0.01, 'aperture': 1.8},
      ]);
      expect(got.single.exposureSeconds, 0.01);
    });

    test('step cadence is optional but not malformed', () async {
      final got = await receive('steps', bridge.steps, [
        {'totalSteps': 5, 'cadence': null},
        {'totalSteps': 6, 'cadence': 'fast'},
        {'totalSteps': 7.5},
        {'totalSteps': -1},
        {'totalSteps': 8, 'cadence': 104.0},
      ]);
      expect(got.map((s) => s.totalSteps), [5, 8]);
      expect(got.map((s) => s.cadenceStepsPerMinute), [null, 104]);
    });

    test('thermal severity names map; unknown ones are unknown', () async {
      final got = await receive('thermal', bridge.thermal, [
        {'severity': 'critical', 'batteryCelsius': 41.5},
        {'severity': 'plasma', 'batteryCelsius': null},
        {'batteryCelsius': 30.0},
      ]);
      expect(got.map((s) => s.severity), [
        ThermalSeverity.critical,
        ThermalSeverity.unknown,
      ]);
      expect(got.map((s) => s.batteryCelsius), [41.5, null]);
    });

    test('radio statuses are independent', () async {
      final got = await receive('radio', bridge.radio, [
        {
          'wifiRssiDbm': -60.0,
          'cellularDbm': null,
          'wifiStatus': 'available',
          'cellularStatus': 'permissionRequired',
        },
        {'wifiStatus': 'available', 'cellularStatus': 'bogus'},
      ]);
      expect(got.single.wifiRssiDbm, -60);
      expect(got.single.wifiStatus, CapabilityStatus.available);
      expect(got.single.cellularStatus, CapabilityStatus.permissionRequired);
    });

    test('audio crosses the real codec as Float32List', () async {
      Map<String, Object?> frame(Object? samples) => {
        'samples': samples,
        'sampleRate': 48000,
        'source': 'UNPROCESSED',
        'nominalSplAtFullScale': 124.0,
      };
      final got = await receive('audio', bridge.audio, [
        frame(Float32List.fromList([0, 0.5, -1])),
        frame(Float32List.fromList([0, double.nan])),
        frame(Float32List(0)),
        frame([0.0, 0.5]),
        {...frame(Float32List(4)), 'sampleRate': 0},
        {...frame(Float32List(4)), 'nominalSplAtFullScale': null},
      ]);
      expect(got.single.samples, isA<Float32List>());
      expect(got.single.samples, [0, 0.5, -1]);
      expect(got.single.sampleRateHz, 48000);
      expect(got.single.source, 'UNPROCESSED');
      expect(got.single.nominalSplAtFullScale, 124);
    });
  });

  group('errors', () {
    for (final status in CapabilityStatus.values) {
      if (status == CapabilityStatus.available) continue;
      test('${status.name} from onListen and from the sink', () async {
        _Native('pressure', listenErrors: [status.name]);
        await expectLater(
          bridge.pressure,
          emitsInOrder([
            emitsError(_unavailable(SensorSource.pressure, status)),
            emitsDone,
          ]),
        );

        final light = _Native('light');
        final expectation = expectLater(
          bridge.light,
          emitsInOrder([
            emitsError(_unavailable(SensorSource.light, status)),
            emitsDone,
          ]),
        );
        await pumpEventQueue();
        await light.sendError(status.name);
        await expectation;
      });
    }

    test('an unknown code means temporarily unavailable', () async {
      _Native('radio', listenErrors: ['E_WHATEVER']);
      await expectLater(
        bridge.radio,
        emitsError(
          _unavailable(
            SensorSource.wifi,
            CapabilityStatus.offlineOrUnavailable,
          ),
        ),
      );
    });

    test('a missing plugin means missing hardware', () async {
      await expectLater(
        bridge.gyroscope,
        emitsError(
          _unavailable(
            SensorSource.gyroscope,
            CapabilityStatus.unavailableHardware,
          ),
        ),
      );
    });

    test('listening again after a failure starts afresh', () async {
      final native = _Native('pressure', listenErrors: ['permissionRequired']);
      await expectLater(bridge.pressure, emitsError(anything));
      final got = <double>[];
      final sub = bridge.pressure.listen((s) => got.add(s.hPa));
      await pumpEventQueue();
      await native.send({'hPa': 990.0});
      expect(got, [990]);
      await sub.cancel();
    });
  });

  group('sharing one native handler', () {
    test('two listeners: one listen, one cancel, neither disturbs', () async {
      final native = _Native('pressure');
      final a = <double>[], b = <double>[];
      final subA = bridge.pressure.listen((s) => a.add(s.hPa));
      final subB = bridge.pressure.listen((s) => b.add(s.hPa));
      await pumpEventQueue();
      await native.send({'hPa': 1000.0});
      await subA.cancel();
      await native.send({'hPa': 1001.0});
      expect(a, [1000]);
      expect(b, [1000, 1001]);
      expect(native.calls, ['listen']);
      await subB.cancel();
      await pumpEventQueue();
      expect(native.calls, ['listen', 'cancel']);
    });

    test('cancel then listen at once keeps the order and works', () async {
      final native = _Native('pressure');
      final first = bridge.pressure.listen((_) {});
      unawaited(first.cancel());
      final got = <double>[];
      final second = bridge.pressure.listen((s) => got.add(s.hPa));
      await pumpEventQueue();
      expect(native.calls, ['listen', 'cancel', 'listen']);
      await native.send({'hPa': 1000.0});
      expect(got, [1000]);
      await second.cancel();
    });

    test('a late failure of a cancelled start spares the next one', () async {
      final native = _Native('pressure', listenErrors: ['permissionRequired']);
      final errors = <Object>[];
      final first = bridge.pressure.listen((_) {}, onError: errors.add);
      unawaited(first.cancel());
      final got = <double>[];
      final second = bridge.pressure.listen(
        (s) => got.add(s.hPa),
        onError: errors.add,
      );
      await pumpEventQueue();
      await native.send({'hPa': 1000.0});
      expect(errors, isEmpty);
      expect(got, [1000]);
      await second.cancel();
    });

    test('a second thermal listener gets the current state', () async {
      final native = _Native('thermal');
      final subA = bridge.thermal.listen((_) {});
      await pumpEventQueue();
      await native.send({'severity': 'severe'});
      final got = <ThermalSeverity>[];
      final subB = bridge.thermal.listen((s) => got.add(s.severity));
      await pumpEventQueue();
      expect(got, [ThermalSeverity.severe]);
      await subA.cancel();
      await subB.cancel();
    });
  });

  group('capabilities', () {
    void answer(
      Future<Object?> Function() reply, {
      String method = 'getCapabilities',
    }) => _Native._messenger.setMockMethodCallHandler(
      const MethodChannel('${_prefix}methods'),
      (call) {
        expect(call.method, method);
        return reply();
      },
    );
    tearDown(
      () => _Native._messenger.setMockMethodCallHandler(
        const MethodChannel('${_prefix}methods'),
        null,
      ),
    );

    test('maps known names and ignores the rest', () async {
      answer(
        () async => {
          'pressure': 'unavailableHardware',
          'wifi': 'restrictedByOs',
          'tricorder': 'available',
          'light': 'maybe',
          'steps': 3,
        },
      );
      expect(await bridge.capabilities(), {
        SensorSource.pressure: CapabilityStatus.unavailableHardware,
        SensorSource.wifi: CapabilityStatus.restrictedByOs,
      });
    });

    test('reads simulated sources and ignores unknown names', () async {
      const method = 'getSimulatedSources';
      answer(() async => ['gyroscope', 'tricorder', 4], method: method);
      expect(await bridge.simulatedSources(), {SensorSource.gyroscope});
      answer(() async => throw PlatformException(code: 'x'), method: method);
      expect(await bridge.simulatedSources(), isEmpty);
    });

    test('never throws', () async {
      expect(await bridge.capabilities(), isEmpty);
      answer(() async => throw PlatformException(code: 'x'));
      expect(await bridge.capabilities(), isEmpty);
      answer(() async => 'nonsense');
      expect(await bridge.capabilities(), isEmpty);
    });
  });
}
