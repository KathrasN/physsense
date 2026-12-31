import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../models/models.dart';
import '../physics/air_quality.dart';
import 'service_interfaces.dart';

/// Continuous foreground positions, keeping the best recent one.
///
/// Android uses the app's own channel, and browsers their own stream, because geolocator does not say whether
/// a height is above sea level or above the GPS ellipsoid. Neither platform
/// path can open a system dialog.
class PlatformLocationService implements LocationService {
  PlatformLocationService({
    GeolocatorPlatform? platform,
    this._nativeStream,
    this._browserStream,
    this._clock = DateTime.now,
  }) : _injected = platform;

  /// Good enough to stop waiting: outdoor data needs far less.
  static const double goodAccuracyM = 50;

  /// How long to wait for a good fix before taking the best one so far.
  static const Duration settleTime = Duration(seconds: 8);
  static const Duration timeLimit = Duration(seconds: 20);

  /// A fix older than this gives way to any newer one.
  static const Duration _bestFor = Duration(seconds: 10);
  static const Duration _reusableFor = Duration(seconds: 30);
  static const Duration _reopenAfter = Duration(seconds: 5);

  static const EventChannel _channel = EventChannel(
    'com.physsense.phys_sense/location',
  );

  final GeolocatorPlatform? _injected;
  final Stream<Object?> Function()? _nativeStream;
  final Stream<Object?> Function()? _browserStream;
  final DateTime Function() _clock;

  GeolocatorPlatform get _geolocator =>
      _injected ?? GeolocatorPlatform.instance;

  StreamSubscription<LocationFix?>? _source;
  Timer? _reopen;
  LocationFix? _best;

  late final StreamController<LocationFix> _fixes =
      StreamController<LocationFix>.broadcast(
        onListen: _open,
        onCancel: _close,
      );

  @override
  Stream<LocationFix> watch() => _fixes.stream;

  @override
  Future<LocationFix?> currentFix() async {
    try {
      final permission = await _geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      if (!await _geolocator.isLocationServiceEnabled()) return null;
    } on Object {
      return null;
    }
    final known = _best;
    if (known != null &&
        _isGood(known) &&
        _clock().difference(known.timestamp) <= _reusableFor) {
      return known;
    }
    final result = Completer<LocationFix?>();
    LocationFix? seen;
    void finish(LocationFix? fix) {
      if (!result.isCompleted) result.complete(fix);
    }

    final subscription = watch().listen((fix) {
      seen = fix;
      if (_isGood(fix)) finish(fix);
    });
    final settle = Timer(settleTime, () {
      if (seen != null) finish(seen);
    });
    final limit = Timer(timeLimit, () => finish(seen));
    // After the settling time any fix will do.
    final late = Stream<void>.periodic(const Duration(seconds: 1)).listen((_) {
      if (!settle.isActive && seen != null) finish(seen);
    });
    try {
      return await result.future;
    } finally {
      settle.cancel();
      limit.cancel();
      unawaited(late.cancel());
      unawaited(subscription.cancel());
    }
  }

  static bool _isGood(LocationFix fix) =>
      (fix.accuracyM ?? double.infinity) <= goodAccuracyM;

  void _open() {
    _reopen?.cancel();
    final Stream<LocationFix?> source;
    if (_browserStream case final open?) {
      source = open().map(_fromNative);
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      source = (_nativeStream?.call() ?? _channel.receiveBroadcastStream()).map(
        _fromNative,
      );
    } else {
      source = _geolocator
          .getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.best,
            ),
          )
          .map(_fromPosition);
    }
    _source = source.listen(
      _onFix,
      onError: (Object _) => _retryLater(),
      onDone: _retryLater,
    );
  }

  /// Location may have been switched off for a moment.
  void _retryLater() {
    unawaited(_source?.cancel());
    _source = null;
    _reopen?.cancel();
    if (_fixes.hasListener) _reopen = Timer(_reopenAfter, _open);
  }

  void _close() {
    _reopen?.cancel();
    _reopen = null;
    unawaited(_source?.cancel());
    _source = null;
    _best = null;
  }

  void _onFix(LocationFix? fix) {
    if (fix == null) return;
    final best = _best;
    if (best != null && !_replaces(fix, best)) return;
    _best = fix;
    _fixes.add(fix);
  }

  static bool _replaces(LocationFix fix, LocationFix best) {
    final age = fix.timestamp.difference(best.timestamp);
    if (age.isNegative) return false;
    if (age >= _bestFor) return true;
    final accuracy = fix.accuracyM ?? double.infinity;
    final bestAccuracy = best.accuracyM ?? double.infinity;
    if (accuracy <= bestAccuracy * 1.5) return true;
    // The phone has clearly moved out of the older circle.
    final moved =
        kilometresBetween(
          fix.latitude,
          fix.longitude,
          best.latitude,
          best.longitude,
        ) *
        1000;
    return moved > accuracy + bestAccuracy;
  }

  static double? _finite(Object? v) =>
      v is num && v.isFinite ? v.toDouble() : null;
  static double? _positive(Object? v) {
    final d = _finite(v);
    return d == null || d <= 0 ? null : d;
  }

  static LocationFix? _fromNative(Object? event) {
    if (event is! Map<Object?, Object?>) return null;
    final latitude = _finite(event['latitude']);
    final longitude = _finite(event['longitude']);
    final time = event['timestamp'];
    if (latitude == null || longitude == null || time is! int) return null;
    final altitude = _finite(event['altitude']);
    return LocationFix(
      latitude: latitude,
      longitude: longitude,
      accuracyM: _positive(event['accuracy']),
      timestamp: DateTime.fromMillisecondsSinceEpoch(time),
      altitudeM: altitude,
      verticalAccuracyM: altitude == null
          ? null
          : _positive(event['verticalAccuracy']),
      altitudeIsMsl: altitude != null && event['altitudeIsMsl'] == true,
      declinationDeg: _finite(event['declination']),
    );
  }

  static LocationFix? _fromPosition(Position p) {
    if (!p.latitude.isFinite || !p.longitude.isFinite) return null;
    final hasAltitude = p.hasAltitude && p.altitude.isFinite;
    return LocationFix(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracyM: _positive(p.accuracy),
      timestamp: p.timestamp,
      altitudeM: hasAltitude ? p.altitude : null,
      verticalAccuracyM: hasAltitude ? _positive(p.altitudeAccuracy) : null,
      // Core Location altitude is always above mean sea level.
      altitudeIsMsl: hasAltitude,
    );
  }
}
