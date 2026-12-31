import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:phys_sense/ui/screens/acoustic_lab_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';
import 'package:phys_sense/ui/widgets/spectrum_chart.dart';

import '../support/fake_telemetry_controller.dart';

AcousticSnapshot snapshot({
  bool clipped = false,
  double? peakHz = 440,
  int second = 0,
}) => AcousticSnapshot(
  dbfs: -41.5,
  splA: 62.3,
  splC: 65.1,
  splZ: 66.7,
  peakHoldSpl: 78.9,
  isClipped: clipped,
  spectrum: SpectrumResult(
    frequenciesHz: Float64List.fromList([100, 440, 5000]),
    magnitudesDbfs: Float64List.fromList([-80, -45, -90]),
    dominantFrequencyHz: peakHz,
  ),
  source: 'UNPROCESSED',
  timestamp: DateTime.utc(2026, 1, 1, 0, 0, second),
);

Future<void> pump(WidgetTester tester, FakeTelemetryController c) =>
    tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: AcousticLabScreen(controller: c),
      ),
    );

FakeTelemetryController running({bool clipped = false}) =>
    FakeTelemetryController()
      ..isMicrophoneActive = true
      ..acoustic = snapshot(clipped: clipped);

void main() {
  testWidgets('asks through the disclosure before starting', (tester) async {
    final c = FakeTelemetryController();
    await pump(tester, c);
    await tester.tap(find.text('Start microphone'));
    await tester.pumpAndSettle();
    expect(find.text('Use the microphone?'), findsOneWidget);
    expect(c.calls, isEmpty);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:microphone', 'startMicrophone']);
    expect(find.text('Stop microphone'), findsOneWidget);

    await tester.tap(find.text('Stop microphone'));
    await tester.pumpAndSettle();
    expect(c.calls.last, 'stopMicrophone');
    expect(find.text('Start microphone'), findsOneWidget);
  });

  testWidgets('says when no sound reaches the app', (tester) async {
    final c = FakeTelemetryController()
      ..isMicrophoneActive = true
      ..isMicrophoneSilent = true;
    await pump(tester, c);
    expect(find.textContaining('No sound is reaching the app'), findsOneWidget);
    expect(find.text('Stop microphone'), findsOneWidget);
  });

  testWidgets('does not start when permission is denied', (tester) async {
    final c = FakeTelemetryController()
      ..nextPermissionOutcome = PermissionOutcome.denied;
    await pump(tester, c);
    await tester.tap(find.text('Start microphone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, isNot(contains('startMicrophone')));
    expect(find.text('Start microphone'), findsOneWidget);
  });

  testWidgets('shows level, peak, dBFS, frequency, source and spectrum', (
    tester,
  ) async {
    final c = running();
    await pump(tester, c);
    expect(find.text('62.3'), findsOneWidget);
    expect(find.text('dBA'), findsOneWidget);
    expect(find.text('78.9 dBA'), findsOneWidget);
    expect(find.text('-41.5 dBFS'), findsOneWidget);
    expect(find.text('440 Hz'), findsOneWidget);
    expect(find.text('Unprocessed'), findsOneWidget);
    expect(
      tester.widget<SpectrumChart>(find.byType(SpectrumChart)).spectrum,
      same(c.acoustic!.spectrum),
    );

    c.acoustic = snapshot(peakHz: null);
    c.emit();
    await tester.pump();
    expect(find.text('No clear peak'), findsOneWidget);
  });

  testWidgets('a stale snapshot is not shown while the microphone is off', (
    tester,
  ) async {
    await pump(tester, running()..isMicrophoneActive = false);
    expect(find.text('62.3'), findsNothing);
    expect(
      tester.widget<SpectrumChart>(find.byType(SpectrumChart)).spectrum,
      isNull,
    );
  });

  testWidgets('weighting selector changes the level shown', (tester) async {
    final c = running();
    await pump(tester, c);
    await tester.tap(find.text('C'));
    await tester.pumpAndSettle();
    expect(c.weighting, AcousticWeighting.cWeighted);
    expect(find.text('65.1'), findsOneWidget);
    expect(find.text('dBC'), findsOneWidget);
    await tester.tap(find.text('Z'));
    await tester.pumpAndSettle();
    expect(find.text('66.7'), findsOneWidget);
  });

  testWidgets('resets the peak', (tester) async {
    final c = running();
    await pump(tester, c);
    await tester.ensureVisible(find.text('Reset peak'));
    await tester.tap(find.text('Reset peak'));
    expect(c.calls, ['resetPeakHold']);
  });

  testWidgets('clipping alert holds for a moment, then clears', (tester) async {
    final c = running();
    await pump(tester, c);
    expect(find.text('Too loud for this microphone'), findsNothing);

    c.acoustic = snapshot(clipped: true, second: 1);
    c.emit();
    await tester.pump();
    expect(find.text('Too loud for this microphone'), findsOneWidget);
    expect(find.textContaining('true level is higher'), findsOneWidget);
    expect(find.textContaining('differs by phone'), findsOneWidget);

    c.acoustic = snapshot(second: 2);
    c.emit();
    await tester.pump();
    expect(find.text('Too loud for this microphone'), findsOneWidget);

    c.acoustic = snapshot(second: 10);
    c.emit();
    await tester.pump();
    expect(find.text('Too loud for this microphone'), findsNothing);
  });

  testWidgets('uncalibrated notice depends on the trim', (tester) async {
    final c = running();
    await pump(tester, c);
    expect(find.text('Uncalibrated microphone'), findsOneWidget);
    await c.updateCalibration(c.calibration.copyWith(micTrimDb: 2));
    await tester.pump();
    expect(find.text('Uncalibrated microphone'), findsNothing);
  });

  testWidgets('says so when the microphone fails while running', (
    tester,
  ) async {
    final c = running();
    await pump(tester, c);
    final message = find.textContaining('The microphone is not running');
    expect(message, findsNothing);
    c
      ..isMicrophoneActive = false
      ..capabilities = {
        SensorSource.microphone: CapabilityStatus.offlineOrUnavailable,
      }
      ..emit();
    await tester.pump();
    expect(message, findsOneWidget);
    expect(find.text('Start microphone'), findsOneWidget);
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
          home: AcousticLabScreen(controller: running(clipped: true)),
        ),
      );
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }
}
