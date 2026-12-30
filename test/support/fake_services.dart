import 'dart:async';

import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';

/// Set [outcomes] and [requestOutcome]; set [checkGate] or [requestGate] to
/// hold calls until completed.
class FakePermissionService implements PermissionService {
  FakePermissionService([Set<AppPermission> granted = const {}])
    : outcomes = {
        for (final p in AppPermission.values)
          p: granted.contains(p)
              ? PermissionOutcome.granted
              : PermissionOutcome.denied,
      };

  final Map<AppPermission, PermissionOutcome> outcomes;
  PermissionOutcome requestOutcome = PermissionOutcome.granted;
  Completer<void>? checkGate;
  Completer<void>? requestGate;
  final List<AppPermission> requests = [];
  int settingsOpened = 0;

  @override
  Future<PermissionOutcome> check(AppPermission permission) async {
    await checkGate?.future;
    return outcomes[permission]!;
  }

  @override
  Future<PermissionOutcome> request(AppPermission permission) async {
    requests.add(permission);
    await requestGate?.future;
    return outcomes[permission] = requestOutcome;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

class FakeLocationService implements LocationService {
  FakeLocationService([this.fix]);
  LocationFix? fix;
  Object? error;
  Completer<void>? gate;
  int calls = 0;

  /// Feeds [watch].
  // ignore: close_sinks
  final StreamController<LocationFix> fixes = StreamController.broadcast(
    sync: true,
  );

  @override
  Stream<LocationFix> watch() => fixes.stream;

  @override
  Future<LocationFix?> currentFix() async {
    calls++;
    await gate?.future;
    if (error case final e?) throw e;
    return fix;
  }
}

class FakeEnvironmentClient implements EnvironmentClient {
  FakeEnvironmentClient([this.snapshot]);
  EnvironmentalSnapshot? snapshot;
  Completer<void>? gate;
  final List<({double latitude, double longitude, bool force})> calls = [];

  @override
  Future<EnvironmentalSnapshot?> fetch(
    double latitude,
    double longitude, {
    bool forceRefresh = false,
  }) async {
    calls.add((latitude: latitude, longitude: longitude, force: forceRefresh));
    await gate?.future;
    return snapshot;
  }
}

class FakeCalibrationStore implements CalibrationStore {
  FakeCalibrationStore([this.stored = const CalibrationProfile()]);
  CalibrationProfile stored;
  Object? error;
  Completer<void>? loadGate;
  final List<CalibrationProfile> saves = [];

  @override
  Future<CalibrationProfile> load() async {
    await loadGate?.future;
    if (error case final e?) throw e;
    return stored;
  }

  @override
  Future<void> save(CalibrationProfile profile) async {
    if (error case final e?) throw e;
    saves.add(profile);
    stored = profile;
  }

  @override
  Future<CalibrationProfile> reset() async {
    if (error case final e?) throw e;
    return stored = CalibrationProfile(
      acknowledgedDisclaimer: stored.acknowledgedDisclaimer,
    );
  }
}

class FakeExportService implements ExportService {
  Object? error;
  final List<({TelemetrySession session, ExportFormat format})> shared = [];

  @override
  Future<void> share(TelemetrySession session, ExportFormat format) async {
    if (error case final e?) throw e;
    shared.add((session: session, format: format));
  }
}
