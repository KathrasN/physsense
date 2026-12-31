import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/main.dart';
import 'package:phys_sense/ui/screens/acoustic_lab_screen.dart';
import 'package:phys_sense/ui/screens/calibration_screen.dart';
import 'package:phys_sense/ui/screens/compliance_disclaimer_screen.dart';
import 'package:phys_sense/ui/screens/dashboard_screen.dart';
import 'package:phys_sense/ui/screens/first_setup_screen.dart';
import 'package:phys_sense/ui/screens/hardware_matrix_screen.dart';

import '../support/fake_telemetry_controller.dart';

void main() {
  late FakeTelemetryController c;
  setUp(() => c = FakeTelemetryController());

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(PhysSenseApp(controller: c));
    await tester.pump();
  }

  testWidgets('initialises once and prompts for nothing', (tester) async {
    await start(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(c.calls, ['initialize']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('without an injected controller it runs the live one', (
    tester,
  ) async {
    // No plugins exist here, so every service fails; the app must still open.
    await tester.pumpWidget(const PhysSenseApp());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ComplianceDisclaimerScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waits until ready before showing anything', (tester) async {
    c
      ..isReady = false
      ..calibration = const CalibrationProfile();
    await start(tester);
    expect(find.byType(DashboardScreen), findsNothing);
    expect(find.byType(ComplianceDisclaimerScreen), findsNothing);
    c
      ..isReady = true
      ..emit();
    await tester.pump();
    expect(find.byType(ComplianceDisclaimerScreen), findsOneWidget);
  });

  testWidgets('the first-run notice gives way once acknowledged', (
    tester,
  ) async {
    c.calibration = const CalibrationProfile();
    await start(tester);
    expect(
      tester
          .widget<ComplianceDisclaimerScreen>(
            find.byType(ComplianceDisclaimerScreen),
          )
          .firstRun,
      isTrue,
    );
    expect(find.byType(NavigationBar), findsNothing);
    await c.updateCalibration(
      c.calibration.copyWith(acknowledgedDisclaimer: true),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FirstSetupScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.text('Skip setup'));
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('tabs show their screens', (tester) async {
    await start(tester);
    Finder tab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );
    for (final (label, type) in [
      ('Sound', AcousticLabScreen),
      ('Sensors', HardwareMatrixScreen),
      ('Settings', CalibrationScreen),
      ('Dashboard', DashboardScreen),
    ]) {
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      expect(find.byType(type), findsOneWidget);
    }
    expect(c.calls, ['initialize']);
  });

  testWidgets('dashboard survives a visit to another tab after scrolling', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final k in QuantityKind.values) {
      c.setReading(
        k,
        k.index < 4 ? null : 1,
        '',
        status: k.index < 4
            ? CapabilityStatus.unavailableHardware
            : CapabilityStatus.available,
      );
    }
    await start(tester);
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sensors'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dashboard'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the microphone keeps running between Dashboard and Sound', (
    tester,
  ) async {
    c.isMicrophoneActive = true;
    await start(tester);
    await tester.tap(find.text('Sound').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dashboard'));
    await tester.pumpAndSettle();
    expect(c.calls, isNot(contains('stopMicrophone')));
  });

  testWidgets('changing tab stops the microphone', (tester) async {
    c.isMicrophoneActive = true;
    await start(tester);
    await tester.tap(find.text('Sensors'));
    await tester.pumpAndSettle();
    expect(c.calls, ['initialize', 'stopMicrophone']);
  });

  testWidgets('background stops once, inactive does nothing', (tester) async {
    await start(tester);
    c.calls.clear();
    final binding = tester.binding;

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(c.calls, isEmpty);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(c.calls, ['onBackground']);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(c.calls, ['onBackground']);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(c.calls, ['onBackground']);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(c.calls, ['onBackground', 'onForeground']);
  });

  for (final mode in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('shell fits 320x640 at 2x text, ${mode.name}', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(PhysSenseApp(controller: c, themeMode: mode));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final context = tester.element(find.byType(DashboardScreen));
      expect(
        Theme.of(context).brightness,
        mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      );
      expect(MediaQuery.textScalerOf(context).scale(10), 20);
    });
  }

  testWidgets('Dashboard keeps its place and its open box between tabs', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    c.setReading(
      QuantityKind.barometricPressure,
      null,
      'hPa',
      status: CapabilityStatus.unavailableHardware,
    );
    await start(tester);
    await tester.pumpAndSettle();

    Future<void> leaveAndReturn() async {
      await tester.tap(find.text('Sensors'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    double offset() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    final box = find.textContaining('Not available on this phone');
    await tester.ensureVisible(box);
    await tester.pumpAndSettle();
    final scrolled = offset();
    expect(scrolled, greaterThan(0));
    await leaveAndReturn();
    expect(offset(), scrolled);
    expect(find.byType(ErrorWidget), findsNothing);

    // Opening the box must not overwrite the stored scroll position either.
    await tester.tap(box);
    await tester.pumpAndSettle();
    expect(find.text('Air pressure'), findsOneWidget);
    await leaveAndReturn();
    expect(offset(), scrolled);
    expect(find.text('Air pressure'), findsOneWidget);
  });
}
