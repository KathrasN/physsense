import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import 'service_interfaces.dart';

class ShareExportService implements ExportService {
  ShareExportService({
    Future<Directory> Function()? directory,
    Future<ShareResult> Function(ShareParams)? shareFile,
  }) : _directory = directory ?? getTemporaryDirectory,
       _shareFile = shareFile ?? ((params) => SharePlus.instance.share(params));

  static const String _prefix = 'PhysSense_';
  static final RegExp _exportName = RegExp(r'^PhysSense_.*\.(csv|json)$');

  final Future<Directory> Function() _directory;
  final Future<ShareResult> Function(ShareParams) _shareFile;

  /// File system and share sheet errors reach the caller. On iPad share_plus
  /// centres the popover when, as here, no origin is given.
  @override
  Future<void> share(TelemetrySession session, ExportFormat format) async {
    final directory = await _directory();
    await directory.create(recursive: true);
    await _deleteOldExports(directory);

    final file = File('${directory.path}/${fileName(session, format)}');
    final (content, mimeType) = switch (format) {
      ExportFormat.csv => (session.toCsv(), 'text/csv'),
      ExportFormat.json => (session.toJsonString(), 'application/json'),
    };
    await file.writeAsString(content, encoding: utf8, flush: true);
    await _shareFile(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType)],
        subject: 'PhysSense session',
      ),
    );
  }

  static String fileName(TelemetrySession session, ExportFormat format) {
    // 2026-01-02T03:04:05.000Z -> 20260102T030405Z
    final start = session.startedAt.toUtc().toIso8601String().replaceAll(
      RegExp(r'[-:]|\.\d+'),
      '',
    );
    var id = session.sessionId.replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_');
    if (id.length > 40) id = id.substring(0, 40);
    return '$_prefix${start}_$id.${format.name}';
  }

  static Future<void> _deleteOldExports(Directory directory) async {
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      if (!_exportName.hasMatch(entity.uri.pathSegments.last)) continue;
      try {
        await entity.delete();
      } on FileSystemException {
        // A leftover file must not block a new export.
      }
    }
  }
}
