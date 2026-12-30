import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:web/web.dart' as web;

import '../../core/services/service_interfaces.dart';

/// Answers the two questions that the location service asks before it starts.
class WebGeolocator extends GeolocatorPlatform {
  WebGeolocator(this._permissions);
  final PermissionService _permissions;

  @override
  Future<LocationPermission> checkPermission() async =>
      await _permissions.check(AppPermission.location) ==
          PermissionOutcome.granted
      ? LocationPermission.whileInUse
      : LocationPermission.denied;

  /// Browsers do not say; a position simply fails to arrive.
  @override
  Future<bool> isLocationServiceEnabled() async => true;
}

/// Positions in the form of the native `location` channel.
Stream<Object?> watchBrowserPosition() => Stream<Object?>.multi((controller) {
  final geolocation = web.window.navigator.geolocation;
  // The standard asks for height above the ellipsoid, but Safari on iPhone
  // passes on Core Location's, which is above sea level.
  final isMsl = defaultTargetPlatform == TargetPlatform.iOS;
  final id = geolocation.watchPosition(
    ((web.GeolocationPosition position) {
      final c = position.coords;
      controller.add({
        'latitude': c.latitude,
        'longitude': c.longitude,
        'accuracy': c.accuracy,
        'altitude': c.altitude,
        'verticalAccuracy': c.altitudeAccuracy,
        'altitudeIsMsl': isMsl,
        'timestamp': position.timestamp.toInt(),
      });
    }).toJS,
    ((web.GeolocationPositionError error) => controller.addError(
      StateError('No position (${error.code})'),
    )).toJS,
    web.PositionOptions(enableHighAccuracy: true, maximumAge: 5000),
  );
  controller.onCancel = () => geolocation.clearWatch(id);
});
