import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:phys_sense/ui/screens/calibration_screen.dart';
import 'package:phys_sense/ui/screens/compliance_disclaimer_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';
import 'package:phys_sense/ui/widgets/web_link.dart';

import '../support/fake_telemetry_controller.dart';

AcousticSnapshot snapshot(double splA, {bool clipped = false, int ms = 0}) =>
    AcousticSnapshot(
      dbfs: -40,
      splA: splA,
      splC: splA + 5,
      splZ: splA + 6,
      peakHoldSpl: splA,
      isClipped: clipped,
      spectrum: SpectrumResult(
        frequenciesHz: Float64List(0),
        magnitudesDbfs: Float64List(0),
        dominantFrequencyHz: null,
      ),
      source: 'MIC',
      timestamp: DateTime.utc(2026).add(Duration(milliseconds: ms)),
    );

Future<void> pump(
  WidgetTester tester,
  FakeTelemetryController c, {
  TargetPlatform platform = TargetPlatform.android,
  ThemeData? theme,
}) => tester.pumpWidget(
  MaterialApp(
    theme: (theme ?? buildDarkTheme()).copyWith(platform: platform),
    home: CalibrationScreen(controller: c),
  ),
);

Finder field(String label) => find.widgetWithText(TextField, label);

String fieldText(WidgetTester tester, String label) =>
    tester.widget<TextField>(field(label)).controller!.text;

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> enter(
  WidgetTester tester,
  String label,
  String text,
  String button,
) async {
  await tester.enterText(field(label), text);
  await tapText(tester, button);
}

