import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:phys_sense/core/services/permission_service.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';

void main() {
  late PermissionStatus status;
  late LocationPermission location;
  late List<Permission> checked;
  late List<Permission> requested;
  late HandlerPermissionService service;

  setUp(() {
    status = PermissionStatus.granted;
    location = LocationPermission.denied;
    checked = [];
    requested = [];
    service = HandlerPermissionService(
      checkStatus: (p) async {
        checked.add(p);
        return status;
      },
      requestStatus: (p) async {
        requested.add(p);
        return status;
      },
      openSettingsPage: () async => true,
      checkLocation: () async => location,
    );
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('check never requests', () async {
    for (final p in AppPermission.values) {
      await service.check(p);
    }
    expect(requested, isEmpty);
    expect(checked, hasLength(AppPermission.values.length));
  });

  test('asks for the right platform permission', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    for (final p in AppPermission.values) {
      await service.request(p);
    }
    expect(requested, [
      Permission.locationWhenInUse,
      Permission.microphone,
      Permission.activityRecognition,
      Permission.camera,
    ]);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await service.request(AppPermission.activityRecognition);
    expect(requested.last, Permission.sensors);
  });

  const outcomes = {
    PermissionStatus.granted: PermissionOutcome.granted,
    PermissionStatus.limited: PermissionOutcome.granted,
    PermissionStatus.provisional: PermissionOutcome.granted,
    PermissionStatus.denied: PermissionOutcome.denied,
    PermissionStatus.permanentlyDenied: PermissionOutcome.permanentlyDenied,
    PermissionStatus.restricted: PermissionOutcome.permanentlyDenied,
  };
  outcomes.forEach((from, to) {
    test('$from becomes $to', () async {
      status = from;
      expect(await service.check(AppPermission.microphone), to);
      expect(await service.request(AppPermission.microphone), to);
    });
  });

  test('Android approximate location counts as granted', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    status = PermissionStatus.denied;
    expect(
      await service.check(AppPermission.location),
      PermissionOutcome.denied,
    );
    location = LocationPermission.whileInUse;
    expect(
      await service.check(AppPermission.location),
      PermissionOutcome.granted,
    );
    expect(await service.check(AppPermission.camera), PermissionOutcome.denied);
  });

  test('requests run one at a time, even after an error', () async {
    final gates = [
      Completer<PermissionStatus>(),
      Completer<PermissionStatus>(),
    ];
    var started = 0;
    service = HandlerPermissionService(
      requestStatus: (_) => gates[started++].future,
    );
    final first = service.request(AppPermission.microphone);
    final second = service.request(AppPermission.camera);
    final firstFails = expectLater(first, throwsStateError);
    await pumpEventQueue();
    expect(started, 1);
    gates[0].completeError(StateError('platform'));
    await firstFails;
    await pumpEventQueue();
    expect(started, 2);
    gates[1].complete(PermissionStatus.granted);
    expect(await second, PermissionOutcome.granted);
  });

  test('openSettings', () async {
    expect(await service.openSettings(), isTrue);
  });
}
