import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/physics/physics.dart';

const g = 9.80665;
double rad(double d) => d * math.pi / 180;

typedef Vec = ({double x, double y, double z});

/// World vector (east, north, up) in the axes of a device whose top points to
/// [heading], then has its top raised by [pitch], then is turned about its own
/// long axis by [roll] (right edge down).
Vec toDevice(Vec world, double heading, double pitch, double roll) {
  final h = rad(heading), p = rad(pitch), r = rad(roll);
  double dot(Vec axis) =>
      axis.x * world.x + axis.y * world.y + axis.z * world.z;
  final right = (x: math.cos(h), y: -math.sin(h), z: 0.0);
  final ahead = (x: math.sin(h), y: math.cos(h), z: 0.0);
  const up = (x: 0.0, y: 0.0, z: 1.0);
  Vec mix(Vec u, double a, Vec v, double b) =>
      (x: u.x * a + v.x * b, y: u.y * a + v.y * b, z: u.z * a + v.z * b);
  final yAxis = mix(ahead, math.cos(p), up, math.sin(p));
  final normal = mix(up, math.cos(p), ahead, -math.sin(p));
  final xAxis = mix(right, math.cos(r), normal, -math.sin(r));
  final zAxis = mix(normal, math.cos(r), right, math.sin(r));
  return (x: dot(xAxis), y: dot(yAxis), z: dot(zAxis));
}

double? headingAt(
  double heading,
  double pitch,
  double roll, {
  Vec field = (x: 0, y: 20, z: -45),
}) {
  final a = toDevice((x: 0, y: 0, z: g), heading, pitch, roll);
  final m = toDevice(field, heading, pitch, roll);
  return magneticHeading(ax: a.x, ay: a.y, az: a.z, mx: m.x, my: m.y, mz: m.z);
}

double angleBetween(double p, double q) => ((p - q + 540) % 360 - 180).abs();

void main() {
  test('magnitude', () {
    expect(magnitude(2, -3, 6), 7);
  });

  group('tiltAngles', () {
    void check(double x, double y, double z, double p, double r, double i) {
      final t = tiltAngles(x, y, z)!;
      expect(t.pitch, closeTo(p, 1e-9));
      expect(t.roll, closeTo(r, 1e-9));
      expect(t.inclination, closeTo(i, 1e-9));
    }

    test('rest positions', () {
      check(0, 0, g, 0, 0, 0);
      check(0, 0, -g, 0, 0, 180);
      check(0, g, 0, 90, 0, 90);
      check(0, -g, 0, -90, 0, 90);
      check(-g, 0, 0, 0, 90, 90);
    });
    test('partial tilts and signs', () {
      check(0, g * math.sin(rad(30)), g * math.cos(rad(30)), 30, 0, 30);
      check(-g * math.sin(rad(20)), 0, g * math.cos(rad(20)), 0, 20, 20);
    });
    test('null in free fall and for bad input', () {
      expect(tiltAngles(0, 0, 0), isNull);
      expect(tiltAngles(0.1, 0.2, 0.1), isNull);
      expect(tiltAngles(double.nan, 0, g), isNull);
    });
  });

  group('magneticHeading', () {
    test('flat, from literal sensor values', () {
      // North field 20, down 45. Facing east, north is to the device's left.
      double? flat(double mx, double my) =>
          magneticHeading(ax: 0, ay: 0, az: g, mx: mx, my: my, mz: -45);
      expect(flat(0, 20), closeTo(0, 1e-9));
      expect(flat(-20, 0), closeTo(90, 1e-9));
      expect(flat(0, -20), closeTo(180, 1e-9));
      expect(flat(20, 0), closeTo(270, 1e-9));
    });

    test('cardinal and other directions, flat and tilted', () {
      const attitudes = [
        (0.0, 0.0),
        (45.0, 0.0),
        (-30.0, 0.0),
        (0.0, 40.0),
        (25.0, -35.0),
        (70.0, 10.0),
      ];
      for (final heading in [0.0, 90.0, 180.0, 270.0, 33.0, 359.0]) {
        for (final (pitch, roll) in attitudes) {
          final h = headingAt(heading, pitch, roll)!;
          expect(h, inInclusiveRange(0, 360));
          expect(h, lessThan(360));
          expect(
            angleBetween(h, heading),
            lessThan(1e-6),
            reason: 'heading $heading pitch $pitch roll $roll gave $h',
          );
        }
      }
    });

    test('null when undefined', () {
      expect(headingAt(90, 90, 0), isNull, reason: 'top points up');
      expect(headingAt(0, 0, 0, field: (x: 0, y: 0, z: -50)), isNull);
      expect(headingAt(0, 0, 0, field: (x: 0, y: 0, z: 0)), isNull);
      expect(
        magneticHeading(ax: 0, ay: 0, az: 0, mx: 0, my: 20, mz: -45),
        isNull,
      );
      expect(
        magneticHeading(ax: 0, ay: 0, az: g, mx: double.nan, my: 20, mz: 0),
        isNull,
      );
    });
  });

  test('vibrationRms removes the mean', () {
    expect(vibrationRms([]), 0);
    expect(vibrationRms([g, g, g]), closeTo(0, 1e-12));
    expect(vibrationRms([g + 2, g - 2, g + 2, g - 2]), closeTo(2, 1e-12));
  });

  test('hasMagneticInterference', () {
    expect(
      [25.0, 50.0, 65.0].map(hasMagneticInterference),
      everyElement(false),
    );
    expect(
      [24.9, 65.1, 400.0, double.nan].map(hasMagneticInterference),
      everyElement(true),
    );
  });

  test('exposure value and illuminance', () {
    expect(
      exposureValue100(iso: 100, exposureSeconds: 1, aperture: 1),
      closeTo(0, 1e-12),
    );
    // Sunny 16: f/16 at 1/125 s, ISO 100 is EV 15, about 80 000 lx.
    final sunny = exposureValue100(
      iso: 100,
      exposureSeconds: 1 / 125,
      aperture: 16,
    );
    expect(sunny, closeTo(14.97, 0.01));
    expect(illuminanceFromEv100(sunny), closeTo(80000, 1));
    // Four times the ISO is two stops less light.
    expect(
      exposureValue100(iso: 400, exposureSeconds: 1 / 125, aperture: 16),
      closeTo(sunny - 2, 1e-9),
    );
    expect(illuminanceFromEv100(0), 2.5);
    expect(
      () => exposureValue100(iso: 0, exposureSeconds: 1, aperture: 1),
      throwsArgumentError,
    );
  });
}
