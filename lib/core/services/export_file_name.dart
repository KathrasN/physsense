import '../models/models.dart';
import 'service_interfaces.dart';

const String exportFilePrefix = 'PhysSense_';

String exportFileName(TelemetrySession session, ExportFormat format) {
  // 2026-01-02T03:04:05.000Z -> 20260102T030405Z
  final start = session.startedAt.toUtc().toIso8601String().replaceAll(
    RegExp(r'[-:]|\.\d+'),
    '',
  );
  var id = session.sessionId.replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_');
  if (id.length > 40) id = id.substring(0, 40);
  return '$exportFilePrefix${start}_$id.${format.name}';
}
