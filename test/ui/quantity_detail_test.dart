import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/ui/quantity_presentation.dart';
import 'package:phys_sense/ui/screens/quantity_detail_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';
import 'package:phys_sense/ui/widgets/provenance_badge.dart';
import 'package:phys_sense/ui/widgets/sparkline.dart';

import '../support/fake_telemetry_controller.dart';

Future<void> pump(
  WidgetTester tester,
  FakeTelemetryController c,
  QuantityKind kind, {
  ThemeData? theme,
}) => tester.pumpWidget(
  MaterialApp(
    theme: theme ?? buildDarkTheme(),
    home: QuantityDetailScreen(controller: c, kind: kind),
  ),
);

List<HistoryPoint> history(List<double> values) => [
  for (final (i, v) in values.indexed)
    HistoryPoint(DateTime.utc(2026, 1, 1, 0, 0, i), v),
];

QuantityReading reading(
  QuantityKind kind,
  double value,
  String unit, {
  double? uncertainty,
  String? note,
}) => QuantityReading(
  kind: kind,
  value: value,
  unit: unit,
  provenance: ProvenanceTier.onDeviceHardware,
  status: CapabilityStatus.available,
  sourceLabel: 'Test sensor',
  timestamp: DateTime(2026, 3, 4, 5, 6, 7),
  uncertaintyEstimate: uncertainty,
  confidenceNote: note,
);

/// The value shown in the row with this label.
Finder row(String label, String value) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Wrap)),
  matching: find.text(value),
);

FakeTelemetryController altitude({
  UnitSystem units = UnitSystem.metric,
  bool auto = true,
}) => FakeTelemetryController()
  ..calibration = CalibrationProfile(unitSystem: units, useAutoQnh: auto)
  ..isQnhAutomatic = auto
  ..effectiveQnhHpa = 1020
  ..setReading(QuantityKind.barometricPressure, 1000, 'hPa')
  ..setReading(
    QuantityKind.altitude,
    168,
    'm',
    secondary: const {'barometric': 167, 'gnss': 180},
  );

