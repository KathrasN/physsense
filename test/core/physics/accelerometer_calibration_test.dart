import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';

void main() {
  const g = 9.80665;
  const offset = (x: 0.3, y: -0.4, z: 0.78);
  const gain = (x: 1.02, y: 0.98, z: 1.01);

  /// What a faulty sensor reads when gravity points along a true direction.
  ({double x, double y, double z}) raw(double x, double y, double z) {
    final n = math.sqrt(x * x + y * y + z * z);
    return (
      x: x / n * g * gain.x + offset.x,
      y: y / n * g * gain.y + offset.y,
      z: z / n * g * gain.z + offset.z,
    );
  }

  final tilted = [
    raw(0.1, 0.05, 1),
    raw(-0.08, 0.1, -1),
    raw(0.1, 1, -0.05),
    raw(0.02, -1, 0.12),
    raw(1, 0.1, 0.05),
    raw(-1, 0.04, -0.1),
  ];

  test('recovers offset and scale from positions that are not square', () {
    final c = AccelerometerCorrection.solve(tilted)!;
    expect(c.offset.x, closeTo(offset.x, 1e-6));
    expect(c.offset.y, closeTo(offset.y, 1e-6));
    expect(c.offset.z, closeTo(offset.z, 1e-6));
    expect(c.scale.x, closeTo(1 / gain.x, 1e-6));
    final p = raw(1, 2, 3);
    final fixed = c.apply(p.x, p.y, p.z);
    expect(magnitude(fixed.x, fixed.y, fixed.z), closeTo(g, 1e-6));
  });

  test('refuses too few, repeated or absurd positions', () {
    expect(AccelerometerCorrection.solve(tilted.sublist(1)), isNull);
    expect(AccelerometerCorrection.solve(List.filled(6, tilted.first)), isNull);
    expect(
      AccelerometerCorrection.solve([
        for (final p in tilted) (x: p.x * 2, y: p.y * 2, z: p.z * 2),
      ]),
      isNull,
    );
  });

  test('a moving or slanted phone is not captured', () {
    final calibrator = AccelerometerCalibrator();
    final start = DateTime.utc(2026);
    for (var i = 0; i < 200; i++) {
      final t = start.add(Duration(milliseconds: 20 * i));
      expect(calibrator.add(0, 0, g + (i.isEven ? 1 : -1), t), isNull);
    }
    for (var i = 200; i < 400; i++) {
      final t = start.add(Duration(milliseconds: 20 * i));
      expect(calibrator.add(0, 6.9, 6.9, t), isNull);
    }
    expect(calibrator.captured, isEmpty);
  });

  test('survives storage, and bad stored values are ignored', () {
    final profile = CalibrationProfile(
      accelerometer: AccelerometerCorrection.solve(tilted),
    );
    final loaded = CalibrationProfile.fromJson(profile.toJson());
    expect(loaded.accelerometer!.toJson(), profile.accelerometer!.toJson());
    for (final bad in [
      null,
      'x',
      <Object?>[1, 2],
      <Object?>[0, 0, 0, 1, 1, '1'],
      <Object?>[9, 0, 0, 1, 1, 1],
      <Object?>[0, 0, 0, 0, 1, 1],
    ]) {
      expect(
        CalibrationProfile.fromJson({'accelerometer': bad}).accelerometer,
        isNull,
      );
    }
  });
}