void main() {
  test('parseUserNumber', () {
    expect(parseUserNumber(' 12.5 '), 12.5);
    expect(parseUserNumber('-3,5'), -3.5);
    expect(parseUserNumber('+4'), 4);
    expect(parseUserNumber('\u22127'), -7);
    expect(parseUserNumber('1,500'), 1500);
    expect(parseUserNumber('0,125'), 0.125);
    for (final bad in ['', '-', '.', '1.2.3', 'abc', '1e5', 'NaN', '12 dB']) {
      expect(parseUserNumber(bad), isNull, reason: bad);
    }
  });

  group('microphone trim', () {
    testWidgets('numeric entry saves', (tester) async {
      final c = FakeTelemetryController();
      await pump(tester, c);
      await enter(tester, 'Trim', '-3,5', 'Set trim');
      expect(c.calibration.micTrimDb, -3.5);
      expect(c.calibration.acknowledgedDisclaimer, isTrue);
      expect(tester.widget<Slider>(find.byType(Slider)).value, -3.5);
    });

    testWidgets('rejects text and values outside -40 to 40', (tester) async {
      final c = FakeTelemetryController();
      await pump(tester, c);
      await enter(tester, 'Trim', 'loud', 'Set trim');
      expect(find.textContaining('Enter a number'), findsOneWidget);
      await enter(tester, 'Trim', '40.1', 'Set trim');
      expect(find.text('Enter a value from -40 to +40 dB'), findsOneWidget);
      expect(c.calls, isEmpty);
      await enter(tester, 'Trim', '40', 'Set trim');
      expect(c.calibration.micTrimDb, 40);
      expect(find.text('Enter a value from -40 to +40 dB'), findsNothing);
    });

    testWidgets('slider saves once, on release', (tester) async {
      final c = FakeTelemetryController();
      await pump(tester, c);
      await tester.drag(find.byType(Slider), const Offset(100, 0));
      await tester.pumpAndSettle();
      expect(c.calls, ['updateCalibration']);
      expect(c.calibration.micTrimDb, greaterThan(0));
    });

    testWidgets('typing survives notifications', (tester) async {
      final c = FakeTelemetryController();
      await pump(tester, c);
      await tester.enterText(field('Trim'), '1');
      await c.updateCalibration(c.calibration.copyWith(micTrimDb: 9));
      await tester.pump();
      expect(fieldText(tester, 'Trim'), '1');
    });
  });

  group('reference meter', () {
    FakeTelemetryController running(AcousticSnapshot s, {double trim = 0}) =>
        FakeTelemetryController()
          ..isMicrophoneActive = true
          ..calibration = CalibrationProfile(micTrimDb: trim)
          ..acoustic = s;

    testWidgets('entry shows only while the microphone runs', (tester) async {
      final c = FakeTelemetryController();
      await pump(tester, c);
      expect(field('Its reading'), findsNothing);
      await tapText(tester, 'Start microphone');
      await tapText(tester, 'Continue');
      expect(c.calls, ['requestPermission:microphone', 'startMicrophone']);
      expect(field('Its reading'), findsOneWidget);
      await tapText(tester, 'Stop microphone');
      expect(field('Its reading'), findsNothing);
    });

    testWidgets('computes the trim on top of the present one', (tester) async {
      // Shown 60 dB with +2 dB trim; the meter says 65, so 7 dB is needed.
      final c = running(snapshot(60), trim: 2);
      await pump(tester, c);
      await enter(tester, 'Its reading', '65', 'Match');
      expect(c.calibration.micTrimDb, 7);
      expect(c.calibration.micReference, MicReference.phoneOrWatch);
      expect(find.textContaining('good to about ±5 dB'), findsOneWidget);
      await tapText(tester, 'Sound level meter (±3 dB)');
      await enter(tester, 'Its reading', '65', 'Match');
      expect(c.calibration.micReference, MicReference.meter);
      expect(find.textContaining('good to about ±3 dB'), findsOneWidget);
    });

    testWidgets('phones and watches are compared in dBA', (tester) async {
      final c = FakeTelemetryController()
        ..weighting = AcousticWeighting.cWeighted;
      await pump(tester, c);
      await tapText(tester, 'Start microphone');
      await tapText(tester, 'Continue');
      expect(c.weighting, AcousticWeighting.aWeighted);
    });

    testWidgets('uses the energy average of three seconds', (tester) async {
      final c = running(snapshot(100));
      await pump(tester, c);
      for (final (ms, level) in [(5000, 60.0), (6000, 80.0)]) {
        c.acoustic = snapshot(level, ms: ms);
        c.emit();
      }
      await tester.pump();
      // 100 dB is too old; the mean of 10^6 and 10^8 is 77.03 dB.
      expect(find.textContaining('This device reads 77.0 dBA'), findsOneWidget);
      await enter(tester, 'Its reading', '70', 'Match');
      expect(c.calibration.micTrimDb, -7);
    });

    testWidgets('refuses bad readings', (tester) async {
      final c = running(snapshot(60));
      await pump(tester, c);
      await enter(tester, 'Its reading', '', 'Match');
      expect(find.textContaining('Enter a number'), findsOneWidget);
      await enter(tester, 'Its reading', '200', 'Match');
      expect(find.textContaining('from 20 to 130 dB'), findsOneWidget);
      await enter(tester, 'Its reading', '110', 'Match');
      expect(find.textContaining('out of range'), findsOneWidget);
      expect(c.calls, isEmpty);
    });

    testWidgets('refuses while clipping', (tester) async {
      final c = running(snapshot(100, clipped: true));
      await pump(tester, c);
      await enter(tester, 'Its reading', '105', 'Match');
      expect(find.textContaining('too loud'), findsOneWidget);
      expect(c.calls, isEmpty);
    });

    testWidgets('stops a microphone it started on dispose', (tester) async {
      final c = FakeTelemetryController();
      await pump(tester, c);
      await tapText(tester, 'Start microphone');
      await tapText(tester, 'Continue');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(c.isMicrophoneActive, isFalse);
    });
  });

  group('QNH', () {
    testWidgets('switching to manual starts from the value in use', (
      tester,
    ) async {
      final c = FakeTelemetryController()
        ..isQnhAutomatic = true
        ..effectiveQnhHpa = 1021.5;
      await pump(tester, c);
      expect(find.text('In use: 1021.50 hPa, from Open-Meteo'), findsOneWidget);
      expect(field('Sea-level pressure'), findsNothing);
      await tapText(tester, 'Automatic');
      expect(c.calibration.useAutoQnh, isFalse);
      expect(c.calibration.qnhPressureHpa, 1021.5);
      expect(field('Sea-level pressure'), findsOneWidget);
      await tapText(tester, 'Automatic');
      expect(c.calibration.useAutoQnh, isTrue);
    });

    testWidgets('validates hPa against the profile limits', (tester) async {
      final c = FakeTelemetryController()
        ..calibration = const CalibrationProfile(useAutoQnh: false);
      await pump(tester, c);
      for (final bad in ['869.9', '1085.1', '29.92']) {
        await enter(tester, 'Sea-level pressure', bad, 'Set pressure');
        expect(
          find.text('Enter a pressure from 870 to 1085 hPa'),
          findsOneWidget,
        );
      }
      expect(c.calls, isEmpty);
      await enter(tester, 'Sea-level pressure', '998.4', 'Set pressure');
      expect(c.calibration.qnhPressureHpa, 998.4);
    });

    testWidgets('accepts inHg in imperial', (tester) async {
      final c = FakeTelemetryController()
        ..calibration = const CalibrationProfile(
          useAutoQnh: false,
          unitSystem: UnitSystem.imperial,
        );
      await pump(tester, c);
      expect(fieldText(tester, 'Sea-level pressure'), '29.92');
      await enter(tester, 'Sea-level pressure', '1013', 'Set pressure');
      // 870 hPa is 25.691 inHg and 1085 hPa is 32.040 inHg.
      expect(
        find.text('Enter a pressure from 25.70 to 32.04 inHg'),
        findsOneWidget,
      );
      expect(c.calls, isEmpty);
      await enter(tester, 'Sea-level pressure', '30.00', 'Set pressure');
      // 1 inHg is 33.86389 hPa.
      expect(c.calibration.qnhPressureHpa, closeTo(1015.917, 0.001));
    });
  });

  testWidgets('changes units, including a half-typed pressure field', (
    tester,
  ) async {
    final c = FakeTelemetryController()
      ..calibration = const CalibrationProfile(useAutoQnh: false);
    await pump(tester, c);
    await tester.enterText(field('Sea-level pressure'), '10');
    await tapText(tester, 'Imperial');
    expect(c.calibration.unitSystem, UnitSystem.imperial);
    expect(fieldText(tester, 'Sea-level pressure'), '29.92');
  });

  testWidgets('camera estimate is iOS only and asks first', (tester) async {
    const title = 'Estimate light with the camera';
    final c = FakeTelemetryController();
    await pump(tester, c);
    expect(find.text(title), findsNothing);

    await pump(tester, c, platform: TargetPlatform.iOS);
    await tester.pumpAndSettle();
    await tapText(tester, title);
    expect(c.calls, isEmpty);
    c.nextPermissionOutcome = PermissionOutcome.denied;
    await tapText(tester, 'Continue');
    expect(c.calls, ['requestPermission:camera']);
    expect(c.calibration.enableCameraLuxProxy, isFalse);

    c.calls.clear();
    c.nextPermissionOutcome = PermissionOutcome.granted;
    await tapText(tester, title);
    await tapText(tester, 'Continue');
    expect(c.calls, ['requestPermission:camera', 'updateCalibration']);
    expect(c.calibration.enableCameraLuxProxy, isTrue);
    await tapText(tester, title);
    expect(c.calibration.enableCameraLuxProxy, isFalse);
  });

  testWidgets('reset needs confirmation and clears drafts', (tester) async {
    final c = FakeTelemetryController()
      ..calibration = const CalibrationProfile(micTrimDb: 5);
    await pump(tester, c);
    await tester.enterText(field('Trim'), '12');
    await tester.pumpAndSettle();
    await tapText(tester, 'Reset all settings');
    await tapText(tester, 'Cancel');
    expect(c.calls, isEmpty);
    await tapText(tester, 'Reset all settings');
    await tapText(tester, 'Reset');
    expect(c.calls, ['resetCalibration']);
    expect(fieldText(tester, 'Trim'), '0.0');
  });

  testWidgets('links to the disclaimer and credits Open-Meteo', (tester) async {
    await pump(tester, FakeTelemetryController());
    expect(find.textContaining('Open-Meteo.com'), findsOneWidget);
    await tapText(tester, 'Limits and privacy');
    expect(find.byType(ComplianceDisclaimerScreen), findsOneWidget);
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
      final c = FakeTelemetryController()
        ..isMicrophoneActive = true
        ..acoustic = snapshot(60)
        ..calibration = const CalibrationProfile(useAutoQnh: false);
      await pump(tester, c, platform: TargetPlatform.iOS, theme: theme);
      await enter(tester, 'Trim', '99', 'Set trim');
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  testWidgets('accelerometer calibration shows its progress and can stop', (
    tester,
  ) async {
    final c = FakeTelemetryController();
    await pump(tester, c);
    await tapText(tester, 'Calibrate accelerometer');
    expect(c.calls, contains('startMotionCalibration'));
    expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(6));

    c
      ..motionCalibration = {PhoneSide.screen}
      ..emit();
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tapText(tester, 'Cancel');
    expect(c.motionCalibration, isNull);

    c
      ..motionCalibrationFailed = true
      ..emit();
    await tester.pump();
    expect(find.textContaining('did not work'), findsOneWidget);
  });

  testWidgets('leaving stops a running accelerometer calibration', (
    tester,
  ) async {
    final c = FakeTelemetryController()..motionCalibration = {};
    await pump(tester, c);
    await tester.pumpWidget(const SizedBox());
    expect(c.calls, contains('cancelMotionCalibration'));
  });

  testWidgets('privacy policy link needs a server', (tester) async {
    Future<void> show(Uri? server) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PrivacyPolicyLink(server: server)),
      ),
    );
    await show(null);
    expect(find.text('Privacy policy'), findsNothing);
    await show(Uri.https('stations.test'));
    expect(find.text('Privacy policy'), findsOneWidget);
  });
}
