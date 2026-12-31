import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/app_platform.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:phys_sense/ui/permission_flow.dart';
import 'package:phys_sense/ui/screens/calibration_screen.dart';
import 'package:phys_sense/ui/screens/dashboard_screen.dart';
import 'package:phys_sense/ui/screens/hardware_matrix_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';
import 'package:phys_sense/ui/widgets/web_link.dart';

import '../support/fake_telemetry_controller.dart';

/// Wording and actions that only the web version has.
void main() {
  setUp(() => debugIsWebApp = true);
  tearDown(() => debugIsWebApp = null);

  Future<void> pump(WidgetTester tester, Widget home) {
    tester.view
      ..physicalSize = const Size(390, 6000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme().copyWith(platform: TargetPlatform.iOS),
        home: home,
      ),
    );
  }

  testWidgets('says what a browser cannot read', (tester) async {
    final c = FakeTelemetryController()
      ..setReading(
        QuantityKind.barometricPressure,
        null,
        'hPa',
        status: CapabilityStatus.restrictedByOs,
      );
    await pump(tester, DashboardScreen(controller: c));
    await tester.tap(find.textContaining('Not available in this browser'));
    await tester.pumpAndSettle();
    expect(find.text('Not available in a browser'), findsOneWidget);
  });

  testWidgets('one button asks for all motion', (tester) async {
    final c = FakeTelemetryController()
      ..setReading(
        QuantityKind.acceleration,
        null,
        'm/s²',
        status: CapabilityStatus.permissionRequired,
      )
      ..setReading(
        QuantityKind.tilt,
        null,
        '°',
        status: CapabilityStatus.permissionRequired,
      );
    await pump(tester, DashboardScreen(controller: c));
    expect(find.text('Allow access'), findsNothing);
    await tester.tap(find.text('Use motion sensors'));
    await tester.pumpAndSettle();
    expect(find.text('Use motion sensors?'), findsOneWidget);
  });

  testWidgets('a refusal does not offer settings it cannot open', (
    tester,
  ) async {
    final c = FakeTelemetryController()
      ..permissions[AppPermission.microphone] =
          PermissionOutcome.permanentlyDenied;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              ensurePermission(context, c, AppPermission.microphone),
          child: const Text('go'),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reload the page'), findsOneWidget);
    expect(find.text('Open settings'), findsNothing);
  });

  testWidgets('a motion refusal uses the same words as the button', (
    tester,
  ) async {
    final c = FakeTelemetryController()
      ..permissions[AppPermission.activityRecognition] =
          PermissionOutcome.permanentlyDenied;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              ensurePermission(context, c, AppPermission.activityRecognition),
          child: const Text('go'),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Motion sensor access is off'), findsOneWidget);
  });

  testWidgets('sensor list has the compass and browser reasons', (
    tester,
  ) async {
    final c = FakeTelemetryController()
      ..capabilities = {
        SensorSource.light: CapabilityStatus.restrictedByOs,
        SensorSource.compass: CapabilityStatus.available,
      };
    await pump(tester, HardwareMatrixScreen(controller: c));
    expect(find.text('Compass'), findsOneWidget);
    expect(find.text('Browsers do not let web pages read it.'), findsOneWidget);
  });

  testWidgets('settings point to the Android app, without camera light', (
    tester,
  ) async {
    await pump(
      tester,
      CalibrationScreen(controller: FakeTelemetryController()),
    );
    expect(find.text('Android app'), findsOneWidget);
    expect(find.text('Light'), findsNothing);
  });

  testWidgets('has a privacy policy without a server', (tester) async {
    await pump(tester, Scaffold(body: PrivacyPolicyLink()));
    expect(find.text('Privacy policy'), findsOneWidget);
  });
}
