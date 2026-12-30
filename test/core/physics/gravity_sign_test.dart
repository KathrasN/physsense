import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/physics/physics.dart';

void main() {
  // Lying flat, upright, on its right edge, face down.
  const poses = [
    (beta: 0.0, gamma: 0.0, x: 0.0, y: 0.0, z: 9.8),
    (beta: 90.0, gamma: 0.0, x: 0.0, y: 9.8, z: 0.0),
    (beta: 0.0, gamma: 90.0, x: -9.8, y: 0.0, z: 0.0),
    (beta: 180.0, gamma: 0.0, x: 0.0, y: 0.0, z: -9.8),
  ];

  test('finds the sign in every pose, whatever it assumed at first', () {
    for (final p in poses) {
      for (final sent in [1.0, -1.0]) {
        for (final initial in [1.0, -1.0]) {
          final sign = GravitySign(initial: initial)
            ..setOrientation(p.beta, p.gamma);
          var s = 0.0;
          for (var i = 0; i < 5; i++) {
            s = sign.add(p.x * sent, p.y * sent, p.z * sent);
          }
          expect(s, sent, reason: '$p sent $sent assumed $initial');
        }
      }
    }
  });

  test('keeps the assumption without angles, and ignores a jolt', () {
    expect(GravitySign(initial: -1).add(0, 0, -9.8), -1);
    final sign = GravitySign(initial: 1)..setOrientation(0, 0);
    for (var i = 0; i < 50; i++) {
      sign.add(0, 0, -9.8);
    }
    expect(sign.add(0, 0, 40), -1);
    expect(sign.add(0, 0, 0), -1);
  });

  test('heading of the top of the phone', () {
    expect(headingFromAngles(0, 0), 0);
    // Alpha counts anticlockwise.
    expect(headingFromAngles(90, 0), 270);
    expect(headingFromAngles(270, 60), 90);
    // Tipped past upright, the top points the other way.
    expect(headingFromAngles(0, 120), 180);
    expect(headingFromAngles(10, 90), isNull);
  });
}
