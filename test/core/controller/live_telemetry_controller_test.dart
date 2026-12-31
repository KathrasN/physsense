import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/controller/live_telemetry_controller.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';
import 'package:phys_sense/core/services/replay_sensor_bridge.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';

import '../../support/fake_services.dart';

const _ms = Duration(milliseconds: 1);

/// A controller on fake time with every dependency exposed.
class Rig {
  Rig(this.async, {Set<AppPermission> granted = const {}})
    : permissions = FakePermissionService(granted) {
    bridge = ReplaySensorBridge(clock: () => now);
    controller = LiveTelemetryController(
      bridge: bridge,
      permissionService: permissions,
      locationService: location,
      environmentClient: environment,
      calibrationStore: store,
      exportService: exporter,
      clock: () => now,
    )..addListener(() => notifications.add(async.elapsed));
  }

  static final DateTime _start = DateTime.utc(2026, 6, 1, 12);

  final FakeAsync async;
  final FakePermissionService permissions;
  final location = FakeLocationService();
  final environment = FakeEnvironmentClient();
  final store = FakeCalibrationStore();
  final exporter = FakeExportService();
  late final ReplaySensorBridge bridge;
  late final LiveTelemetryController controller;
  final List<Duration> notifications = [];

  DateTime get now => _start.add(async.elapsed);

  void start() {
    unawaited(controller.initialize());
    async.flushMicrotasks();
  }

  QuantityReading read(QuantityKind kind) => controller.readingFor(kind);

  void pressure(double hPa) =>
      bridge.pressureFeed.add(PressureSample(hPa, now));
  void accelerate(double x, double y, double z) =>
      bridge.accelerometerFeed.add(VectorSample(x, y, z, now));
  void magnetic(double x, double y, double z) =>
      bridge.magnetometerFeed.add(VectorSample(x, y, z, now));

  LocationFix fix({
    double? altitude,
    double? accuracy,
    bool msl = false,
    double latitude = 50,
    double? declination,
  }) => LocationFix(
    latitude: latitude,
    declinationDeg: declination,
    longitude: 8,
    altitudeM: altitude,
    verticalAccuracyM: accuracy,
    altitudeIsMsl: msl,
    timestamp: now,
  );

  void refresh() {
    unawaited(controller.refreshEnvironment(force: true));
    async.flushMicrotasks();
  }

  int get running =>
      bridge.feeds.fold(0, (sum, feed) => sum + feed.activeListeners);
}

void rigTest(
  String name,
  void Function(Rig rig, FakeAsync async) body, {
  Set<AppPermission> granted = const {},
}) => test(name, () {
  fakeAsync((async) {
    final rig = Rig(async, granted: granted);
    body(rig, async);
    rig.controller.dispose();
    async.flushMicrotasks();
    expect(rig.running, 0, reason: 'streams left after dispose');
    expect(async.pendingTimers, isEmpty, reason: 'timers left after dispose');
  });
});

/// ISA altitude, written independently of the implementation:
/// 44330.77 m and 0.190263 follow from T0 288.15 K, 6.5 K/km, g 9.80665.
double isaAltitude(double hPa, double qnh) =>
    44330.77 * (1 - math.pow(hPa / qnh, 0.190263));

