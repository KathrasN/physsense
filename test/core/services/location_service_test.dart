import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/location_service.dart';

final DateTime start = DateTime.utc(2026, 1, 1, 12);

class FakeGeolocator extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  bool enabled = true;
  int prompts = 0;
  Stream<Position> Function() positions = () => const Stream.empty();

  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    prompts++;
    return permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positions();
}

void main() {
  late FakeGeolocator geo;
  late int opened;
  // ignore: close_sinks
  late StreamController<Object?> native;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    geo = FakeGeolocator();
    opened = 0;
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  void run(
    void Function(
      FakeAsync async,
      PlatformLocationService service,
      void Function(double accuracy, {double latitude, double? altitude}) send,
    )
    body,
  ) => fakeAsync((async) {
    DateTime now() => start.add(async.elapsed);
    final service = PlatformLocationService(
      platform: geo,
      clock: now,
      nativeStream: () {
        opened++;
        native = StreamController<Object?>(sync: true);
        return native.stream;
      },
    );
    body(async, service, (accuracy, {latitude = 28.61, altitude}) {
      native.add({
        'latitude': latitude,
        'longitude': 77.21,
        'accuracy': accuracy,
        'altitude': altitude,
        'verticalAccuracy': altitude == null ? null : 4.0,
        'altitudeIsMsl': altitude != null,
        'declination': 1.0,
        'timestamp': now().millisecondsSinceEpoch,
      });
      async.flushMicrotasks();
    });
    expect(async.pendingTimers, isEmpty);
  });

  test('never asks, and gives nothing without permission or location', () {
    run((async, service, send) {
      LocationFix? fix;
      var done = 0;
      void ask() {
        unawaited(
          service.currentFix().then((f) {
            fix = f;
            done++;
          }),
        );
        async.flushMicrotasks();
      }

      geo.permission = LocationPermission.denied;
      ask();
      geo
        ..permission = LocationPermission.whileInUse
        ..enabled = false;
      ask();
      expect(done, 2);
      expect(fix, isNull);
      expect(opened, 0);
      expect(geo.prompts, 0);
    });
  });

  test('waits for a good fix instead of taking the first', () {
    run((async, service, send) {
      LocationFix? fix;
      unawaited(service.currentFix().then((f) => fix = f));
      async.flushMicrotasks();
      send(1500);
      async.elapse(const Duration(seconds: 2));
      expect(fix, isNull);
      send(12, altitude: 216);
      expect(fix!.accuracyM, 12);
      expect(fix!.altitudeM, 216);
      expect(fix!.altitudeIsMsl, isTrue);
      expect(fix!.verticalAccuracyM, 4);
      expect(fix!.declinationDeg, 1);
      expect(native.hasListener, isFalse, reason: 'released');
    });
  });

  test('settles for a coarse fix after eight seconds', () {
    run((async, service, send) {
      LocationFix? fix;
      unawaited(service.currentFix().then((f) => fix = f));
      async.flushMicrotasks();
      send(900);
      async.elapse(const Duration(seconds: 7));
      expect(fix, isNull);
      async.elapse(const Duration(seconds: 2));
      expect(fix!.accuracyM, 900);
    });
  });

  test('gives up after twenty seconds', () {
    run((async, service, send) {
      var done = false;
      unawaited(
        service.currentFix().then((f) {
          expect(f, isNull);
          done = true;
        }),
      );
      async.elapse(const Duration(seconds: 21));
      expect(done, isTrue);
    });
  });

  test('ignores a much worse fix unless it is newer by 10 s or far away', () {
    run((async, service, send) {
      final seen = <double?>[];
      final subscription = service.watch().listen((f) => seen.add(f.accuracyM));
      send(10);
      async.elapse(const Duration(seconds: 2));
      send(200);
      send(12);
      send(300, latitude: 28.7);
      async.elapse(const Duration(seconds: 11));
      send(900);
      expect(seen, [10, 12, 300, 900]);
      unawaited(subscription.cancel());
      async.flushMicrotasks();
    });
  });

  test('reopens after an error, and ignores malformed events', () {
    run((async, service, send) {
      var fixes = 0;
      final subscription = service.watch().listen((_) => fixes++);
      native
        ..add('junk')
        ..add({'latitude': double.nan, 'longitude': 1.0, 'timestamp': 1})
        ..addError(StateError('off'));
      async.elapse(const Duration(seconds: 6));
      expect(opened, 2);
      send(20);
      expect(fixes, 1);
      unawaited(subscription.cancel());
      async.flushMicrotasks();
    });
  });

  test('iOS altitude is mean sea level, and zero is not made up', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    Position position({required bool hasAltitude}) => Position(
      latitude: 28.61,
      longitude: 77.21,
      timestamp: start,
      accuracy: 10,
      altitude: hasAltitude ? 120 : 0,
      altitudeAccuracy: hasAltitude ? 4 : 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
      hasAltitude: hasAltitude,
    );
    for (final hasAltitude in [true, false]) {
      geo.positions = () => Stream.value(position(hasAltitude: hasAltitude));
      run((async, service, send) {
        LocationFix? fix;
        unawaited(service.currentFix().then((f) => fix = f));
        async.flushMicrotasks();
        expect(fix!.altitudeM, hasAltitude ? 120 : null);
        expect(fix!.altitudeIsMsl, hasAltitude);
        expect(fix!.declinationDeg, isNull);
      });
    }
  });
}
