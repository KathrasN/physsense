import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/ui/screens/compliance_disclaimer_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';

import '../support/fake_telemetry_controller.dart';

/// Opens the screen on top of a page that says 'Home'.
Future<void> push(
  WidgetTester tester,
  FakeTelemetryController c, {
  required bool firstRun,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: const Scaffold(body: Text('Home')),
    ),
  );
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ComplianceDisclaimerScreen(controller: c, firstRun: firstRun),
          ),
        ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('states the limits and the privacy facts', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await push(tester, FakeTelemetryController(), firstRun: false);
    for (final text in [
      'Not a medical device',
      'Not safety equipment',
      'Not for navigation',
      'Not a legal measuring instrument',
      'No accounts, ads or analytics',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.textContaining('never stored or sent'), findsOneWidget);
    expect(find.textContaining('rounded to 2 decimals'), findsOneWidget);
    expect(find.textContaining('until you share them'), findsOneWidget);
  });

  testWidgets('can be left freely when opened from settings', (tester) async {
    final c = FakeTelemetryController();
    await push(tester, c, firstRun: false);
    expect(find.text('I understand'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(c.calls, isEmpty);
  });

  testWidgets('first run can only be left by accepting', (tester) async {
    final c = FakeTelemetryController()
      ..calibration = const CalibrationProfile(micTrimDb: 3);
    await push(tester, c, firstRun: true);
    expect(find.byType(BackButton), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Before you start'), findsOneWidget);
    expect(c.calibration.acknowledgedDisclaimer, isFalse);

    await tester.tap(find.text('I understand'));
    await tester.pumpAndSettle();
    expect(c.calls, ['updateCalibration']);
    expect(c.calibration.acknowledgedDisclaimer, isTrue);
    expect(c.calibration.micTrimDb, 3);
    expect(find.text('Home'), findsOneWidget);
  });

  for (final theme in [buildDarkTheme(), buildLightTheme()]) {
    testWidgets('fits 320x640 at text scale 2 (${theme.brightness.name})', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: ComplianceDisclaimerScreen(
            controller: FakeTelemetryController(),
            firstRun: true,
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('No accounts, ads or analytics'),
        200,
      );
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }
}
