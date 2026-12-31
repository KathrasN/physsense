import 'package:phys_sense/core/controller/telemetry_controller.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';
import 'package:phys_sense/core/services/sensor_bridge.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';

/// Scriptable controller for widget tests. Set fields, then call [emit].
/// Calls that matter to tests are appended to [calls].
class FakeTelemetryController extends TelemetryController {
  final List<String> calls = [];
  final Map<QuantityKind, QuantityReading> readings = {};
  final Map<QuantityKind, List<HistoryPoint>> histories = {};
  final Map<AppPermission, PermissionOutcome> permissions = {};
  PermissionOutcome nextPermissionOutcome = PermissionOutcome.granted;
  bool calibrateResult = true;

  void emit() => notifyListeners();

  void setReading(
    QuantityKind kind,
    double? value,
    String unit, {
    ProvenanceTier provenance = ProvenanceTier.onDeviceHardware,
    CapabilityStatus status = CapabilityStatus.available,
    Map<String, double> secondary = const {},
    ThermalSeverity? severity,
    bool isStale = false,
  }) {
    readings[kind] = QuantityReading(
      kind: kind,
      value: value,
      unit: unit,
      provenance: provenance,
      status: status,
      sourceLabel: 'Fake',
      timestamp: DateTime.utc(2026),
      secondaryValues: secondary,
      thermalSeverity: severity,
      isStale: isStale,
    );
  }

  @override
  bool isReady = true;
  @override
  CalibrationProfile calibration = const CalibrationProfile(
    acknowledgedDisclaimer: true,
    setupDone: true,
  );
  @override
  Map<SensorSource, CapabilityStatus> capabilities = {};
  @override
  bool isMicrophoneActive = false;
  @override
  bool isMicrophoneSilent = false;
  @override
  AcousticSnapshot? acoustic;
  @override
  AcousticWeighting weighting = AcousticWeighting.aWeighted;
  @override
  bool isRefreshingEnvironment = false;
  @override
  DateTime? environmentFetchedAt;
  @override
  LocationFix? environmentLocation;
  @override
  StationInfo? environmentStation;
  @override
  Set<PhoneSide>? motionCalibration;
  @override
  bool motionCalibrationFailed = false;
  @override
  bool motionCalibrationDrifted = false;
  @override
  String? environmentError;
  @override
  double effectiveQnhHpa = 1013.25;
  @override
  bool isQnhAutomatic = false;
  @override
  TelemetrySession? activeSession;
  @override
  TelemetrySession? lastSession;
  @override
  bool get isRecording => activeSession != null;

  @override
  QuantityReading readingFor(QuantityKind kind) =>
      readings[kind] ??
      QuantityReading(
        kind: kind,
        value: null,
        unit: '',
        provenance: ProvenanceTier.onDeviceHardware,
        status: CapabilityStatus.unavailableHardware,
        sourceLabel: 'Fake',
        timestamp: DateTime.utc(2026),
      );

  @override
  List<HistoryPoint> historyFor(QuantityKind kind) =>
      histories[kind] ?? const [];

  @override
  PermissionOutcome? permissionState(AppPermission permission) =>
      permissions[permission];

  @override
  Future<void> initialize() async => calls.add('initialize');
  @override
  Future<void> onForeground() async => calls.add('onForeground');
  @override
  Future<void> onBackground() async => calls.add('onBackground');

  @override
  Future<PermissionOutcome> requestPermission(AppPermission permission) async {
    calls.add('requestPermission:${permission.name}');
    permissions[permission] = nextPermissionOutcome;
    notifyListeners();
    return nextPermissionOutcome;
  }

  @override
  Future<void> openPermissionSettings() async =>
      calls.add('openPermissionSettings');

  @override
  Future<void> startMicrophone() async {
    calls.add('startMicrophone');
    isMicrophoneActive = true;
    notifyListeners();
  }

  @override
  Future<void> stopMicrophone() async {
    calls.add('stopMicrophone');
    isMicrophoneActive = false;
    notifyListeners();
  }

  @override
  void setWeighting(AcousticWeighting weighting) {
    calls.add('setWeighting:${weighting.name}');
    this.weighting = weighting;
    notifyListeners();
  }

  @override
  void resetPeakHold() => calls.add('resetPeakHold');

  @override
  Future<void> refreshEnvironment({bool force = false}) async =>
      calls.add('refreshEnvironment');

  @override
  Future<void> updateCalibration(CalibrationProfile profile) async {
    calls.add('updateCalibration');
    calibration = profile;
    notifyListeners();
  }

  @override
  Future<void> resetCalibration() async {
    calls.add('resetCalibration');
    calibration = const CalibrationProfile(acknowledgedDisclaimer: true);
    notifyListeners();
  }

  @override
  Future<bool> calibrateToKnownAltitude(double altitudeM) async {
    calls.add('calibrateToKnownAltitude:$altitudeM');
    return calibrateResult;
  }

  @override
  void startMotionCalibration() {
    calls.add('startMotionCalibration');
    motionCalibration = {};
    notifyListeners();
  }

  @override
  void cancelMotionCalibration() {
    calls.add('cancelMotionCalibration');
    motionCalibration = null;
    notifyListeners();
  }

  @override
  void startRecording() {
    calls.add('startRecording');
    activeSession = TelemetrySession(
      sessionId: 'fake',
      startedAt: DateTime.utc(2026),
    );
    notifyListeners();
  }

  @override
  TelemetrySession? stopRecording() {
    calls.add('stopRecording');
    lastSession = activeSession?..endedAt = DateTime.utc(2026);
    activeSession = null;
    notifyListeners();
    return lastSession;
  }

  @override
  Future<void> exportLastSession(ExportFormat format) async =>
      calls.add('exportLastSession:${format.name}');
}
