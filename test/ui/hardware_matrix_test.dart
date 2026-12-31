import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:phys_sense/ui/screens/hardware_matrix_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';

import '../support/fake_telemetry_controller.dart';

const names = {
  SensorSource.pressure: 'Barometer',
  SensorSource.accelerometer: 'Accelerometer',
  SensorSource.gyroscope: 'Gyroscope',
  SensorSource.magnetometer: 'Magnetometer',
  SensorSource.light: 'Light sensor',
  SensorSource.cameraExposure: 'Camera exposure',
  SensorSource.steps: 'Step counter',
  SensorSource.thermal: 'Heat state',
  SensorSource.battery: 'Battery sensor',
  SensorSource.wifi: 'Wi-Fi radio',
  SensorSource.cellular: 'Mobile radio',
  SensorSource.microphone: 'Microphone',
};

Future<void> pump(
  WidgetTester tester,
  FakeTelemetryController c, {
  Size size = const Size(400, 6000),
  ThemeData? theme,
}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      theme: theme ?? buildDarkTheme(),
      home: HardwareMatrixScreen(controller: c),
    ),
  );
}

Finder inCard(String name, Finder matching) => find.descendant(
  of: find.ancestor(of: find.text(name), matching: find.byType(Card)),
  matching: matching,
);

FakeTelemetryController allWith(CapabilityStatus status) =>
    FakeTelemetryController()
      ..capabilities = {for (final s in SensorSource.values) s: status};

void main() {
  testWidgets('lists every source', (tester) async {
    expect({
      ...names.keys,
      SensorSource.compass,
    }, unorderedEquals(SensorSource.values));
    await pump(tester, allWith(CapabilityStatus.available));
    for (final name in names.values) {
      expect(
        inCard(name, find.text('Available')),
        findsOneWidget,
        reason: name,
      );
    }
  });

  testWidgets('each status has its own words and icon', (tester) async {
    final c = FakeTelemetryController()
      ..capabilities = {
        SensorSource.accelerometer: CapabilityStatus.available,
        SensorSource.pressure: CapabilityStatus.unavailableHardware,
        SensorSource.microphone: CapabilityStatus.permissionRequired,
        SensorSource.battery: CapabilityStatus.restrictedByOs,
        SensorSource.wifi: CapabilityStatus.offlineOrUnavailable,
      };
    await pump(tester, c);
    final icons = <IconData?>{};
    for (final (name, status) in [
      ('Accelerometer', 'Available'),
      ('Barometer', 'Not on this device'),
      ('Microphone', 'Permission needed'),
      ('Battery sensor', 'Not allowed by the system'),
      ('Wi-Fi radio', 'No data right now'),
      ('Gyroscope', 'Not reported by this phone'),
    ]) {
      expect(inCard(name, find.text(status)), findsOneWidget, reason: name);
      final icon = tester.widgetList<Icon>(inCard(name, find.byType(Icon)));
      icons.add(icon.last.icon);
    }
    expect(icons, hasLength(6));
    expect(
      inCard('Barometer', find.textContaining('Many budget phones')),
      findsOneWidget,
    );
    expect(
      inCard('Accelerometer', find.textContaining('may be a fault')),
      findsNothing,
    );
  });

  testWidgets('grants permission after the disclosure', (tester) async {
    final c = FakeTelemetryController()
      ..capabilities = {
        SensorSource.steps: CapabilityStatus.permissionRequired,
      };
    await pump(tester, c);
    await tester.tap(inCard('Step counter', find.text('Allow')));
    await tester.pumpAndSettle();
    expect(c.calls, isEmpty);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:activityRecognition']);
  });

  testWidgets('the barometer asks for motion permission', (tester) async {
    final c = FakeTelemetryController()
      ..capabilities = {
        SensorSource.pressure: CapabilityStatus.permissionRequired,
      };
    await pump(tester, c);
    await tester.tap(inCard('Barometer', find.text('Allow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:activityRecognition']);
  });

  testWidgets('follows capability changes', (tester) async {
    final c = allWith(CapabilityStatus.permissionRequired);
    await pump(tester, c);
    // Changed in place, as a controller may do.
    c.capabilities[SensorSource.microphone] = CapabilityStatus.available;
    c.emit();
    await tester.pump();
    expect(inCard('Microphone', find.text('Available')), findsOneWidget);
    expect(inCard('Microphone', find.text('Allow')), findsNothing);
  });

  testWidgets('says it is checking until ready', (tester) async {
    await pump(tester, FakeTelemetryController()..isReady = false);
    expect(find.text('Checking'), findsNWidgets(names.length));
  });

  testWidgets('explains the online quantities and asks for location', (
    tester,
  ) async {
    final c = FakeTelemetryController();
    await pump(tester, c);
    expect(
      find.textContaining('Phones have no sensor for these'),
      findsOneWidget,
    );
    for (final title in [
      'Air quality (international)',
      'Air quality (local)',
      'Fine particles (PM2.5)',
      'Coarse particles (PM10)',
      'UV index',
      'Outdoor temperature',
      'Outdoor humidity',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('Allow location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.permissions[AppPermission.location], PermissionOutcome.granted);
    expect(find.text('Location allowed'), findsOneWidget);
  });

  for (final theme in [buildDarkTheme(), buildLightTheme()]) {
    testWidgets('fits 320 px at text scale 2 (${theme.brightness.name})', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final c = allWith(CapabilityStatus.permissionRequired);
      // Tall, so that the lazy list lays out every card.
      await pump(tester, c, size: const Size(320, 20000), theme: theme);
      expect(tester.takeException(), isNull);
      expect(find.text('Allow location'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await pump(tester, c, size: const Size(320, 640), theme: theme);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }
}
