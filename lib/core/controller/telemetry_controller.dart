import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../physics/accelerometer_calibration.dart';
import '../services/sensor_bridge.dart';
import '../services/service_interfaces.dart';

/// The single object the UI reads and calls. Notifies at most about ten times
/// a second. Implemented by LiveTelemetryController; tests use
/// FakeTelemetryController.
///
/// It never triggers a permission prompt except through [requestPermission],
/// which the UI calls only after its disclosure dialog.
abstract class TelemetryController extends ChangeNotifier {
  /// False until [initialize] completes.
  bool get isReady;
  CalibrationProfile get calibration;

  /// Always returns a reading; one without a value has a status saying why.
  QuantityReading readingFor(QuantityKind kind);

  /// Recent values, oldest first, in canonical units. Bounded.
  List<HistoryPoint> historyFor(QuantityKind kind);

  Map<SensorSource, CapabilityStatus> get capabilities;
  PermissionOutcome? permissionState(AppPermission permission);

  bool get isMicrophoneActive;

  /// Whether the running microphone gives no signal at all, as when the phone's
  /// microphone switch is off. [acoustic] is then null.
  bool get isMicrophoneSilent;
  AcousticSnapshot? get acoustic;
  AcousticWeighting get weighting;

  bool get isRefreshingEnvironment;
  DateTime? get environmentFetchedAt;

  /// The position that the outdoor data on screen was fetched for.
  LocationFix? get environmentLocation;

  /// The station that measured some of the outdoor data, if any.
  StationInfo? get environmentStation;

  /// Short, user-readable reason the last refresh failed, or null.
  String? get environmentError;

  /// Sea-level pressure in use now, and whether it came from Open-Meteo.
  double get effectiveQnhHpa;
  bool get isQnhAutomatic;

  bool get isRecording;
  TelemetrySession? get activeSession;

  /// The last finished recording, available for export.
  TelemetrySession? get lastSession;

  Future<void> initialize();

  /// App lifecycle. Backgrounding stops all sensors and the microphone, and
  /// ends any recording. Resuming restarts sensors but not the microphone.
  Future<void> onForeground();
  Future<void> onBackground();

  Future<PermissionOutcome> requestPermission(AppPermission permission);
  Future<void> openPermissionSettings();

  /// Does nothing unless microphone permission is already granted.
  Future<void> startMicrophone();
  Future<void> stopMicrophone();
  void setWeighting(AcousticWeighting weighting);
  void resetPeakHold();

  Future<void> refreshEnvironment({bool force = false});

  Future<void> updateCalibration(CalibrationProfile profile);
  Future<void> resetCalibration();

  /// Sides of the phone measured so far while the accelerometer calibration
  /// runs; null when it does not.
  Set<PhoneSide>? get motionCalibration;

  /// Whether the last accelerometer calibration ended without a usable result.
  bool get motionCalibrationFailed;

  /// Whether the calibrated accelerometer no longer reads gravity at rest.
  bool get motionCalibrationDrifted;

  /// Runs until every side has faced up at rest, then saves the correction.
  void startMotionCalibration();
  void cancelMotionCalibration();

  /// Sets manual QNH so that the current pressure yields [altitudeM].
  /// Returns false when there is no pressure reading or the result would be
  /// outside the valid QNH range.
  Future<bool> calibrateToKnownAltitude(double altitudeM);

  void startRecording();
  TelemetrySession? stopRecording();
  Future<void> exportLastSession(ExportFormat format);
}
