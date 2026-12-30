import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';

final start = DateTime.utc(2026, 1, 2, 3, 4, 5);

QuantityReading reading(
  double? value, {
  QuantityKind kind = QuantityKind.altitude,
  String unit = 'm',
  String source = 'baro',
  ThermalSeverity? severity,
  double? uncertainty,
  bool clipped = false,
}) => QuantityReading(
  kind: kind,
  value: value,
  unit: unit,
  provenance: ProvenanceTier.onDeviceHardware,
  status: CapabilityStatus.available,
  sourceLabel: source,
  timestamp: start,
  thermalSeverity: severity,
  uncertaintyEstimate: uncertainty,
  isClipped: clipped,
);

TelemetrySession session({int maxSamples = 100}) =>
    TelemetrySession(sessionId: 's1', startedAt: start, maxSamples: maxSamples);

void main() {
  test('CSV has a header, CRLF line ends and one row per sample', () {
    final s = session()..addSample(reading(1.5, uncertainty: 2, clipped: true));
    expect(
      s.toCsv(),
      'timestamp_utc,quantity,value,unit,provenance,source,uncertainty,'
      'clipped,stale,thermal_severity\r\n'
      '2026-01-02T03:04:05.000Z,altitude,1.5,m,onDeviceHardware,baro,2.0,'
      'true,false,\r\n',
    );
  });

  test('CSV quotes commas, quotes and line breaks', () {
    String cell(String source) =>
        (session()..addSample(reading(1, source: source)))
            .toCsv()
            .split('onDeviceHardware,')
            .last;
    expect(cell('a,b'), startsWith('"a,b",'));
    expect(cell('say "hi"'), startsWith('"say ""hi""",'));
    expect(cell('two\nlines'), startsWith('"two\nlines",'));
    expect(cell('cr\rhere'), startsWith('"cr\rhere",'));
    expect(cell('plain text'), startsWith('plain text,'));
  });

  test('CSV writes local times as UTC', () {
    final local = QuantityReading(
      kind: QuantityKind.altitude,
      value: 1,
      unit: 'm',
      provenance: ProvenanceTier.onDeviceHardware,
      status: CapabilityStatus.available,
      sourceLabel: 'x',
      timestamp: start.toLocal(),
    );
    expect(
      (session()..addSample(local)).toCsv(),
      contains('\r\n2026-01-02T03:04:05.000Z,'),
    );
  });

  test('JSON export parses and carries the data', () {
    final s = session()
      ..addSample(reading(12.25, source: 'a "b"'))
      ..addSample(
        reading(
          null,
          kind: QuantityKind.thermalState,
          unit: '',
          severity: ThermalSeverity.severe,
        ),
      )
      ..endedAt = start.add(const Duration(minutes: 1));
    final json = jsonDecode(s.toJsonString()) as Map<String, Object?>;
    expect(json['sessionId'], 's1');
    expect(json['startedAt'], '2026-01-02T03:04:05.000Z');
    expect(json['endedAt'], '2026-01-02T03:05:05.000Z');
    expect(json['droppedSamples'], 0);
    final samples = (json['samples']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(samples, hasLength(2));
    expect(samples[0]['value'], 12.25);
    expect(samples[0]['source'], 'a "b"');
    expect(samples[1]['value'], isNull);
    expect(samples[1]['thermalSeverity'], 'severe');
  });

  test('summary groups by quantity and skips readings without a number', () {
    final s = session();
    for (final v in [3.0, -1.0, 4.0]) {
      s.addSample(reading(v));
    }
    s
      ..addSample(reading(60, kind: QuantityKind.acousticSpl, unit: 'dB'))
      ..addSample(
        reading(
          null,
          kind: QuantityKind.thermalState,
          severity: ThermalSeverity.light,
        ),
      );
    final summary = s.computeSummary();
    expect(summary.keys, {QuantityKind.altitude, QuantityKind.acousticSpl});
    final alt = summary[QuantityKind.altitude]!;
    expect(
      (alt.count, alt.min, alt.max, alt.mean, alt.unit),
      (3, -1, 4, 2, 'm'),
    );
    expect(summary[QuantityKind.acousticSpl]!.unit, 'dB');
    expect(session().computeSummary(), isEmpty);
  });

  test('at the cap, keeps the oldest and counts the rest as dropped', () {
    final s = session(maxSamples: 2);
    for (var i = 0; i < 5; i++) {
      s.addSample(reading(i.toDouble()));
    }
    expect(s.samples.map((r) => r.value), [0, 1]);
    expect(s.sampleCount, 2);
    expect(s.droppedSamples, 3);
    expect(
      (jsonDecode(s.toJsonString()) as Map<String, Object?>)['droppedSamples'],
      3,
    );
  });

  test('valueless readings and samples after the end are not recorded', () {
    final s = session(maxSamples: 1)..addSample(reading(null));
    expect(s.sampleCount, 0);
    s.endedAt = start;
    s.addSample(reading(1));
    expect(s.sampleCount, 0);
    expect(s.droppedSamples, 0);
  });

  test('samples cannot be modified from outside', () {
    expect(() => session().samples.add(reading(1)), throwsUnsupportedError);
  });
}
