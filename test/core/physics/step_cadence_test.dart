import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/physics/physics.dart';

final t0 = DateTime.utc(2026);
DateTime at(double seconds) =>
    t0.add(Duration(microseconds: (seconds * 1e6).round()));

/// One step every 0.5 s, so 120 steps/min, ending at [seconds].
StepCadenceEstimator walk(double seconds) {
  final e = StepCadenceEstimator();
  for (var i = 0; i <= seconds * 2; i++) {
    e.add(1000 + i, at(i * 0.5));
  }
  return e;
}

void main() {
  test('needs two samples', () {
    final e = StepCadenceEstimator();
    expect(e.current(t0), 0);
    expect(e.add(5000, t0), isNull);
    expect(e.current(t0), 0);
    expect(e.add(5001, at(0.5)), closeTo(120, 1e-9));
  });

  test('steady walking, single and batched steps', () {
    expect(walk(30).current(at(30)), closeTo(120, 1e-9));
    final e = StepCadenceEstimator();
    double? last;
    for (var i = 0; i < 20; i++) {
      last = e.add(i * 3, at(i * 2.0));
    }
    expect(last, closeTo(90, 1e-9));
  });

  test('the window forgets an older pace', () {
    final e = walk(20);
    for (var i = 1; i <= 15; i++) {
      e.add(1040 + i, at(20.0 + i));
    }
    expect(e.current(at(35)), closeTo(60, 1e-9));
  });

  test('falls steadily to 0 when steps stop', () {
    final e = walk(20);
    var previous = e.current(at(20));
    for (var s = 20.5; s <= 31; s += 0.5) {
      final now = e.current(at(s));
      expect(now, lessThanOrEqualTo(previous + 1e-9));
      previous = now;
    }
    expect(e.current(at(25)), inExclusiveRange(0, 100));
    expect(e.current(at(31)), 0);
  });

  test('an unchanged counter does not count as walking', () {
    final e = walk(20);
    for (var s = 21; s <= 31; s++) {
      e.add(1040, at(s.toDouble()));
    }
    expect(e.current(at(31)), 0);
  });

  test('a counter reset starts again', () {
    final e = walk(10);
    expect(e.add(3, at(10.5)), isNull);
    expect(e.add(4, at(11)), closeTo(120, 1e-9));
  });

  test('duplicate timestamps', () {
    final e = StepCadenceEstimator();
    expect(e.add(10, t0), isNull);
    expect(e.add(12, t0), isNull);
    expect(e.add(13, at(0.5)), closeTo(120, 1e-9));
    expect(e.add(14, at(0.5)), closeTo(240, 1e-9));
    expect(e.add(14, at(0.5)), closeTo(240, 1e-9));
  });

  test('a clock moved back starts again', () {
    final e = walk(10);
    expect(e.add(1021, at(-3600)), isNull);
    expect(e.add(1022, at(-3599.5)), closeTo(120, 1e-9));
  });

  test('reset', () {
    final e = walk(10)..reset();
    expect(e.current(at(10)), 0);
    expect(e.add(1, at(10)), isNull);
  });
}