void main() {
  group('start', () {
    rigTest('prompts for nothing and starts permission-free sensors', (
      rig,
      async,
    ) {
      rig.start();
      expect(rig.controller.isReady, isTrue);
      expect(rig.permissions.requests, isEmpty);
      expect(
        {
          for (final f in rig.bridge.feeds)
            if (f.activeListeners == 1) f.source,
        },
        {
          SensorSource.pressure,
          SensorSource.accelerometer,
          SensorSource.gyroscope,
          SensorSource.magnetometer,
          SensorSource.light,
          SensorSource.thermal,
          SensorSource.wifi,
        },
      );
      expect(rig.location.calls, 0);
    });

    rigTest('a simulated gyroscope is shown as a phone estimate', (rig, async) {
      rig.bridge.simulated = {SensorSource.gyroscope};
      rig.start();
      rig.bridge.gyroscopeFeed.add(VectorSample(0, 0, 2, rig.now));
      rig.bridge.accelerometerFeed.add(VectorSample(0, 0, 9.8, rig.now));
      async.elapse(const Duration(milliseconds: 200));
      final gyro = rig.controller.readingFor(QuantityKind.gyroscope);
      expect(gyro.value, 2);
      expect(gyro.provenance, ProvenanceTier.platformProxy);
      expect(gyro.confidenceNote, contains('no such sensor'));
      expect(
        rig.controller.readingFor(QuantityKind.acceleration).provenance,
        ProvenanceTier.onDeviceHardware,
      );
    });

    rigTest('survives an unreadable calibration store', (rig, async) {
      rig.store.error = StateError('disk');
      rig.start();
      expect(rig.controller.isReady, isTrue);
      expect(rig.controller.calibration.qnhPressureHpa, 1013.25);
    });

    rigTest('every kind always has a reading that explains itself', (
      rig,
      async,
    ) {
      void check() {
        for (final kind in QuantityKind.values) {
          final r = rig.read(kind);
          expect(r.kind, kind);
          expect(r.hasValue, isFalse);
          if (r.status == CapabilityStatus.available) {
            expect(r.confidenceNote, isNotNull, reason: kind.name);
          }
        }
      }

      check();
      rig.start();
      check();
    });

    rigTest('permission and provenance are reported per kind', (rig, async) {
      rig.start();
      for (final kind in [
        QuantityKind.acousticSpl,
        QuantityKind.dominantFrequency,
        QuantityKind.stepCadence,
        QuantityKind.airQuality,
        QuantityKind.localAirQuality,
        QuantityKind.pm25,
        QuantityKind.pm10,
        QuantityKind.ambientTemp,
        QuantityKind.relativeHumidity,
        QuantityKind.uvIndex,
      ]) {
        expect(
          rig.read(kind).status,
          CapabilityStatus.permissionRequired,
          reason: kind.name,
        );
      }
      for (final kind in [
        QuantityKind.thermalState,
        QuantityKind.batteryTemp,
        QuantityKind.wifiRssi,
        QuantityKind.cellularDbm,
      ]) {
        expect(rig.read(kind).provenance, ProvenanceTier.platformProxy);
      }
      expect(
        rig.read(QuantityKind.uvIndex).provenance,
        ProvenanceTier.externalApi,
      );
      expect(rig.read(QuantityKind.uvIndex).sourceLabel, 'Open-Meteo');
      expect(
        rig.read(QuantityKind.tilt).provenance,
        ProvenanceTier.onDeviceHardware,
      );
    });
  });

  group('faults', () {
    rigTest('missing barometer and light sensor leave the rest running', (
      rig,
      async,
    ) {
      rig.bridge
        ..injectFault(
          SensorSource.pressure,
          CapabilityStatus.unavailableHardware,
        )
        ..injectFault(SensorSource.light, CapabilityStatus.unavailableHardware);
      rig.start();
      rig.accelerate(0, 0, 9.81);
      expect(
        rig.read(QuantityKind.barometricPressure).status,
        CapabilityStatus.unavailableHardware,
      );
      expect(
        rig.read(QuantityKind.ambientLight).status,
        CapabilityStatus.unavailableHardware,
      );
      expect(rig.read(QuantityKind.acceleration).value, closeTo(9.81, 1e-9));
      expect(rig.bridge.pressureFeed.listenCount, 0);
    });

    rigTest('a source failing only when listened to is reported', (rig, async) {
      rig.bridge.pressureFeed.fault = CapabilityStatus.permissionRequired;
      rig.start();
      expect(
        rig.controller.capabilities[SensorSource.pressure],
        CapabilityStatus.permissionRequired,
      );
      rig.bridge.lightFeed.add(LightSample(5, rig.now));
      expect(rig.read(QuantityKind.ambientLight).value, 5);
    });

    rigTest('an error mid-stream drops the value and retries on resume', (
      rig,
      async,
    ) {
      rig.start();
      rig.pressure(1000);
      rig.bridge.pressureFeed.fail(CapabilityStatus.offlineOrUnavailable);
      async.flushMicrotasks();
      final r = rig.read(QuantityKind.barometricPressure);
      expect(r.value, isNull);
      expect(r.status, CapabilityStatus.offlineOrUnavailable);
      expect(rig.bridge.accelerometerFeed.activeListeners, 1);

      unawaited(rig.controller.onBackground());
      unawaited(rig.controller.onForeground());
      async.flushMicrotasks();
      rig.pressure(1001);
      expect(rig.read(QuantityKind.barometricPressure).value, 1001);
    });

    rigTest('critical thermal state has no number', (rig, async) {
      rig.start();
      rig.bridge.thermalFeed.add(
        ThermalSample(
          severity: ThermalSeverity.critical,
          batteryCelsius: 46.5,
          timestamp: rig.now,
        ),
      );
      final state = rig.read(QuantityKind.thermalState);
      expect(state.value, isNull);
      expect(state.thermalSeverity, ThermalSeverity.critical);
      expect(state.status, CapabilityStatus.available);
      expect(rig.read(QuantityKind.batteryTemp).value, 46.5);
    });

    rigTest('no battery temperature on iOS', (rig, async) {
      rig.start();
      rig.bridge.thermalFeed.add(
        ThermalSample(severity: ThermalSeverity.nominal, timestamp: rig.now),
      );
      expect(
        rig.read(QuantityKind.batteryTemp).status,
        CapabilityStatus.unavailableHardware,
      );
    });

    rigTest('radio restricted by the OS is not started', (rig, async) {
      rig.bridge
        ..injectFault(SensorSource.wifi, CapabilityStatus.restrictedByOs)
        ..injectFault(SensorSource.cellular, CapabilityStatus.restrictedByOs);
      rig.start();
      expect(rig.bridge.radioFeed.listenCount, 0);
      expect(
        rig.read(QuantityKind.wifiRssi).status,
        CapabilityStatus.restrictedByOs,
      );
      expect(
        rig.read(QuantityKind.cellularDbm).status,
        CapabilityStatus.restrictedByOs,
      );
    });

    rigTest('wifi works while cellular lacks permission', (rig, async) {
      rig.start();
      rig.bridge.radioFeed.add(
        RadioSample(
          wifiStatus: CapabilityStatus.available,
          cellularStatus: CapabilityStatus.permissionRequired,
          wifiRssiDbm: -61,
          timestamp: rig.now,
        ),
      );
      expect(rig.read(QuantityKind.wifiRssi).value, -61);
      expect(
        rig.read(QuantityKind.cellularDbm).status,
        CapabilityStatus.permissionRequired,
      );
    });
  });

  group('lifecycle', () {
    rigTest('background stops everything and closes the recording', (
      rig,
      async,
    ) {
      rig.start();
      unawaited(rig.controller.startMicrophone());
      async.flushMicrotasks();
      rig.controller.startRecording();
      rig.pressure(1000);
      async.elapse(_ms * 700);
      rig.pressure(1001);
      expect(rig.controller.isMicrophoneActive, isTrue);

      unawaited(rig.controller.onBackground());
      async.flushMicrotasks();
      expect(rig.running, 0);
      expect(async.pendingTimers, isEmpty);
      expect(rig.controller.isMicrophoneActive, isFalse);
      expect(rig.controller.isRecording, isFalse);
      expect(rig.controller.lastSession!.endedAt, rig.now);
      expect(
        rig.controller.lastSession!.samples
            .where((s) => s.kind == QuantityKind.barometricPressure)
            .map((s) => s.value),
        [1000, 1001],
      );

      unawaited(rig.controller.onForeground());
      async.flushMicrotasks();
      expect(rig.bridge.pressureFeed.activeListeners, 1);
      expect(rig.bridge.audioFeed.activeListeners, 0);
      expect(
        rig.read(QuantityKind.barometricPressure).value,
        isNull,
        reason: 'values from before the pause are not live',
      );
    }, granted: {AppPermission.microphone});

    rigTest('rapid switching leaves one subscription each', (rig, async) {
      rig.start();
      for (var i = 0; i < 5; i++) {
        unawaited(rig.controller.onBackground());
        unawaited(rig.controller.onForeground());
      }
      async.flushMicrotasks();
      for (final feed in rig.bridge.feeds) {
        expect(feed.activeListeners, lessThanOrEqualTo(1));
      }
      expect(rig.bridge.pressureFeed.activeListeners, 1);
      expect(rig.bridge.pressureFeed.listenCount, 2);
    });

    rigTest('background during start-up keeps hardware off', (rig, async) {
      rig.store.loadGate = Completer();
      rig.start();
      unawaited(rig.controller.onBackground());
      async.flushMicrotasks();
      rig.notifications.clear();
      rig.store.loadGate!.complete();
      async.flushMicrotasks();
      expect(rig.controller.isReady, isTrue);
      expect(rig.running, 0);
      expect(rig.notifications, isEmpty);

      unawaited(rig.controller.onForeground());
      async.flushMicrotasks();
      expect(rig.bridge.pressureFeed.activeListeners, 1);
    });

    rigTest('late results after background change nothing', (rig, async) {
      rig.start();
      rig.location
        ..gate = Completer()
        ..fix = rig.fix(altitude: 100, msl: true);
      rig.refresh();
      expect(rig.controller.isRefreshingEnvironment, isTrue);
      rig.permissions.checkGate = Completer();
      unawaited(rig.controller.startMicrophone());
      rig.permissions.requestGate = Completer();
      unawaited(
        rig.controller.requestPermission(AppPermission.activityRecognition),
      );
      async.flushMicrotasks();

      unawaited(rig.controller.onBackground());
      async.flushMicrotasks();
      rig.notifications.clear();
      rig.location.gate!.complete();
      rig.permissions.checkGate!.complete();
      rig.permissions.requestGate!.complete();
      async.elapse(const Duration(seconds: 5));

      expect(rig.running, 0);
      expect(rig.notifications, isEmpty);
      expect(rig.environment.calls, isEmpty);
      expect(rig.controller.isRefreshingEnvironment, isFalse);
    }, granted: {AppPermission.location, AppPermission.microphone});

    test('late results after dispose are ignored', () {
      fakeAsync((async) {
        final rig = Rig(async)..store.loadGate = Completer();
        rig.start();
        rig.controller.dispose();
        rig.store.loadGate!.complete();
        async.flushMicrotasks();
        expect(rig.running, 0);
        expect(rig.notifications, isEmpty);
      });
    });

    rigTest('stopping while the microphone is starting wins', (rig, async) {
      rig.start();
      rig.permissions.checkGate = Completer();
      unawaited(rig.controller.startMicrophone());
      unawaited(rig.controller.stopMicrophone());
      rig.permissions.checkGate!.complete();
      async.flushMicrotasks();
      expect(rig.controller.isMicrophoneActive, isFalse);
      expect(rig.bridge.audioFeed.listenCount, 0);
    }, granted: {AppPermission.microphone});
  });

  group('rates', () {
    rigTest('20 Hz notifications with a trailing one', (rig, async) {
      rig.start();
      async.elapse(const Duration(seconds: 1));
      rig.notifications.clear();
      for (var i = 0; i < 100; i++) {
        rig.accelerate(0, 0, 9.8);
        async.elapse(_ms * 10);
      }
      expect(rig.notifications.length, inInclusiveRange(19, 21));
      for (var i = 1; i < rig.notifications.length; i++) {
        expect(
          rig.notifications[i] - rig.notifications[i - 1],
          greaterThanOrEqualTo(_ms * 50),
        );
      }

      async.elapse(const Duration(seconds: 1));
      rig.notifications.clear();
      rig.pressure(1000);
      rig.pressure(1001);
      expect(rig.notifications, hasLength(1));
      async.elapse(const Duration(seconds: 1));
      expect(rig.notifications, hasLength(2));
      expect(async.pendingTimers, isEmpty);
    });

    rigTest('history is bounded and thinned, sessions are 5 Hz', (rig, async) {
      rig.start();
      rig.controller.startRecording();
      for (var i = 0; i < 50 * 100; i++) {
        rig.pressure(1000 + i / 1000);
        async.elapse(_ms * 20);
      }
      final history = rig.controller.historyFor(
        QuantityKind.barometricPressure,
      );
      expect(history, hasLength(600));
      expect(
        history.last.timestamp.difference(history.first.timestamp),
        _ms * 100 * 599,
      );
      final session = rig.controller.stopRecording()!;
      expect(
        session.computeSummary()[QuantityKind.barometricPressure]!.count,
        500,
      );
      expect(rig.controller.stopRecording(), isNull);
    });

    rigTest('a recording starts with values that rarely change', (rig, async) {
      rig.start();
      rig.bridge.thermalFeed.add(
        ThermalSample(severity: ThermalSeverity.light, timestamp: rig.now),
      );
      async.elapse(const Duration(minutes: 1));
      rig.controller.startRecording();
      expect(
        rig.controller.activeSession!.samples.single.thermalSeverity,
        ThermalSeverity.light,
      );
    });
  });

  group('motion', () {
    rigTest('tilt is smoothed and never stale', (rig, async) {
      rig.start();
      rig.accelerate(0, 0, 9.81);
      expect(rig.read(QuantityKind.tilt).value, closeTo(0, 1e-9));

      // One noisy sample must not swing the angle to 90°.
      async.elapse(_ms * 20);
      rig.accelerate(9.81, 0, 0);
      expect(rig.read(QuantityKind.tilt).value, lessThan(15));

      for (var i = 0; i < 100; i++) {
        async.elapse(_ms * 20);
        rig.accelerate(
          0,
          9.81 * math.sin(math.pi / 6),
          9.81 * math.cos(math.pi / 6),
        );
      }
      final tilt = rig.read(QuantityKind.tilt);
      expect(tilt.value, closeTo(30, 0.1));
      expect(tilt.secondaryValues['pitch'], closeTo(30, 0.1));

      async.elapse(const Duration(seconds: 2));
      expect(rig.read(QuantityKind.tilt).value, isNull);
      expect(
        rig.read(QuantityKind.tilt).status,
        CapabilityStatus.offlineOrUnavailable,
      );
      rig.accelerate(0, 0, 9.81);
      expect(
        rig.read(QuantityKind.tilt).value,
        closeTo(0, 1e-9),
        reason: 'the filter restarts after a gap',
      );
    });

    /// Flat phone whose top points [degrees] clockwise from north.
    void point(Rig rig, double degrees) {
      final r = degrees * math.pi / 180;
      rig.accelerate(0, 0, 9.81);
      rig.magnetic(-20 * math.sin(r), 20 * math.cos(r), -40);
    }

    rigTest('heading crosses north without swinging through south', (
      rig,
      async,
    ) {
      rig.start();
      point(rig, 359);
      expect(rig.read(QuantityKind.heading).value, closeTo(359, 0.01));
      for (var i = 0; i < 200; i++) {
        async.elapse(_ms * 20);
        point(rig, i.isEven ? 1 : 359);
        final h = rig.read(QuantityKind.heading).value!;
        expect(math.min(h, 360 - h), lessThanOrEqualTo(1.01));
      }
      for (var i = 0; i < 200; i++) {
        async.elapse(_ms * 20);
        point(rig, 90);
      }
      expect(rig.read(QuantityKind.heading).value, closeTo(90, 0.1));
    });

    rigTest('heading needs a live accelerometer', (rig, async) {
      rig.start();
      point(rig, 45);
      expect(rig.read(QuantityKind.heading).value, closeTo(45, 0.01));
      for (var i = 0; i < 20; i++) {
        async.elapse(_ms * 100);
        rig.magnetic(0, 20, -40);
      }
      expect(rig.read(QuantityKind.heading).value, isNull);
      expect(rig.read(QuantityKind.magnetometer).value, isNotNull);
    });

    rigTest('a magnet nearby is flagged', (rig, async) {
      rig.start();
      rig.magnetic(0, 200, 0);
      expect(
        rig.read(QuantityKind.magnetometer).confidenceNote,
        contains('magnet'),
      );
    });

    rigTest('vibration is the RMS about the mean over a second', (rig, async) {
      rig.start();
      // 5 Hz, amplitude 0.6 on top of gravity: RMS 0.6/√2.
      for (var i = 0; i < 200; i++) {
        rig.accelerate(0, 0, 9.81 + 0.6 * math.sin(2 * math.pi * i / 10));
        async.elapse(_ms * 20);
      }
      expect(rig.read(QuantityKind.vibration).value, closeTo(0.424, 0.01));
      for (var i = 0; i < 60; i++) {
        rig.accelerate(0, 0, 9.81);
        async.elapse(_ms * 20);
      }
      expect(rig.read(QuantityKind.vibration).value, closeTo(0, 1e-9));
    });

    rigTest('cadence from a bare counter, falling to zero at rest', (
      rig,
      async,
    ) {
      rig.start();
      for (var i = 0; i < 20; i++) {
        rig.bridge.stepsFeed.add(StepSample(totalSteps: i, timestamp: rig.now));
        async.elapse(_ms * 500);
      }
      expect(rig.read(QuantityKind.stepCadence).value, closeTo(120, 1));
      async.elapse(const Duration(seconds: 30));
      expect(rig.read(QuantityKind.stepCadence).value, 0);

      rig.bridge.stepsFeed.add(
        StepSample(
          totalSteps: 40,
          cadenceStepsPerMinute: 98,
          timestamp: rig.now,
        ),
      );
      expect(rig.read(QuantityKind.stepCadence).value, 98);
      async.elapse(const Duration(seconds: 30));
      expect(rig.read(QuantityKind.stepCadence).value, 0);
    }, granted: {AppPermission.activityRecognition});
  });

  group('altitude', () {
    const location = {AppPermission.location};

    rigTest('QNH: assumed, then automatic, then manual', (rig, async) {
      rig.location.fix = rig.fix();
      rig.start();
      rig.pressure(1000);
      var r = rig.read(QuantityKind.altitude);
      expect(r.value, closeTo(isaAltitude(1000, 1013.25), 0.1));
      final assumed = r.uncertaintyEstimate!;
      expect(r.confidenceNote, contains('weather'));
      expect(rig.controller.isQnhAutomatic, isFalse);

      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        pressureMslHpa: 1030,
      );
      rig.refresh();
      r = rig.read(QuantityKind.altitude);
      expect(rig.controller.isQnhAutomatic, isTrue);
      expect(rig.controller.effectiveQnhHpa, 1030);
      expect(r.value, closeTo(isaAltitude(1000, 1030), 0.1));
      expect(r.uncertaintyEstimate! * 5, lessThan(assumed));

      unawaited(
        rig.controller.updateCalibration(
          const CalibrationProfile(qnhPressureHpa: 990, useAutoQnh: false),
        ),
      );
      r = rig.read(QuantityKind.altitude);
      expect(rig.controller.isQnhAutomatic, isFalse);
      expect(r.value, closeTo(isaAltitude(1000, 990), 0.1));
      expect(r.uncertaintyEstimate! * 5, lessThan(assumed));
    }, granted: location);

    rigTest('a partial refresh keeps the last QNH', (rig, async) {
      rig.location.fix = rig.fix();
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        pressureMslHpa: 1030,
      );
      rig.start();
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        airQuality: 40,
      );
      rig.refresh();
      expect(rig.controller.effectiveQnhHpa, 1030);
      rig.location.fix = rig.fix(latitude: 52);
      rig.refresh();
      expect(rig.controller.isQnhAutomatic, isFalse, reason: 'moved 200 km');
    }, granted: location);

    rigTest('sea-level GNSS dominates an uncalibrated barometer', (rig, async) {
      rig.location.fix = rig.fix(altitude: 300, accuracy: 10, msl: true);
      rig.start();
      rig.pressure(1000);
      final r = rig.read(QuantityKind.altitude);
      final baro = isaAltitude(1000, 1013.25);
      expect(r.value, inExclusiveRange(290, 300));
      expect(r.secondaryValues['gnss'], 300);
      expect(r.secondaryValues['barometric'], closeTo(baro, 0.1));
      expect(r.sourceLabel, 'Barometer + GNSS');

      async.elapse(const Duration(minutes: 3));
      rig.pressure(1000);
      final aged = rig.read(QuantityKind.altitude);
      expect(aged.value, closeTo(baro, 0.1));
      expect(aged.secondaryValues.containsKey('gnss'), isFalse);
    }, granted: location);

    rigTest('GNSS with an unknown datum is shown but not fused', (rig, async) {
      rig.location.fix = rig.fix(altitude: 300, accuracy: 5);
      rig.start();
      expect(
        rig.read(QuantityKind.altitude).value,
        isNull,
        reason: 'the barometer is about to deliver',
      );
      rig.pressure(1000);
      final r = rig.read(QuantityKind.altitude);
      expect(r.value, closeTo(isaAltitude(1000, 1013.25), 0.1));
      expect(r.secondaryValues['gnss'], 300);
      expect(r.confidenceNote, contains('unknown reference'));
    }, granted: location);

    rigTest('without a barometer it is the value, with the note', (rig, async) {
      rig.bridge.injectFault(
        SensorSource.pressure,
        CapabilityStatus.unavailableHardware,
      );
      rig.location.fix = rig.fix(altitude: 300, accuracy: 5);
      rig.start();
      final r = rig.read(QuantityKind.altitude);
      expect(r.value, 300);
      expect(r.confidenceNote, contains('unknown reference'));
      expect(r.uncertaintyEstimate, greaterThan(100));
      async.elapse(const Duration(minutes: 3));
      expect(rig.read(QuantityKind.altitude).value, isNull);
    }, granted: location);

    rigTest('calibrating to a known altitude', (rig, async) {
      rig.start();
      bool? result;
      void calibrate(double altitude) {
        unawaited(
          rig.controller
              .calibrateToKnownAltitude(altitude)
              .then((r) => result = r),
        );
        async.flushMicrotasks();
      }

      calibrate(100);
      expect(result, isFalse, reason: 'no pressure yet');
      rig.pressure(1000);
      calibrate(5000);
      expect(result, isFalse, reason: 'QNH would be out of range');
      calibrate(double.nan);
      expect(result, isFalse);
      expect(rig.store.saves, isEmpty);

      calibrate(250);
      expect(result, isTrue);
      expect(rig.read(QuantityKind.altitude).value, closeTo(250, 0.01));
      expect(rig.store.saves.single.useAutoQnh, isFalse);
      expect(
        isaAltitude(1000, rig.store.saves.single.qnhPressureHpa),
        closeTo(250, 0.1),
      );
    });
  });

  group('sound', () {
    const microphone = {AppPermission.microphone};

    void listenTo(
      Rig rig,
      FakeAsync async, {
      double hz = 1000,
      double amplitude = 0.1,
    }) {
      rig.bridge.scriptSine(frequencyHz: hz, amplitude: amplitude);
      unawaited(rig.controller.startMicrophone());
      async.elapse(const Duration(seconds: 1));
    }

    rigTest('needs permission', (rig, async) {
      rig.start();
      listenTo(rig, async);
      expect(rig.controller.isMicrophoneActive, isFalse);
      expect(rig.permissions.requests, isEmpty);
      expect(rig.bridge.audioFeed.listenCount, 0);
    });

    rigTest('a 1 kHz sine reads the same in every weighting', (rig, async) {
      rig.start();
      listenTo(rig, async);
      // Amplitude 0.1 is -20 dB, RMS a further -3.01; nominal is 120 dB.
      final sound = rig.controller.acoustic!;
      expect(sound.dbfs, closeTo(-23.01, 0.05));
      expect(sound.splA, closeTo(96.99, 0.1));
      expect(sound.splC, closeTo(96.99, 0.1));
      expect(sound.splZ, closeTo(96.99, 0.05));
      final r = rig.read(QuantityKind.acousticSpl);
      expect(r.value, sound.splA);
      expect(r.secondaryValues.keys, ['dBFS', 'dBA', 'dBC', 'dBZ']);
      expect(r.isClipped, isFalse);
      expect(rig.read(QuantityKind.dominantFrequency).value, closeTo(1000, 2));
    }, granted: microphone);

    rigTest('weighting follows IEC 61672 at 100 Hz', (rig, async) {
      rig.start();
      listenTo(rig, async, hz: 100);
      final sound = rig.controller.acoustic!;
      expect(sound.splA - sound.splZ, closeTo(-19.1, 0.3));
      expect(sound.splC - sound.splZ, closeTo(-0.3, 0.2));
    }, granted: microphone);

    rigTest('nothing is shown until the filters settle', (rig, async) {
      rig.start();
      rig.bridge.scriptSine(frequencyHz: 1000, amplitude: 0.1);
      unawaited(rig.controller.startMicrophone());
      async.elapse(_ms * 100);
      expect(rig.controller.isMicrophoneActive, isTrue);
      expect(rig.controller.acoustic, isNull);
      async.elapse(_ms * 200);
      expect(rig.controller.acoustic, isNotNull);
    }, granted: microphone);

    rigTest('peak hold follows the weighting and resets', (rig, async) {
      rig.start();
      listenTo(rig, async, hz: 100);
      final loudA = rig.controller.acoustic!.splA;
      expect(rig.controller.acoustic!.peakHoldSpl, closeTo(loudA, 0.2));

      // The same feed, 20 dB quieter.
      void quiet() => rig.bridge.audioFeed.add(
        AudioFrame(
          samples: ReplaySensorBridge.sine(
            frequencyHz: 1000,
            amplitude: 0.001,
            sampleRateHz: 48000,
            length: 48000,
          ),
          sampleRateHz: 48000,
          source: 'REPLAY',
          nominalSplAtFullScale: 120,
          timestamp: rig.now,
        ),
      );
      quiet();
      expect(rig.controller.acoustic!.peakHoldSpl, closeTo(loudA, 0.2));

      rig.controller.setWeighting(AcousticWeighting.cWeighted);
      final sound = rig.controller.acoustic!;
      expect(sound.peakHoldSpl, sound.splC);
      expect(rig.read(QuantityKind.acousticSpl).value, sound.splC);

      async.elapse(_ms * 200);
      expect(rig.controller.acoustic!.peakHoldSpl, greaterThan(90));
      quiet();
      rig.controller.resetPeakHold();
      expect(
        rig.controller.acoustic!.peakHoldSpl,
        rig.controller.acoustic!.splC,
      );
    }, granted: microphone);

    rigTest('trim shifts the level and narrows the uncertainty', (rig, async) {
      rig.start();
      listenTo(rig, async);
      final before = rig.read(QuantityKind.acousticSpl);
      expect(before.uncertaintyEstimate, greaterThanOrEqualTo(10));
      expect(before.confidenceNote, contains('Not calibrated'));
      unawaited(
        rig.controller.updateCalibration(
          rig.controller.calibration.copyWith(micTrimDb: -6),
        ),
      );
      final after = rig.read(QuantityKind.acousticSpl);
      expect(after.value, closeTo(before.value! - 6, 1e-9));
      expect(after.uncertaintyEstimate, inInclusiveRange(2, 5));
      async.elapse(const Duration(seconds: 1));
      expect(
        rig.read(QuantityKind.acousticSpl).value,
        closeTo(before.value! - 6, 0.05),
      );
    }, granted: microphone);

    rigTest('full scale is flagged as clipped', (rig, async) {
      rig.start();
      listenTo(rig, async, amplitude: 1);
      expect(rig.controller.acoustic!.dbfs, closeTo(-3.01, 0.05));
      expect(rig.read(QuantityKind.acousticSpl).isClipped, isTrue);
    }, granted: microphone);

    rigTest('a muted microphone gives no level', (rig, async) {
      void hear(double amplitude) {
        rig.bridge.audioFeed.add(
          AudioFrame(
            samples: ReplaySensorBridge.sine(
              frequencyHz: 1000,
              amplitude: amplitude,
              sampleRateHz: 48000,
              length: 24000,
            ),
            sampleRateHz: 48000,
            source: 'REPLAY',
            nominalSplAtFullScale: 120,
            timestamp: rig.now,
          ),
        );
      }

      rig.start();
      unawaited(rig.controller.startMicrophone());
      async.flushMicrotasks();
      hear(0);
      expect(rig.controller.acoustic, isNull);
      expect(rig.controller.isMicrophoneSilent, isFalse);
      hear(0);
      expect(rig.controller.isMicrophoneSilent, isTrue);
      final reading = rig.read(QuantityKind.acousticSpl);
      expect(reading.value, isNull);
      expect(reading.confidenceNote, contains('No sound'));

      hear(0.1);
      hear(0.1);
      expect(rig.controller.isMicrophoneSilent, isFalse);
      expect(rig.controller.acoustic!.splA, closeTo(97, 0.5));

      // A short gap is not a mute.
      hear(0);
      expect(rig.controller.acoustic, isNotNull);
      hear(0);
      expect(rig.controller.acoustic, isNull);
      unawaited(rig.controller.stopMicrophone());
      expect(rig.controller.isMicrophoneSilent, isFalse);
    }, granted: microphone);

    rigTest('losing the microphone turns it off', (rig, async) {
      rig.start();
      listenTo(rig, async);
      rig.bridge.audioFeed.fail(CapabilityStatus.offlineOrUnavailable);
      expect(rig.controller.isMicrophoneActive, isFalse);
      expect(rig.controller.acoustic, isNull);
      expect(
        rig.read(QuantityKind.acousticSpl).status,
        CapabilityStatus.offlineOrUnavailable,
      );
    }, granted: microphone);
  });

  group('light', () {
    void useIos(Rig rig) => rig.bridge.injectFault(
      SensorSource.light,
      CapabilityStatus.restrictedByOs,
    );
    void enable(Rig rig, FakeAsync async, bool on) {
      unawaited(
        rig.controller.updateCalibration(
          rig.controller.calibration.copyWith(enableCameraLuxProxy: on),
        ),
      );
      async.flushMicrotasks();
    }

    rigTest('camera runs only while opted in', (rig, async) {
      useIos(rig);
      rig.start();
      expect(rig.bridge.cameraExposureFeed.activeListeners, 0);
      enable(rig, async, true);
      expect(rig.bridge.cameraExposureFeed.activeListeners, 1);
      // f/1, 1 s, ISO 100 is EV 0 by definition, and 2.5 lx.
      rig.bridge.cameraExposureFeed.add(
        ExposureSample(
          iso: 100,
          exposureSeconds: 1,
          aperture: 1,
          timestamp: rig.now,
        ),
      );
      final r = rig.read(QuantityKind.ambientLight);
      expect(r.value, closeTo(2.5, 1e-9));
      expect(r.provenance, ProvenanceTier.platformProxy);
      enable(rig, async, false);
      expect(rig.bridge.cameraExposureFeed.activeListeners, 0);
      expect(rig.read(QuantityKind.ambientLight).value, isNull);
    }, granted: {AppPermission.camera});

    rigTest('opting in without permission asks for it', (rig, async) {
      useIos(rig);
      rig.start();
      enable(rig, async, true);
      expect(rig.bridge.cameraExposureFeed.listenCount, 0);
      expect(
        rig.read(QuantityKind.ambientLight).status,
        CapabilityStatus.permissionRequired,
      );
      unawaited(rig.controller.requestPermission(AppPermission.camera));
      async.flushMicrotasks();
      expect(rig.bridge.cameraExposureFeed.activeListeners, 1);
    });

    rigTest('a real light sensor is preferred', (rig, async) {
      rig.start();
      enable(rig, async, true);
      rig.bridge.lightFeed.add(LightSample(320, rig.now));
      expect(rig.bridge.cameraExposureFeed.listenCount, 0);
      expect(
        rig.read(QuantityKind.ambientLight).provenance,
        ProvenanceTier.onDeviceHardware,
      );
    }, granted: {AppPermission.camera});
  });

  group('permissions', () {
    rigTest('location starts the environment and retries radio', (rig, async) {
      rig.location.fix = rig.fix();
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        airQuality: 42,
      );
      rig.start();
      unawaited(rig.controller.requestPermission(AppPermission.location));
      async.flushMicrotasks();
      expect(rig.read(QuantityKind.airQuality).value, 42);
      expect(
        rig.read(QuantityKind.pm25).status,
        CapabilityStatus.offlineOrUnavailable,
        reason: 'missing from a partial result',
      );
      expect(rig.bridge.radioFeed.listenCount, 2);
      expect(rig.bridge.radioFeed.activeListeners, 1);
    });

    rigTest('motion permission starts steps and the iOS barometer', (
      rig,
      async,
    ) {
      rig.bridge.pressureFeed.fault = CapabilityStatus.permissionRequired;
      rig.start();
      rig.bridge.pressureFeed.fault = null;
      unawaited(
        rig.controller.requestPermission(AppPermission.activityRecognition),
      );
      async.flushMicrotasks();
      expect(rig.bridge.stepsFeed.activeListeners, 1);
      expect(rig.bridge.pressureFeed.activeListeners, 1);
    });

    rigTest('denial starts nothing; permanent denial outlives a check', (
      rig,
      async,
    ) {
      rig.start();
      rig.permissions.requestOutcome = PermissionOutcome.permanentlyDenied;
      unawaited(rig.controller.requestPermission(AppPermission.location));
      async.flushMicrotasks();
      expect(rig.location.calls, 0);

      void resume(PermissionOutcome checked) {
        rig.permissions.outcomes[AppPermission.location] = checked;
        unawaited(rig.controller.onBackground());
        unawaited(rig.controller.onForeground());
        async.flushMicrotasks();
      }

      resume(PermissionOutcome.denied);
      expect(
        rig.controller.permissionState(AppPermission.location),
        PermissionOutcome.permanentlyDenied,
      );
      resume(PermissionOutcome.granted);
      expect(
        rig.controller.permissionState(AppPermission.location),
        PermissionOutcome.granted,
      );
      expect(rig.location.calls, 1);
    });
  });

  group('environment', () {
    rigTest('failures are explained and old data is marked stale', (
      rig,
      async,
    ) {
      rig.start();
      rig.refresh();
      expect(rig.controller.environmentError, contains('permission'));

      rig.permissions.outcomes[AppPermission.location] =
          PermissionOutcome.granted;
      rig.refresh();
      expect(rig.controller.environmentError, contains('location'));

      rig.location.fix = rig.fix();
      rig.refresh();
      expect(rig.controller.environmentError, contains('connection'));

      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        pm25: 7,
      );
      rig.refresh();
      expect(rig.controller.environmentError, isNull);
      expect(rig.read(QuantityKind.pm25).isStale, isFalse);
      expect(rig.environment.calls.last.force, isTrue);

      rig.environment.snapshot = null;
      rig.refresh();
      expect(rig.read(QuantityKind.pm25).value, 7);
      expect(rig.read(QuantityKind.pm25).isStale, isTrue);
      expect(rig.controller.environmentError, isNotNull);
      expect(rig.controller.isRefreshingEnvironment, isFalse);
    });

    rigTest('simultaneous refreshes share one request', (rig, async) {
      rig.location.fix = rig.fix();
      rig.start();
      rig.environment.gate = Completer();
      final before = rig.location.calls;
      rig
        ..refresh()
        ..refresh();
      expect(rig.location.calls, before + 1);
      rig.environment.gate!.complete();
      async.flushMicrotasks();
    }, granted: {AppPermission.location});
  });

  group('live location', () {
    const location = {AppPermission.location};

    rigTest('outdoor data follows the phone and names its place', (rig, async) {
      rig.location.fix = rig.fix();
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        pm25: 7,
      );
      rig.start();
      expect(rig.environment.calls, hasLength(1));
      expect(rig.controller.environmentLocation!.latitude, 50);

      void moveTo(double latitude) {
        rig.location.fix = rig.fix(latitude: latitude);
        rig.location.fixes.add(rig.location.fix!);
        async.flushMicrotasks();
      }

      async.elapse(const Duration(minutes: 2));
      moveTo(50.004);
      expect(rig.environment.calls, hasLength(1), reason: 'moved 450 m');
      moveTo(50.02);
      expect(rig.environment.calls, hasLength(2), reason: 'moved 2 km');
      expect(rig.controller.environmentLocation!.latitude, 50.02);
      moveTo(50.04);
      expect(rig.environment.calls, hasLength(2), reason: 'too soon');

      async.elapse(const Duration(minutes: 2));
      rig.environment.snapshot = null;
      moveTo(50.06);
      expect(rig.read(QuantityKind.pm25).value, isNull, reason: 'elsewhere');
      expect(rig.controller.environmentLocation, isNull);
    }, granted: location);

    rigTest('outdoor data is renewed after ten minutes', (rig, async) {
      rig.location.fix = rig.fix();
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        pm25: 7,
      );
      rig.start();
      async.elapse(const Duration(minutes: 11));
      rig.location.fixes.add(rig.fix());
      async.flushMicrotasks();
      expect(rig.environment.calls, hasLength(2));
      unawaited(rig.controller.onBackground());
      async.flushMicrotasks();
      expect(rig.location.fixes.hasListener, isFalse);
    }, granted: location);

    rigTest('missing air quality is asked for again after a minute', (
      rig,
      async,
    ) {
      rig.location.fix = rig.fix();
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        temperatureC: 14,
      );
      rig.start();
      void next(Duration wait) {
        async.elapse(wait);
        rig.location.fixes.add(rig.fix());
        async.flushMicrotasks();
      }

      next(const Duration(seconds: 30));
      expect(rig.environment.calls, hasLength(1));
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        temperatureC: 14,
        airQuality: 154,
      );
      next(const Duration(seconds: 40));
      expect(rig.environment.calls, hasLength(2));
      next(const Duration(minutes: 2));
      expect(rig.environment.calls, hasLength(2));
    }, granted: location);

    rigTest('satellite heights are averaged by accuracy', (rig, async) {
      rig.bridge.injectFault(
        SensorSource.pressure,
        CapabilityStatus.unavailableHardware,
      );
      rig.start();
      rig.location.fixes.add(rig.fix(altitude: 200, accuracy: 10, msl: true));
      async.elapse(const Duration(seconds: 5));
      rig.location.fixes.add(rig.fix(altitude: 210, accuracy: 5, msl: true));
      var r = rig.read(QuantityKind.altitude);
      expect(r.value, closeTo(208, 1e-9));
      expect(r.uncertaintyEstimate, 5);
      expect(r.sourceLabel, 'GNSS');
      async.elapse(const Duration(seconds: 20));
      rig.location.fixes.add(rig.fix(altitude: 230, accuracy: 5, msl: true));
      r = rig.read(QuantityKind.altitude);
      expect(r.value, closeTo(230, 1e-9));
    }, granted: location);

    rigTest('declination turns the heading to true north', (rig, async) {
      rig.start();
      void aim({int? accuracy}) {
        rig.accelerate(0, 0, 9.81);
        rig.bridge.magnetometerFeed.add(
          VectorSample(0, 30, -30, rig.now, accuracy: accuracy),
        );
      }

      aim();
      expect(rig.read(QuantityKind.heading).value, closeTo(0, 1e-6));
      rig.location.fixes.add(rig.fix(declination: -2));
      var r = rig.read(QuantityKind.heading);
      expect(r.value, closeTo(358, 1e-6));
      expect(r.secondaryValues['magnetic'], closeTo(0, 1e-6));
      expect(r.confidenceNote, contains('true north'));
      aim(accuracy: 0);
      r = rig.read(QuantityKind.heading);
      expect(r.uncertaintyEstimate, 45);
      expect(r.confidenceNote, contains('figure of eight'));
    }, granted: location);

    rigTest('station readings are credited to the station', (rig, async) {
      rig.location.fix = rig.fix();
      rig.environment.snapshot = EnvironmentalSnapshot(
        fetchedAt: rig.now,
        airQuality: 220,
        localAirQuality: 312,
        localScale: AirQualityScale.india,
        pm25: 140,
        uvIndex: 3,
        station: StationInfo(
          name: 'Test Road',
          provider: 'Board',
          distanceKm: 2.34,
          measuredAt: rig.now,
        ),
        stationKinds: const {
          QuantityKind.airQuality,
          QuantityKind.localAirQuality,
          QuantityKind.pm25,
        },
      );
      rig.start();
      final world = rig.read(QuantityKind.airQuality);
      expect(world.value, 220);
      expect(world.unit, 'US AQI');
      expect(world.confidenceNote, contains('Very unhealthy'));
      final aqi = rig.read(QuantityKind.localAirQuality);
      expect(aqi.unit, 'India AQI');
      expect(aqi.sourceLabel, 'OpenAQ station');
      expect(aqi.confidenceNote, contains('Very poor'));
      expect(aqi.confidenceNote, contains('2.3 km'));
      final uv = rig.read(QuantityKind.uvIndex);
      expect(uv.sourceLabel, 'Open-Meteo');
      expect(uv.confidenceNote, contains('model'));
    }, granted: location);
  });

  group('accelerometer calibration', () {
    void rest(Rig rig, FakeAsync async, double x, double y, double z) {
      for (var i = 0; i < 100; i++) {
        // This sensor has an offset on every axis.
        rig.accelerate(x + 0.2, y - 0.3, z + 0.7);
        async.elapse(_ms * 20);
      }
    }

    rigTest('six positions remove the offset and are saved', (rig, async) {
      rig.start();
      rest(rig, async, 0, 0, 9.80665);
      expect(rig.read(QuantityKind.acceleration).value, greaterThan(10.4));
      expect(rig.read(QuantityKind.acceleration).uncertaintyEstimate, 0.8);

      rig.controller.startMotionCalibration();
      expect(rig.controller.motionCalibration, isEmpty);
      const g = 9.80665;
      rest(rig, async, 0, 0, g);
      expect(rig.controller.motionCalibration, {PhoneSide.screen});
      rest(rig, async, 0, 0, -g);
      rest(rig, async, 0, g, 0);
      rest(rig, async, 0, -g, 0);
      rest(rig, async, g, 0, 0);
      expect(rig.controller.motionCalibration, hasLength(5));
      rest(rig, async, -g, 0, 0);
      expect(rig.controller.motionCalibration, isNull);
      expect(rig.controller.motionCalibrationFailed, isFalse);
      expect(rig.store.saves.single.accelerometer, isNotNull);

      rest(rig, async, 0, 0, g);
      final r = rig.read(QuantityKind.acceleration);
      expect(r.value, closeTo(g, 1e-6));
      expect(r.uncertaintyEstimate, 0.1);
      expect(rig.read(QuantityKind.tilt).value, closeTo(0, 0.01));
    });

    rigTest('says when a calibrated sensor has drifted', (rig, async) {
      rig.store.stored = CalibrationProfile(
        accelerometer: AccelerometerCorrection.fromJson(const [
          0.2,
          -0.3,
          0.7,
          1,
          1,
          1,
        ]),
      );
      expect(rig.store.stored.accelerometer, isNotNull);
      rig.start();
      const g = 9.80665;
      for (var i = 0; i < 5; i++) {
        rest(rig, async, 0, 0, g);
      }
      expect(rig.controller.motionCalibrationDrifted, isFalse);

      // Moving is not drift.
      for (var i = 0; i < 500; i++) {
        rig.accelerate(0, 0, g + (i.isEven ? 3 : 1));
        async.elapse(_ms * 20);
      }
      expect(rig.controller.motionCalibrationDrifted, isFalse);

      for (var i = 0; i < 5; i++) {
        rest(rig, async, 0, 0, g + 0.5);
      }
      expect(rig.controller.motionCalibrationDrifted, isTrue);
      final r = rig.read(QuantityKind.acceleration);
      expect(r.uncertaintyEstimate, 0.8);
      expect(r.confidenceNote, contains('drifted'));
      expect(rig.read(QuantityKind.tilt).uncertaintyEstimate, 4);
    });

    rigTest('cancelling changes nothing', (rig, async) {
      rig.start();
      rig.controller.startMotionCalibration();
      rest(rig, async, 0, 0, 9.8);
      rig.controller.cancelMotionCalibration();
      expect(rig.controller.motionCalibration, isNull);
      expect(rig.store.saves, isEmpty);
    });
  });

  group('settings and export', () {
    rigTest('a failed save keeps the new settings in use', (rig, async) {
      rig.start();
      rig.store.error = StateError('disk full');
      unawaited(
        rig.controller.updateCalibration(
          const CalibrationProfile(micTrimDb: 4),
        ),
      );
      async.flushMicrotasks();
      expect(rig.controller.calibration.micTrimDb, 4);
      rig.store.error = null;
      unawaited(
        rig.controller.updateCalibration(
          const CalibrationProfile(micTrimDb: 5),
        ),
      );
      async.flushMicrotasks();
      expect(rig.store.saves.single.micTrimDb, 5);
    });

    rigTest('reset returns to defaults', (rig, async) {
      rig.store.stored = const CalibrationProfile(
        micTrimDb: 9,
        acknowledgedDisclaimer: true,
      );
      rig.start();
      expect(rig.controller.calibration.micTrimDb, 9);
      unawaited(rig.controller.resetCalibration());
      async.flushMicrotasks();
      expect(rig.controller.calibration.micTrimDb, 0);
      expect(rig.controller.calibration.acknowledgedDisclaimer, isTrue);
    });

    rigTest('export sends the last session and passes errors on', (rig, async) {
      rig.start();
      unawaited(rig.controller.exportLastSession(ExportFormat.csv));
      async.flushMicrotasks();
      expect(rig.exporter.shared, isEmpty);

      rig.controller.startRecording();
      final session = rig.controller.stopRecording();
      unawaited(rig.controller.exportLastSession(ExportFormat.json));
      async.flushMicrotasks();
      expect(rig.exporter.shared.single.session, same(session));

      rig.exporter.error = StateError('no share sheet');
      Object? caught;
      unawaited(
        rig.controller
            .exportLastSession(ExportFormat.csv)
            .catchError((Object e) => caught = e),
      );
      async.flushMicrotasks();
      expect(caught, isStateError);
    });
  });
}
