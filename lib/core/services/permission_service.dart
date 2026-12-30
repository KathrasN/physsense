import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import 'service_interfaces.dart';

typedef PermissionCall = Future<PermissionStatus> Function(Permission);

class HandlerPermissionService implements PermissionService {
  HandlerPermissionService({
    PermissionCall? checkStatus,
    PermissionCall? requestStatus,
    Future<bool> Function()? openSettingsPage,
    Future<LocationPermission> Function()? checkLocation,
  }) : _checkStatus = checkStatus ?? ((p) => p.status),
       _requestStatus = requestStatus ?? ((p) => p.request()),
       _openSettingsPage = openSettingsPage ?? openAppSettings,
       _checkLocation = checkLocation ?? Geolocator.checkPermission;

  final PermissionCall _checkStatus;
  final PermissionCall _requestStatus;
  final Future<bool> Function() _openSettingsPage;
  final Future<LocationPermission> Function() _checkLocation;
  Future<void> _lastRequest = Future.value();

  /// On Android a permanent denial is only known from [request]; this then
  /// reports it as denied.
  @override
  Future<PermissionOutcome> check(AppPermission permission) =>
      _resolve(permission, _checkStatus);

  /// Requests run one at a time, because the plugin rejects overlapping ones.
  @override
  Future<PermissionOutcome> request(AppPermission permission) {
    final result = _lastRequest.then(
      (_) => _resolve(permission, _requestStatus),
    );
    _lastRequest = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<bool> openSettings() => _openSettingsPage();

  Future<PermissionOutcome> _resolve(
    AppPermission permission,
    PermissionCall call,
  ) async {
    final outcome = _outcome(await call(_platformPermission(permission)));
    // With only approximate location granted on Android, permission_handler
    // reports a denial. Approximate is enough here.
    if (permission == AppPermission.location &&
        outcome != PermissionOutcome.granted &&
        defaultTargetPlatform == TargetPlatform.android) {
      final location = await _checkLocation();
      if (location == LocationPermission.whileInUse ||
          location == LocationPermission.always) {
        return PermissionOutcome.granted;
      }
    }
    return outcome;
  }

  static Permission _platformPermission(AppPermission permission) =>
      switch (permission) {
        AppPermission.location => Permission.locationWhenInUse,
        AppPermission.microphone => Permission.microphone,
        AppPermission.camera => Permission.camera,
        // Core Motion authorization is called "sensors" by the plugin.
        AppPermission.activityRecognition =>
          defaultTargetPlatform == TargetPlatform.iOS
              ? Permission.sensors
              : Permission.activityRecognition,
      };

  static PermissionOutcome _outcome(PermissionStatus status) =>
      switch (status) {
        PermissionStatus.granted ||
        PermissionStatus.limited ||
        PermissionStatus.provisional => PermissionOutcome.granted,
        PermissionStatus.denied => PermissionOutcome.denied,
        // Restricted: no prompt can be shown, only Settings may help.
        PermissionStatus.permanentlyDenied ||
        PermissionStatus.restricted => PermissionOutcome.permanentlyDenied,
      };
}
