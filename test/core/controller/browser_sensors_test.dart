import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/controller/live_telemetry_controller.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/replay_sensor_bridge.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';

import '../../support/fake_services.dart';

/// The controller with what a browser offers.
void main() {
  const motion = [
    SensorSource.accelerometer,
    SensorSource.gyroscope,
    SensorSource.compass,
  ];

  void run(
    void Function(
      FakeAsync async,
      LiveTelemetryController controller,
      ReplaySensorBridge bridge,
    )
    body,
  ) => fakeAsync((async) {
    final start = DateTime.utc(2026);
    DateTime now() => start.add(async.elapsed);
    final bridge = ReplaySensorBridge(
      clock: now,
      capabilities: {
        for (final s in SensorSource.values)
          s: motion.contains(s)
              ? CapabilityStatus.available
              : CapabilityStatus.restrictedByOs,
      },
    );
    bridge.accelerometerFeed.script = () => bridge.every(
      const Duration(milliseconds: 20),
      (_, t) => VectorSample(0, 0, 9.8, t),
    );
    bridge.compassFeed.script = () => bridge.every(
      const Duration(milliseconds: 20),
      (i, t) => CompassSample(i.isEven ? 359 : 3, t, accuracyDeg: 20),
    );
    final controller = LiveTelemetryController(
      bridge: bridge,
      permissionService: FakePermissionService({}),
      locationService: FakeLocationService(null),
      environmentClient: FakeEnvironmentClient(null),
      calibrationStore: FakeCalibrationStore(),
      exportService: FakeExportService(),
      clock: now,
    );
    body(async, controller, bridge);
    controller.dispose();
    async.flushMicrotasks();
  });

  test('the compass gives a smooth heading without a magnetic field', () {
    run((async, controller, bridge) {
      controller.initialize();
      async.elapse(const Duration(seconds: 2));
      final heading = controller.readingFor(QuantityKind.heading);
      final fromNorth = (heading.value! + 180) % 360 - 180;
      expect(fromNorth, inInclusiveRange(-1, 3));
      expect(heading.uncertaintyEstimate, 20);
      expect(
        controller.readingFor(QuantityKind.magnetometer).status,
        CapabilityStatus.restrictedByOs,
      );
    });
  });

  test('one permission starts every motion sensor', () {
    run((async, controller, bridge) {
      for (final source in motion) {
        bridge.injectFault(source, CapabilityStatus.permissionRequired);
      }
      controller.initialize();
      async.elapse(const Duration(seconds: 1));
      expect(
        controller.readingFor(QuantityKind.tilt).status,
        CapabilityStatus.permissionRequired,
      );
      expect(
        controller.readingFor(QuantityKind.heading).status,
        CapabilityStatus.permissionRequired,
      );
      for (final feed in bridge.feeds) {
        feed.fault = null;
      }
      bridge.reportedCapabilities = {
        ...bridge.reportedCapabilities,
        for (final source in motion) source: CapabilityStatus.available,
      };
      controller.requestPermission(AppPermission.activityRecognition);
      async.elapse(const Duration(seconds: 1));
      expect(controller.readingFor(QuantityKind.tilt).value, isNotNull);
      expect(controller.readingFor(QuantityKind.heading).value, isNotNull);
    });
  });
}