void main() {
  testWidgets('shows value, badge, statistics, source, time and texts', (
    tester,
  ) async {
    final c = FakeTelemetryController();
    c.readings[QuantityKind.barometricPressure] = reading(
      QuantityKind.barometricPressure,
      1003.2,
      'hPa',
      uncertainty: 1,
      note: 'A note',
    );
    c.histories[QuantityKind.barometricPressure] = history([1000, 1001, 1005]);
    await pump(tester, c, QuantityKind.barometricPressure);
    expect(find.text('1003.2'), findsOneWidget);
    expect(find.text('hPa'), findsOneWidget);
    expect(find.byType(ProvenanceBadge), findsOneWidget);
    expect(find.byType(Sparkline), findsOneWidget);
    expect(row('Minimum', '1000.0 hPa'), findsOneWidget);
    expect(row('Maximum', '1005.0 hPa'), findsOneWidget);
    expect(row('Mean', '1002.0 hPa'), findsOneWidget);
    expect(row('Uncertainty', '±1.0 hPa'), findsOneWidget);
    expect(row('Source', 'Test sensor'), findsOneWidget);
    expect(row('Updated', '2026-03-04 05:06:07'), findsOneWidget);
    expect(find.text('A note'), findsOneWidget);
    final p = QuantityPresentation.of(QuantityKind.barometricPressure);
    expect(find.text(p.explanation), findsOneWidget);
    expect(find.text(p.limits), findsOneWidget);
  });

  testWidgets('temperature uncertainty converts as a difference', (
    tester,
  ) async {
    final c = FakeTelemetryController()
      ..calibration = const CalibrationProfile(unitSystem: UnitSystem.imperial);
    c.readings[QuantityKind.batteryTemp] = reading(
      QuantityKind.batteryTemp,
      30,
      '°C',
      uncertainty: 2,
    );
    await pump(tester, c, QuantityKind.batteryTemp);
    expect(find.text('86.0'), findsOneWidget);
    expect(row('Uncertainty', '±3.6 °F'), findsOneWidget);
  });

  testWidgets('heading uses a circular mean and no extremes', (tester) async {
    final c = FakeTelemetryController()
      ..setReading(QuantityKind.heading, 10, '°')
      ..histories[QuantityKind.heading] = history([350, 30]);
    await pump(tester, c, QuantityKind.heading);
    expect(row('Mean direction', '10 °'), findsOneWidget);
    expect(find.text('Minimum'), findsNothing);
  });

  testWidgets('sound level is averaged by energy', (tester) async {
    final c = FakeTelemetryController()
      ..setReading(QuantityKind.acousticSpl, 80, 'dB')
      ..histories[QuantityKind.acousticSpl] = history([60, 80]);
    await pump(tester, c, QuantityKind.acousticSpl);
    // (10^6 + 10^8) / 2 = 5.05e7, which is 77.03 dB.
    expect(row('Mean (sound energy)', '77.0 dB'), findsOneWidget);
  });

  testWidgets('shows axes', (tester) async {
    final c = FakeTelemetryController()
      ..setReading(
        QuantityKind.acceleration,
        9.81,
        'm/s²',
        secondary: const {'x': 0.12, 'y': -0.5, 'z': 9.8},
      );
    await pump(tester, c, QuantityKind.acceleration);
    expect(row('X axis', '0.12 m/s²'), findsOneWidget);
    expect(row('Y axis', '-0.50 m/s²'), findsOneWidget);
    expect(row('Z axis', '9.80 m/s²'), findsOneWidget);
  });

  testWidgets('an available source without a value is not called available', (
    tester,
  ) async {
    final c = FakeTelemetryController()
      ..setReading(QuantityKind.acousticSpl, null, 'dB');
    await pump(tester, c, QuantityKind.acousticSpl);
    expect(find.text('No reading yet'), findsOneWidget);
    expect(find.text('Available'), findsNothing);
  });

  testWidgets('missing value says why and offers permission', (tester) async {
    final c = FakeTelemetryController()
      ..setReading(
        QuantityKind.stepCadence,
        null,
        'steps/min',
        status: CapabilityStatus.permissionRequired,
      );
    await pump(tester, c, QuantityKind.stepCadence);
    expect(find.text('Permission needed'), findsOneWidget);
    expect(find.text('Updated'), findsNothing);
    await tester.tap(find.text('Allow access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:activityRecognition']);
  });

  testWidgets('interference warning outside 25 to 65 µT', (tester) async {
    final c = FakeTelemetryController()
      ..setReading(QuantityKind.magnetometer, 48, 'µT');
    await pump(tester, c, QuantityKind.magnetometer);
    final warning = find.textContaining('Magnetic interference');
    expect(warning, findsNothing);
    for (final (value, shown) in [(66.0, true), (65.0, false), (24.0, true)]) {
      c.setReading(QuantityKind.magnetometer, value, 'µT');
      c.emit();
      await tester.pump();
      expect(warning, shown ? findsOneWidget : findsNothing, reason: '$value');
    }
  });

  group('altitude', () {
    testWidgets('shows QNH, its origin and both sources', (tester) async {
      final c = altitude();
      await pump(tester, c, QuantityKind.altitude);
      expect(find.text('1020.00 hPa'), findsOneWidget);
      expect(find.text('Automatic, from Open-Meteo'), findsOneWidget);
      expect(find.text('Use automatic'), findsNothing);
      expect(row('From air pressure', '167 m'), findsOneWidget);
      expect(row('From satellites', '180 m'), findsOneWidget);
    });

    testWidgets('can return to automatic', (tester) async {
      final c = altitude(auto: false);
      await pump(tester, c, QuantityKind.altitude);
      expect(find.text('Manual'), findsOneWidget);
      await tester.ensureVisible(find.text('Use automatic'));
      await tester.tap(find.text('Use automatic'));
      expect(c.calibration.useAutoQnh, isTrue);
    });

    Future<void> submit(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.ensureVisible(find.text('Calibrate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calibrate'));
      await tester.pumpAndSettle();
    }

    testWidgets('sends metres as typed', (tester) async {
      final c = altitude();
      await pump(tester, c, QuantityKind.altitude);
      await submit(tester, '120');
      expect(c.calls, ['calibrateToKnownAltitude:120.0']);
      expect(find.text('Altitude calibrated'), findsOneWidget);
    });

    testWidgets('converts feet', (tester) async {
      final c = altitude(units: UnitSystem.imperial);
      await pump(tester, c, QuantityKind.altitude);
      await submit(tester, '1,000');
      final sent = double.parse(c.calls.single.split(':').last);
      expect(sent, closeTo(304.8, 1e-6));
    });

    testWidgets('rejects invalid input', (tester) async {
      final c = altitude();
      await pump(tester, c, QuantityKind.altitude);
      for (final bad in ['', 'abc', '1.2.3']) {
        await submit(tester, bad);
        expect(find.text('Enter your altitude as a number'), findsOneWidget);
      }
      await submit(tester, '12000');
      expect(
        find.text('Enter an altitude from -450 to 9000 m'),
        findsOneWidget,
      );
      expect(c.calls, isEmpty);
    });

    testWidgets('reports when the controller refuses', (tester) async {
      final c = altitude()..calibrateResult = false;
      await pump(tester, c, QuantityKind.altitude);
      await submit(tester, '5000');
      expect(find.textContaining('does not fit'), findsOneWidget);
      expect(find.text('Altitude calibrated'), findsNothing);
      expect(find.text('5000'), findsOneWidget);
    });

    testWidgets('keeps what is being typed while readings change', (
      tester,
    ) async {
      final c = altitude();
      await pump(tester, c, QuantityKind.altitude);
      await tester.enterText(find.byType(TextField), '12');
      c
        ..effectiveQnhHpa = 1021
        ..setReading(QuantityKind.altitude, 200, 'm')
        ..emit();
      await tester.pump();
      expect(find.text('200'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('needs a barometer', (tester) async {
      final c = altitude()..readings.remove(QuantityKind.barometricPressure);
      await pump(tester, c, QuantityKind.altitude);
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('barometer'), findsOneWidget);
    });
  });

  for (final kind in QuantityKind.values) {
    testWidgets('${kind.name} fits 320x640 at text scale 2', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final c = altitude(auto: false)
        ..histories[kind] = history([1, 2, 1234.5]);
      if (kind != QuantityKind.altitude) {
        c.setReading(kind, 1234.5, 'steps/min', secondary: const {'x': 1});
      }
      final light = kind.index.isEven;
      await pump(
        tester,
        c,
        kind,
        theme: light ? buildLightTheme() : buildDarkTheme(),
      );
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }
}
