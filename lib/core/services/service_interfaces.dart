import '../models/models.dart';

/// Runtime permissions. All are foreground only and requested just in time.
enum AppPermission { location, microphone, activityRecognition, camera }

enum PermissionOutcome { granted, denied, permanentlyDenied }

abstract interface class PermissionService {
  /// Current state, without prompting.
  Future<PermissionOutcome> check(AppPermission permission);

  /// May show the system prompt. The UI must show its disclosure first.
  Future<PermissionOutcome> request(AppPermission permission);
  Future<bool> openSettings();
}

abstract interface class LocationService {
  /// Live positions while listened to, each the best one known at that time.
  /// Never prompts and never emits an error.
  Stream<LocationFix> watch();

  /// One good foreground fix, waiting a few seconds for the position to
  /// settle. Never prompts. Returns null when permission is missing, location
  /// is off, or no fix arrives in time.
  Future<LocationFix?> currentFix();
}

abstract interface class EnvironmentClient {
  /// Uses a short cache. On failure returns the last good snapshot for the
  /// same place marked stale, or null when there is none. Never throws.
  Future<EnvironmentalSnapshot?> fetch(
    double latitude,
    double longitude, {
    bool forceRefresh = false,
  });
}

abstract interface class CalibrationStore {
  Future<CalibrationProfile> load();
  Future<void> save(CalibrationProfile profile);
  Future<CalibrationProfile> reset();
}

enum ExportFormat { csv, json }

abstract interface class ExportService {
  /// Writes a temporary file and opens the share sheet.
  Future<void> share(TelemetrySession session, ExportFormat format);
}
