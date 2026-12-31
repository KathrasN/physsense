import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';

void main() {
  const custom = CalibrationProfile(
    micTrimDb: -4.5,
    micReference: MicReference.phoneOrWatch,
    setupDone: true,
    qnhPressureHpa: 998.2,
    useAutoQnh: false,
    unitSystem: UnitSystem.imperial,
    enableCameraLuxProxy: true,
    acknowledgedDisclaimer: true,
  );
  final defaults = const CalibrationProfile().toJson();

  test('survives a round trip through JSON text', () {
    final json =
        jsonDecode(jsonEncode(custom.toJson())) as Map<String, Object?>;
    final p = CalibrationProfile.fromJson(json);
    expect(p.micTrimDb, -4.5);
    expect(p.micReference, MicReference.phoneOrWatch);
    expect(p.setupDone, isTrue);
    expect(p.qnhPressureHpa, 998.2);
    expect(p.useAutoQnh, isFalse);
    expect(p.unitSystem, UnitSystem.imperial);
    expect(p.enableCameraLuxProxy, isTrue);
    expect(p.acknowledgedDisclaimer, isTrue);
  });

  test('empty JSON gives the defaults', () {
    final p = CalibrationProfile.fromJson({});
    expect(p.micTrimDb, 0);
    expect(p.micReference, MicReference.meter);
    expect(p.setupDone, isFalse);
    expect(p.qnhPressureHpa, 1013.25);
    expect(p.useAutoQnh, isTrue);
    expect(p.unitSystem, UnitSystem.metric);
    expect(p.enableCameraLuxProxy, isFalse);
    expect(p.acknowledgedDisclaimer, isFalse);
  });

  test('mistyped fields fall back to defaults', () {
    final p = CalibrationProfile.fromJson({
      'micTrimDb': 'loud',
      'micReference': 7,
      'qnhPressureHpa': null,
      'useAutoQnh': 1,
      'unitSystem': 'furlongs',
      'enableCameraLuxProxy': 'true',
      'acknowledgedDisclaimer': <Object?>[],
    });
    expect(p.toJson(), defaults);
  });

  test('out-of-range and non-finite numbers fall back to defaults', () {
    for (final (mic, qnh) in [
      (40.1, 1085.1),
      (-40.1, 869.9),
      (double.nan, double.nan),
      (double.infinity, double.negativeInfinity),
    ]) {
      final p = CalibrationProfile.fromJson({
        'micTrimDb': mic,
        'qnhPressureHpa': qnh,
      });
      expect(p.toJson(), defaults);
    }
  });

  test('one bad field does not discard the others; ints and limits pass', () {
    final p = CalibrationProfile.fromJson({
      'micTrimDb': 40,
      'qnhPressureHpa': 'x',
      'unitSystem': 'imperial',
    });
    expect(p.micTrimDb, 40.0);
    expect(p.qnhPressureHpa, 1013.25);
    expect(p.unitSystem, UnitSystem.imperial);
  });

  test('copyWith changes only what is given', () {
    final p = custom.copyWith(micTrimDb: 3);
    expect(p.toJson(), {...custom.toJson(), 'micTrimDb': 3.0});
  });
}
