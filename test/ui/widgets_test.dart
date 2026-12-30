import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/ui/quantity_presentation.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';
import 'package:phys_sense/ui/widgets/controller_selector.dart';
import 'package:phys_sense/ui/widgets/provenance_badge.dart';
import 'package:phys_sense/ui/widgets/reading_row.dart';
import 'package:phys_sense/ui/widgets/record_panel.dart';
import 'package:phys_sense/ui/widgets/sparkline.dart';
import 'package:phys_sense/ui/widgets/spectrum_chart.dart';

QuantityReading _reading(
  QuantityKind kind,
  double? value,
  String unit, {
  double? uncertainty,
  ThermalSeverity? severity,
  bool clipped = false,
}) => QuantityReading(
  kind: kind,
  value: value,
  unit: unit,
  provenance: ProvenanceTier.onDeviceHardware,
  status: CapabilityStatus.available,
  sourceLabel: 'test',
  timestamp: DateTime.utc(2026),
  uncertaintyEstimate: uncertainty,
  thermalSeverity: severity,
  isClipped: clipped,
);

List<HistoryPoint> _history(List<double> values) => [
  for (final (i, v) in values.indexed)
    HistoryPoint(DateTime.utc(2026).add(Duration(seconds: i)), v),
];

Widget _host(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? buildDarkTheme(),
  home: Scaffold(body: Center(child: child)),
);

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('formatting', () {
    test('metric values use their own precision', () {
      expect(
        formatValue(
          QuantityKind.barometricPressure,
          1013.25,
          'hPa',
          UnitSystem.metric,
        ).unit,
        'hPa',
      );
      expect(formatValue(QuantityKind.altitude, 12.4, 'm', UnitSystem.metric), (
        value: '12',
        unit: 'm',
      ));
    });

    test('imperial values match reference conversions', () {
      // 1013.25 hPa is 29.92 inHg; 100 m is 328 ft; 25 °C is 77 °F.
      expect(
        formatValue(
          QuantityKind.barometricPressure,
          1013.25,
          'hPa',
          UnitSystem.imperial,
        ),
        (value: '29.92', unit: 'inHg'),
      );
      expect(
        formatValue(QuantityKind.altitude, 100, 'm', UnitSystem.imperial),
        (value: '328', unit: 'ft'),
      );
      expect(
        formatValue(QuantityKind.ambientTemp, 25, '°C', UnitSystem.imperial),
        (value: '77.0', unit: '°F'),
      );
    });

    test('no negative zero, no 360 degree heading, no NaN', () {
      expect(
        formatValue(
          QuantityKind.ambientTemp,
          -0.01,
          '°C',
          UnitSystem.metric,
        ).value,
        '0.0',
      );
      expect(
        formatValue(QuantityKind.heading, 359.8, '°', UnitSystem.metric).value,
        '0',
      );
      expect(
        formatValue(
          QuantityKind.tilt,
          double.nan,
          '°',
          UnitSystem.metric,
        ).value,
        '—',
      );
    });

    test('missing value is a dash and severity is a word', () {
      expect(
        formatReading(
          _reading(QuantityKind.altitude, null, 'm'),
          UnitSystem.metric,
        ).value,
        '—',
      );
      final words = {
        for (final s in ThermalSeverity.values)
          formatReading(
            _reading(QuantityKind.thermalState, null, '', severity: s),
            UnitSystem.metric,
          ).value,
      };
      expect(words, hasLength(ThermalSeverity.values.length));
      expect(words, isNot(contains('—')));
    });

    test('elapsed time and age', () {
      expect(formatElapsed(const Duration(minutes: 3, seconds: 7)), '03:07');
      expect(
        formatElapsed(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(formatElapsed(const Duration(seconds: -5)), '00:00');
      expect(formatAge(const Duration(seconds: 59)), 'just now');
      expect(formatAge(const Duration(minutes: 90)), '1 h ago');
    });
  });

  test('text and provenance colours reach WCAG AA on cards', () {
    for (final (theme, palette) in [
      (buildDarkTheme(), ProvenancePalette.dark),
      (buildLightTheme(), ProvenancePalette.light),
    ]) {
      final scheme = theme.colorScheme;
      for (final background in [scheme.surface, scheme.surfaceContainerLow]) {
        for (final color in [
          scheme.onSurface,
          scheme.onSurfaceVariant,
          scheme.error,
          for (final t in ProvenanceTier.values) palette.of(t),
        ]) {
          expect(_contrast(color, background), greaterThanOrEqualTo(4.5));
        }
      }
      expect(
        _contrast(scheme.onPrimary, scheme.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(scheme.onError, scheme.error),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  testWidgets('badges name each tier in a distinct colour', (tester) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            for (final t in ProvenanceTier.values) ProvenanceBadge(tier: t),
          ],
        ),
      ),
    );
    final colors = {
      for (final label in [
        'On-device sensor',
        'Phone estimate',
        'External API',
      ])
        tester.widget<Text>(find.text(label)).style?.color,
    };
    expect(colors, hasLength(3));
  });

  testWidgets('sparkline describes its trend', (tester) async {
    Future<void> show(List<double> values, {bool range = false}) =>
        tester.pumpWidget(
          _host(
            Sparkline(
              points: _history(values),
              color: Colors.teal,
              showRange: range,
            ),
          ),
        );
    await show([1, 2, 3, 4, 5, 6, 7, 8]);
    expect(find.bySemanticsLabel('Trend, rising'), findsOneWidget);
    await show([8, 7, 6, 5, 4, 3, 2, 1]);
    expect(find.bySemanticsLabel('Trend, falling'), findsOneWidget);
    await show([5, 5, 5, 5]);
    expect(find.bySemanticsLabel('Trend, steady'), findsOneWidget);
    await show([]);
    expect(find.bySemanticsLabel('Trend, not enough data yet'), findsOneWidget);
    await show([1, 2, 3, double.nan, 40], range: true);
    expect(find.text('Range 1.00 to 40.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('spectrum axis is logarithmic from 20 Hz to 20 kHz', () {
    expect(SpectrumChart.frequencyFraction(20), closeTo(0, 1e-12));
    expect(SpectrumChart.frequencyFraction(20000), closeTo(1, 1e-12));
    // Three decades, so each takes a third.
    expect(SpectrumChart.frequencyFraction(200), closeTo(1 / 3, 1e-9));
  });

  testWidgets('spectrum chart states its peak', (tester) async {
    SpectrumResult spectrum(double? peak) => SpectrumResult(
      frequenciesHz: Float64List.fromList([
        for (var i = 0; i <= 2048; i++) i * 48000 / 4096,
      ]),
      magnitudesDbfs: Float64List.fromList([
        for (var i = 0; i <= 2048; i++) i == 38 ? -10.0 : -90.0,
      ]),
      dominantFrequencyHz: peak,
    );
    for (final (value, label) in [
      (null, 'Frequency spectrum, no signal'),
      (spectrum(null), 'Frequency spectrum, no clear peak'),
      (spectrum(440.2), 'Frequency spectrum, strongest at 440 hertz'),
      (spectrum(19900), 'Frequency spectrum, strongest at 19900 hertz'),
    ]) {
      await tester.pumpWidget(_host(SpectrumChart(spectrum: value)));
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('uncertainty converts as a difference', (tester) async {
    await tester.pumpWidget(
      _host(
        ReadingRow(
          reading: _reading(QuantityKind.ambientTemp, 20, '°C', uncertainty: 1),
          history: const [],
          units: UnitSystem.imperial,
          onOpen: () {},
        ),
      ),
    );
    // 1 °C of uncertainty is 1.8 °F, not 33.8.
    expect(find.text('± 1.8 °F'), findsOneWidget);
    expect(find.text('68.0'), findsOneWidget);
  });

  testWidgets('clipped sound is flagged', (tester) async {
    await tester.pumpWidget(
      _host(
        ReadingRow(
          reading: _reading(QuantityKind.acousticSpl, 101, 'dB', clipped: true),
          history: const [],
          units: UnitSystem.metric,
          onOpen: () {},
        ),
      ),
    );
    expect(find.textContaining('Too loud'), findsOneWidget);
  });

  testWidgets('selector rebuilds only on a changed selection', (tester) async {
    final source = ValueNotifier(0);
    addTearDown(source.dispose);
    var builds = 0;
    await tester.pumpWidget(
      _host(
        ControllerSelector<bool>(
          listenable: source,
          select: () => source.value >= 3,
          builder: (_, v) {
            builds++;
            return Text('$v');
          },
        ),
      ),
    );
    for (var i = 1; i <= 5; i++) {
      source.value = i;
      await tester.pump();
    }
    expect(find.text('true'), findsOneWidget);
    expect(builds, 2);
  });
}
