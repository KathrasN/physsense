import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:phys_sense/ui/screens/dashboard_screen.dart';
import 'package:phys_sense/ui/screens/quantity_detail_screen.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';
import 'package:phys_sense/ui/widgets/instruments.dart';
import 'package:phys_sense/ui/widgets/reading_row.dart';
import 'package:phys_sense/ui/widgets/record_panel.dart';

import '../support/fake_telemetry_controller.dart';

void main() {
  late FakeTelemetryController c;

  setUp(() {
    c = FakeTelemetryController()
      ..setReading(QuantityKind.barometricPressure, 1013.25, 'hPa')
      ..setReading(
        QuantityKind.altitude,
        100,
        'm',
        provenance: ProvenanceTier.platformProxy,
      )
      ..setReading(
        QuantityKind.acousticSpl,
        null,
        'dB',
        provenance: ProvenanceTier.platformProxy,
        status: CapabilityStatus.permissionRequired,
      )
      ..setReading(
        QuantityKind.stepCadence,
        null,
        'steps/min',
        status: CapabilityStatus.permissionRequired,
      );
    for (final kind in [
      QuantityKind.airQuality,
      QuantityKind.pm25,
      QuantityKind.pm10,
      QuantityKind.ambientTemp,
      QuantityKind.relativeHumidity,
      QuantityKind.uvIndex,
    ]) {
      c.setReading(
        kind,
        null,
        '',
        provenance: ProvenanceTier.externalApi,
        status: CapabilityStatus.permissionRequired,
      );
    }
  });

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 3000),
    double textScale = 1,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? buildDarkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: DashboardScreen(controller: c),
      ),
    );
    await tester.pump();
  }

  Finder card(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(ReadingRow));
  Finder inCard(String title, String text) =>
      find.descendant(of: card(title), matching: find.text(text));

  void withOutdoorData({bool stale = false}) {
    c
      ..permissions[AppPermission.location] = PermissionOutcome.granted
      ..setReading(
        QuantityKind.ambientTemp,
        25,
        '°C',
        provenance: ProvenanceTier.externalApi,
        isStale: stale,
      )
      ..environmentFetchedAt = DateTime.now().subtract(
        const Duration(hours: 3, minutes: 5),
      );
  }

  testWidgets('groups rows by provenance and says each source', (tester) async {
    withOutdoorData();
    await show(tester);
    for (final (title, source) in [
      ('Air pressure', 'On-device sensor'),
      ('Altitude', 'Phone estimate'),
      ('Outdoor temperature', 'External API'),
    ]) {
      expect(
        find.bySemanticsLabel(RegExp('^$title,.*Source: $source')),
        findsOneWidget,
      );
    }

    double y(Finder f) => tester.getTopLeft(f).dy;
    expect([
      y(find.text('Measured by this phone')),
      y(card('Air pressure')),
      y(find.text('Estimated by this phone')),
      y(card('Altitude')),
      y(find.text('Outdoor conditions here')),
      y(card('Outdoor temperature')),
    ], _isIncreasing);
  });

  testWidgets('shows which location and station the outdoor data is for', (
    tester,
  ) async {
    withOutdoorData();
    c
      ..environmentFetchedAt = DateTime.now()
      ..environmentLocation = LocationFix(
        latitude: 28.61394,
        longitude: 77.20902,
        accuracyM: 12.4,
        timestamp: DateTime.now(),
      )
      ..environmentStation = StationInfo(
        name: 'Test Road',
        provider: 'CPCB',
        distanceKm: 2.34,
        measuredAt: DateTime.now(),
      );
    await show(tester);
    expect(
      find.textContaining('For your current location (± 12 m).'),
      findsOneWidget,
    );
    expect(find.textContaining('Test Road, 2.3 km away'), findsOneWidget);
    expect(find.textContaining('Station data by CPCB'), findsOneWidget);
  });

  testWidgets('tilt and heading are dials that open their details', (
    tester,
  ) async {
    c
      ..setReading(
        QuantityKind.tilt,
        10,
        '°',
        secondary: {'pitch': 10, 'roll': 0},
      )
      ..setReading(QuantityKind.heading, 350, '°');
    await show(tester);
    expect(find.byType(SpiritLevel), findsOneWidget);
    expect(find.text('350° N'), findsOneWidget);
    expect(card('Heading'), findsNothing);

    // Through north the card turns 20 degrees, not 340.
    c
      ..setReading(QuantityKind.heading, 10, '°')
      ..emit();
    await tester.pumpAndSettle();
    expect(find.text('10° N'), findsOneWidget);

    await tester.tap(find.byType(CompassDial));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<QuantityDetailScreen>(find.byType(QuantityDetailScreen))
          .kind,
      QuantityKind.heading,
    );
  });

  testWidgets('air quality names its band on the scale used', (tester) async {
    withOutdoorData();
    for (final (kind, value, unit) in [
      (QuantityKind.airQuality, 82.0, 'US AQI'),
      (QuantityKind.localAirQuality, 81.0, 'India AQI'),
    ]) {
      c.setReading(kind, value, unit, provenance: ProvenanceTier.externalApi);
    }
    await show(tester);
    expect(inCard('Air quality (international)', 'Moderate'), findsOneWidget);
    expect(inCard('Air quality (local)', 'Satisfactory'), findsOneWidget);
    expect(find.byType(BandStrip), findsNWidgets(2));
  });

  testWidgets('credits Open-Meteo and its licence', (tester) async {
    await show(tester);
    expect(find.textContaining('Open-Meteo.com'), findsOneWidget);
    expect(find.textContaining('CC BY 4.0'), findsOneWidget);
  });

  testWidgets('asks for nothing until the user taps, then discloses first', (
    tester,
  ) async {
    await show(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(c.calls, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(find.text('Measure sound'));
    await tester.pumpAndSettle();
    expect(find.text('Use the microphone?'), findsOneWidget);
    expect(c.calls, isEmpty);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(c.calls, isEmpty);

    await tester.tap(find.text('Measure sound'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:microphone', 'startMicrophone']);

    await tester.tap(find.text('Stop microphone'));
    await tester.pumpAndSettle();
    expect(c.calls.last, 'stopMicrophone');
  });

  testWidgets('a denied microphone is not started', (tester) async {
    c.nextPermissionOutcome = PermissionOutcome.denied;
    await show(tester);
    await tester.tap(find.text('Measure sound'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:microphone']);
  });

  testWidgets('dominant frequency keeps its card through quiet moments', (
    tester,
  ) async {
    void frequency(double? hz) => c
      ..setReading(
        QuantityKind.dominantFrequency,
        hz,
        'Hz',
        provenance: ProvenanceTier.platformProxy,
      )
      ..emit();
    await show(tester);
    frequency(null);
    await tester.pump();
    expect(card('Dominant frequency'), findsNothing);
    c.isMicrophoneActive = true;
    frequency(440);
    await tester.pump();
    expect(inCard('Dominant frequency', '440'), findsOneWidget);
    frequency(null);
    await tester.pump();
    expect(card('Dominant frequency'), findsOneWidget);
  });

  testWidgets('step cadence asks for motion activity', (tester) async {
    await show(tester);
    await tester.tap(
      find.descendant(
        of: card('Step cadence'),
        matching: find.text('Allow access'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:activityRecognition']);
  });

  testWidgets('seven missing outdoor values make one notice, not seven cards', (
    tester,
  ) async {
    await show(tester);
    expect(card('Outdoor temperature'), findsNothing);
    await tester.tap(find.text('Use my location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(c.calls, ['requestPermission:location', 'refreshEnvironment']);
  });

  testWidgets('failed fetch shows its reason and a retry', (tester) async {
    c
      ..permissions[AppPermission.location] = PermissionOutcome.granted
      ..environmentError = 'You appear to be offline.';
    await show(tester);
    expect(find.text('You appear to be offline.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(c.calls, ['refreshEnvironment']);
  });

  testWidgets('stale outdoor data is marked with its age', (tester) async {
    withOutdoorData(stale: true);
    await show(tester);
    expect(
      inCard('Outdoor temperature', 'Outdated, from 3 h ago'),
      findsOneWidget,
    );
    withOutdoorData();
    c.emit();
    await tester.pump();
    expect(find.textContaining('Outdated'), findsNothing);
  });

  testWidgets('unavailable sensors stay in one collapsed list', (tester) async {
    c.setReading(
      QuantityKind.wifiRssi,
      null,
      'dBm',
      status: CapabilityStatus.restrictedByOs,
    );
    await show(tester);
    expect(card('Wi-Fi signal'), findsNothing);
    expect(find.text('Wi-Fi signal'), findsNothing);
    await tester.tap(find.textContaining('Not available on this phone'));
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi signal'), findsOneWidget);
    expect(find.text('Not allowed by the system'), findsOneWidget);
    expect(find.text('Not on this device'), findsWidgets);
  });

  testWidgets('a sensor that starts reporting moves to a card', (tester) async {
    await show(tester);
    expect(card('Light'), findsNothing);
    c
      ..setReading(QuantityKind.ambientLight, 320, 'lx')
      ..emit();
    await tester.pump();
    expect(inCard('Light', '320'), findsOneWidget);
  });

  testWidgets('unit toggle converts and saves', (tester) async {
    await show(tester);
    expect(inCard('Altitude', '100'), findsOneWidget);
    await tester.tap(find.text('Metric'));
    await tester.pumpAndSettle();
    expect(c.calls, ['updateCalibration']);
    expect(c.calibration.unitSystem, UnitSystem.imperial);
    expect(c.calibration.acknowledgedDisclaimer, isTrue);
    expect(inCard('Altitude', '328'), findsOneWidget);
    expect(inCard('Altitude', 'ft'), findsOneWidget);
    expect(inCard('Air pressure', '29.92'), findsOneWidget);
  });

  testWidgets('records, counts, stops and exports', (tester) async {
    await show(tester);
    expect(find.text('Export CSV'), findsNothing);
    await tester.tap(find.text('Record'));
    await tester.pump();
    expect(find.text('0 samples'), findsOneWidget);

    c.activeSession!.addSample(c.readingFor(QuantityKind.altitude));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 sample'), findsOneWidget);

    await tester.tap(find.text('Stop recording'));
    await tester.pump();
    await tester.tap(find.text('Export CSV'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export JSON'));
    await tester.pumpAndSettle();
    expect(c.calls, [
      'startRecording',
      'stopRecording',
      'exportLastSession:csv',
      'exportLastSession:json',
    ]);
  });

  testWidgets('an empty recording cannot be exported', (tester) async {
    await show(tester);
    await tester.tap(find.text('Record'));
    await tester.pump();
    await tester.tap(find.text('Stop recording'));
    await tester.pump();
    expect(find.text('No samples were recorded.'), findsOneWidget);
    await tester.tap(find.text('Export CSV'));
    await tester.pump();
    expect(c.calls, ['startRecording', 'stopRecording']);
  });

  testWidgets('a failed export is reported', (tester) async {
    c = _FailingExport()
      ..lastSession = (TelemetrySession(
        sessionId: 's',
        startedAt: DateTime.utc(2026),
      )..addSample(c.readingFor(QuantityKind.altitude)));
    await show(tester);
    await tester.tap(find.text('Export CSV'));
    await tester.pump();
    expect(find.textContaining('Export failed'), findsOneWidget);
  });

  testWidgets('pull to refresh fetches outdoor data', (tester) async {
    await show(tester, size: const Size(400, 700));
    await tester.fling(find.byType(RecordPanel), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(c.calls, ['refreshEnvironment']);
  });

  testWidgets('a card opens its detail screen', (tester) async {
    await show(tester);
    await tester.tap(find.text('Altitude'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<QuantityDetailScreen>(find.byType(QuantityDetailScreen))
          .kind,
      QuantityKind.altitude,
    );
  });

  testWidgets('cards read as one labelled button', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester);
    expect(
      find.bySemanticsLabel(
        RegExp('^Air pressure, 1013.* hPa, Source: On-device'),
      ),
      findsOneWidget,
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('one changed value leaves other cards alone', (tester) async {
    await show(tester);
    final before = tester.widget(card('Air pressure'));
    c
      // An equal but new object, as the live controller returns.
      ..setReading(QuantityKind.barometricPressure, 1013.25, 'hPa')
      ..setReading(
        QuantityKind.altitude,
        120,
        'm',
        provenance: ProvenanceTier.platformProxy,
      )
      ..emit();
    await tester.pump();
    expect(inCard('Altitude', '120'), findsOneWidget);
    expect(tester.widget(card('Air pressure')), same(before));
  });

  for (final (name, theme) in [
    ('dark', buildDarkTheme()),
    ('light', buildLightTheme()),
  ]) {
    for (final (size, scale) in [
      (const Size(320, 640), 2.0),
      (const Size(320, 640), 1.0),
      (const Size(1024, 1366), 2.0),
    ]) {
      testWidgets('no overflow: $name ${size.width.toInt()} at ${scale}x', (
        tester,
      ) async {
        withOutdoorData(stale: true);
        c
          ..environmentError = 'The weather service did not answer in time.'
          ..setReading(QuantityKind.magnetometer, 1234.5, 'µT')
          ..setReading(
            QuantityKind.thermalState,
            null,
            '',
            severity: ThermalSeverity.emergency,
          )
          ..histories[QuantityKind.barometricPressure] = [
            for (var i = 0; i < 20; i++)
              HistoryPoint(DateTime.utc(2026, 1, 1, 0, 0, i), 1013 + i / 10),
          ];
        await show(tester, size: size, textScale: scale, theme: theme);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Record'));
        await tester.pump();
        c.activeSession!.addSample(c.readingFor(QuantityKind.altitude));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Stop recording'));
        await tester.pump();
        final list = find.textContaining('Not available on this phone');
        await tester.ensureVisible(list);
        await tester.pumpAndSettle();
        await tester.tap(list);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}

final Matcher _isIncreasing = predicate<List<double>>((v) {
  for (var i = 1; i < v.length; i++) {
    if (v[i] <= v[i - 1]) return false;
  }
  return true;
}, 'strictly increasing');

class _FailingExport extends FakeTelemetryController {
  @override
  Future<void> exportLastSession(ExportFormat format) async =>
      throw Exception('no space');
}
