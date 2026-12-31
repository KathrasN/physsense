import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/app_platform.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:phys_sense/ui/screens/first_setup_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';

import '../support/fake_telemetry_controller.dart';

void main() {
  const all = {
    SensorSource.accelerometer: CapabilityStatus.available,
    SensorSource.magnetometer: CapabilityStatus.available,
    SensorSource.pressure: CapabilityStatus.available,
    SensorSource.light: CapabilityStatus.unavailableHardware,
    SensorSource.microphone: CapabilityStatus.permissionRequired,
  };

  FakeTelemetryController fake(Map<SensorSource, CapabilityStatus> found) =>
      FakeTelemetryController()
        ..capabilities = found
        ..calibration = const CalibrationProfile(acknowledgedDisclaimer: true);

  Future<void> pump(WidgetTester tester, FakeTelemetryController c) =>
      tester.pumpWidget(
        MaterialApp(
          theme: buildDarkTheme(),
          home: FirstSetupScreen(controller: c),
        ),
      );

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('walks through every step and remembers it is done', (
    tester,
  ) async {
    final c = fake(all)..setReading(QuantityKind.heading, 359.8, '°');
    await pump(tester, c);
    expect(find.textContaining('Not available here: '), findsOne);

    await tap(tester, 'Next');
    await tap(tester, 'Use my location');
    await tap(tester, 'Continue');
    expect(c.calls, ['requestPermission:location']);
    c
      ..isQnhAutomatic = true
      ..effectiveQnhHpa = 1009
      ..emit();
    await tester.pump();
    expect(find.textContaining('1009.00 hPa'), findsOne);

    await tap(tester, 'Next');
    await tap(tester, 'Calibrate accelerometer');
    // Leaving a step stops what it started.
    await tap(tester, 'Next');
    expect(c.motionCalibration, isNull);
    expect(find.textContaining('Heading 0°'), findsOne);

    await tap(tester, 'Next');
    await tap(tester, 'Start microphone');
    await tap(tester, 'Continue');
    expect(c.isMicrophoneActive, isTrue);
    expect(c.calibration.setupDone, isFalse);

    // Back goes one step back, not out of the app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.isMicrophoneActive, isFalse);
    expect(find.text('Step 4 of 5'), findsOne);

    await tap(tester, 'Next');
    await tap(tester, 'Start measuring');
    expect(c.calibration.setupDone, isTrue);
    expect(c.calibration.acknowledgedDisclaimer, isTrue);
  });

  testWidgets('leaves out steps whose sensor is missing', (tester) async {
    await pump(tester, fake(const {}));
    expect(find.text('Step 1 of 2'), findsOne);
    await tap(tester, 'Next');
    expect(find.textContaining('no barometer reading here'), findsOne);
    expect(find.textContaining('sea-level'), findsNothing);
  });

  testWidgets('a browser that asks first gets the motion steps', (
    tester,
  ) async {
    debugIsWebApp = true;
    addTearDown(() => debugIsWebApp = null);
    final c = fake(const {
      SensorSource.accelerometer: CapabilityStatus.permissionRequired,
      SensorSource.compass: CapabilityStatus.permissionRequired,
      SensorSource.pressure: CapabilityStatus.restrictedByOs,
    });
    await pump(tester, c);
    expect(find.text('Step 1 of 2'), findsOne);
    await tap(tester, 'Use motion sensors');
    await tap(tester, 'Continue');
    expect(c.calls, [
      'requestPermission:${AppPermission.activityRecognition.name}',
    ]);
    c
      ..capabilities = const {
        SensorSource.accelerometer: CapabilityStatus.available,
        SensorSource.compass: CapabilityStatus.available,
        SensorSource.pressure: CapabilityStatus.restrictedByOs,
      }
      ..emit();
    await tester.pump();
    expect(find.text('Use motion sensors'), findsNothing);
    expect(find.text('Step 1 of 4'), findsOne);
    await tap(tester, 'Next');
    await tap(tester, 'Next');
    await tap(tester, 'Calibrate accelerometer');
    expect(find.textContaining('vibrates'), findsNothing);
  });

  testWidgets('an iPhone can allow its barometer first', (tester) async {
    await pump(
      tester,
      fake(const {SensorSource.pressure: CapabilityStatus.permissionRequired}),
    );
    expect(find.text('Use barometer and steps'), findsOne);
  });

  testWidgets('every step fits 320x640 at text scale 2', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, fake(all));
    for (var step = 1; step <= 5; step++) {
      expect(find.text('Step $step of 5'), findsOne);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      if (step < 5) await tap(tester, 'Next');
    }
  });
}
