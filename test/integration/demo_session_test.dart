import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/controller/live_telemetry_controller.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/replay_sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';

import '../support/fake_services.dart';

void main() {
  test('a minute of demo data fills every quantity and exports', () {
    fakeAsync((async) {
      final start = DateTime.utc(2026, 6, 1, 12);
      DateTime now() => start.add(async.elapsed);
      final bridge = ReplaySensorBridge.demo(clock: now);
      final exporter = FakeExportService();
      final controller = LiveTelemetryController(
        bridge: bridge,
        permissionService: FakePermissionService(AppPermission.values.toSet()),
        locationService: FakeLocationService(
          LocationFix(
            latitude: 50,
            longitude: 8,
            altitudeM: 120,
            verticalAccuracyM: 8,
            altitudeIsMsl: true,
            timestamp: start,
          ),
        ),
        environmentClient: FakeEnvironmentClient(
          EnvironmentalSnapshot(
            fetchedAt: start,
            airQuality: 40,
            localAirQuality: 25,
            localScale: AirQualityScale.european,
            pm25: 8,
            pm10: 15,
            uvIndex: 5,
            temperatureC: 21,
            relativeHumidity: 55,
            surfacePressureHpa: 1008,
            pressureMslHpa: 1022,
          ),
        ),
        calibrationStore: FakeCalibrationStore(),
        exportService: exporter,
        clock: now,
      );
      var notifications = 0;
      controller.addListener(() => notifications++);

      unawaited(controller.initialize());
      async.flushMicrotasks();
      unawaited(controller.startMicrophone());
      async.flushMicrotasks();
      controller.startRecording();
      async.elapse(const Duration(minutes: 1));

      for (final kind in QuantityKind.values) {
        final r = controller.readingFor(kind);
        expect(r.status, CapabilityStatus.available, reason: kind.name);
        expect(r.hasValue, isTrue, reason: kind.name);
        expect(controller.historyFor(kind).length, lessThanOrEqualTo(600));
      }
      expect(
        controller.readingFor(QuantityKind.dominantFrequency).value,
        closeTo(440, 2),
      );
      expect(
        controller.readingFor(QuantityKind.stepCadence).value,
        closeTo(100, 2),
      );
      expect(notifications, inInclusiveRange(1100, 1205));

      unawaited(controller.onBackground());
      async.flushMicrotasks();
      expect(bridge.feeds.every((f) => f.activeListeners == 0), isTrue);
      expect(async.pendingTimers, isEmpty);

      final session = controller.lastSession!;
      final recorded = session.samples.map((s) => s.kind).toSet();
      expect(recorded, QuantityKind.values.toSet());
      // At most 5 Hz for each of 23 quantities.
      expect(session.sampleCount, lessThan(23 * 302));
      expect(session.droppedSamples, 0);

      unawaited(controller.exportLastSession(ExportFormat.csv));
      async.flushMicrotasks();
      final lines = exporter.shared.single.session.toCsv().split('\r\n');
      expect(lines, hasLength(session.sampleCount + 2));
      controller.dispose();
    });
  });
}
