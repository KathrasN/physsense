import 'dart:convert';

import 'package:share_plus/share_plus.dart';

import '../../core/models/models.dart';
import '../../core/services/export_file_name.dart';
import '../../core/services/service_interfaces.dart';

/// Opens the share sheet, or downloads the file where a browser has none.
class WebExportService implements ExportService {
  @override
  Future<void> share(TelemetrySession session, ExportFormat format) async {
    final name = exportFileName(session, format);
    final (content, mimeType) = switch (format) {
      ExportFormat.csv => (session.toCsv(), 'text/csv'),
      ExportFormat.json => (session.toJsonString(), 'application/json'),
    };
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(utf8.encode(content), name: name, mimeType: mimeType),
        ],
        fileNameOverrides: [name],
        subject: 'PhysSense session',
      ),
    );
  }
}
