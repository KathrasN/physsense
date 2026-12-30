import 'dart:math' as math;

/// Steps per minute from a cumulative step counter.
class StepCadenceEstimator {
  static const Duration _window = Duration(seconds: 10);

  /// A pause this long after the last step is still ordinary walking.
  static const Duration _grace = Duration(seconds: 2);

  final List<({DateTime time, int total})> _steps = [];

  /// Records a counter value. Returns the cadence at [t], or null until two
  /// different counts at different times are known.
  ///
  /// A counter or clock that goes backwards starts a new baseline.
  double? add(int totalSteps, DateTime t) {
    final sample = (time: t, total: totalSteps);
    if (_steps.isNotEmpty) {
      final last = _steps.last;
      if (totalSteps < last.total || t.isBefore(last.time)) {
        _steps.clear();
      } else if (t == last.time) {
        _steps.removeLast();
      }
    }
    if (_steps.isEmpty || totalSteps > _steps.last.total) _steps.add(sample);
    _steps.removeRange(0, _firstInWindow(t));
    return _steps.length < 2 ? null : current(t);
  }

  /// Cadence at [now]; falls to 0 over the window once steps stop.
  double current(DateTime now) {
    final first = _firstInWindow(now);
    if (_steps.length - first < 2) return 0;
    final from = _steps[first];
    final to = _steps.last;
    final idle = now.difference(to.time) - _grace;
    final micros =
        to.time.difference(from.time).inMicroseconds +
        math.max(0, idle.inMicroseconds);
    return (to.total - from.total) * Duration.microsecondsPerMinute / micros;
  }

  void reset() => _steps.clear();

  int _firstInWindow(DateTime now) {
    final cutoff = now.subtract(_window);
    var i = 0;
    while (i < _steps.length && _steps[i].time.isBefore(cutoff)) {
      i++;
    }
    return i;
  }
}
