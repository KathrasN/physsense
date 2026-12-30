import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/export_service.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  late Directory temp;
  late List<ShareParams> shared;
  late ShareExportService service;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('phys_sense_test');
    shared = [];
    service = ShareExportService(
      directory: () async => temp,
      shareFile: (params) async {
        shared.add(params);
        return const ShareResult('', ShareResultStatus.dismissed);
      },
    );
  });
  tearDown(() => temp.delete(recursive: true));

  TelemetrySession session([String id = 'abc-1']) =>
      TelemetrySession(
        sessionId: id,
        startedAt: DateTime.utc(2026, 1, 2, 3, 4, 5, 678),
      )..addSample(
        QuantityReading(
          kind: QuantityKind.magnetometer,
          value: 48.5,
          unit: 'µT',
          provenance: ProvenanceTier.onDeviceHardware,
          status: CapabilityStatus.available,
          sourceLabel: 'Magnetometer',
          timestamp: DateTime.utc(2026, 1, 2, 3, 4, 6),
        ),
      );

  List<String> names() =>
      temp.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();

  test('CSV: name, UTF-8 content, MIME type', () async {
    await service.share(session(), ExportFormat.csv);
    expect(names(), ['PhysSense_20260102T030405Z_abc-1.csv']);
    final file = shared.single.files!.single;
    expect(file.mimeType, 'text/csv');
    final bytes = File(file.path).readAsBytesSync();
    expect(
      utf8.decode(bytes),
      contains('2026-01-02T03:04:06.000Z,magnetometer,48.5,µT'),
    );
  });

  test('JSON: name, parsable content, MIME type', () async {
    await service.share(session(), ExportFormat.json);
    expect(names(), ['PhysSense_20260102T030405Z_abc-1.json']);
    final file = shared.single.files!.single;
    expect(file.mimeType, 'application/json');
    final json = jsonDecode(File(file.path).readAsStringSync()) as Map;
    expect(json['sessionId'], 'abc-1');
  });

  test('a hostile session id cannot leave the directory', () async {
    await service.share(session('../../a b/ü:${'x' * 300}'), ExportFormat.csv);
    final name = names().single;
    expect(name, matches(RegExp(r'^[A-Za-z0-9_-]+\.csv$')));
    expect(name.length, lessThan(100));
  });

  test('removes older exports and nothing else', () async {
    File('${temp.path}/other.csv').writeAsStringSync('keep');
    await service.share(session('old'), ExportFormat.json);
    await service.share(session('new'), ExportFormat.csv);
    expect(names(), ['PhysSense_20260102T030405Z_new.csv', 'other.csv']);
  });

  test('share errors reach the caller', () async {
    service = ShareExportService(
      directory: () async => temp,
      shareFile: (_) async => throw StateError('no share sheet'),
    );
    await expectLater(
      service.share(session(), ExportFormat.csv),
      throwsStateError,
    );
  });
}
