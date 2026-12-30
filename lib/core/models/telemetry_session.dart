import 'dart:convert';

import 'quantity.dart';

/// Statistics for one quantity over a session, in canonical units.
class QuantitySummary {
  const QuantitySummary({
    required this.count,
    required this.min,
    required this.max,
    required this.mean,
    required this.unit,
  });
  final int count;
  final double min;
  final double max;
  final double mean;
  final String unit;
}

/// A foreground recording, held in memory until exported.
class TelemetrySession {
  TelemetrySession({
    required this.sessionId,
    required this.startedAt,
    this.maxSamples = 250000,
  });

  final String sessionId;
  final DateTime startedAt;

  /// Oldest samples are kept; once full, new ones are counted as dropped.
  final int maxSamples;
  DateTime? endedAt;
  final List<QuantityReading> _samples = [];
  int _dropped = 0;

  List<QuantityReading> get samples => List.unmodifiable(_samples);
  int get sampleCount => _samples.length;
  int get droppedSamples => _dropped;

  /// Ignores readings without a value and anything after [endedAt] is set.
  void addSample(QuantityReading reading) {
    if (endedAt != null || !reading.hasValue) return;
    if (_samples.length >= maxSamples) {
      _dropped++;
      return;
    }
    _samples.add(reading);
  }

  static const List<String> csvHeader = [
    'timestamp_utc',
    'quantity',
    'value',
    'unit',
    'provenance',
    'source',
    'uncertainty',
    'clipped',
    'stale',
    'thermal_severity',
  ];

  /// RFC 4180 CSV with CRLF line ends.
  String toCsv() {
    final out = StringBuffer()..write('${csvHeader.join(',')}\r\n');
    for (final s in _samples) {
      out.write(
        [
          s.timestamp.toUtc().toIso8601String(),
          s.kind.name,
          s.value?.toString() ?? '',
          s.unit,
          s.provenance.name,
          s.sourceLabel,
          s.uncertaintyEstimate?.toString() ?? '',
          s.isClipped.toString(),
          s.isStale.toString(),
          s.thermalSeverity?.name ?? '',
        ].map(_csvCell).join(','),
      );
      out.write('\r\n');
    }
    return out.toString();
  }

  static String _csvCell(String v) =>
      v.contains(RegExp('[",\r\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

  String toJsonString() => const JsonEncoder.withIndent('  ').convert({
    'app': 'PhysSense',
    'schemaVersion': 1,
    'sessionId': sessionId,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'endedAt': endedAt?.toUtc().toIso8601String(),
    'droppedSamples': _dropped,
    'samples': [for (final s in _samples) s.toJson()],
  });

  Map<QuantityKind, QuantitySummary> computeSummary() {
    final groups = <QuantityKind, List<QuantityReading>>{};
    for (final s in _samples) {
      if (s.value != null) (groups[s.kind] ??= []).add(s);
    }
    return groups.map((kind, list) {
      final values = [for (final s in list) s.value!];
      return MapEntry(
        kind,
        QuantitySummary(
          count: values.length,
          min: values.reduce((a, b) => a < b ? a : b),
          max: values.reduce((a, b) => a > b ? a : b),
          mean: values.reduce((a, b) => a + b) / values.length,
          unit: list.first.unit,
        ),
      );
    });
  }
}
