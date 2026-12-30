import 'dart:collection';
import 'dart:math' as math;

const double _standardGravity = 9.80665;

/// Per-axis offset and scale: corrected = (raw - offset) * scale.
class AccelerometerCorrection {
  const AccelerometerCorrection({required this.offset, required this.scale});

  final ({double x, double y, double z}) offset;
  final ({double x, double y, double z}) scale;

  /// Limits beyond which the measurement, not the sensor, is wrong.
  static const double maxOffset = 3;
  static const double maxScaleError = 0.15;

  ({double x, double y, double z}) apply(double x, double y, double z) => (
    x: (x - offset.x) * scale.x,
    y: (y - offset.y) * scale.y,
    z: (z - offset.z) * scale.z,
  );

  bool get isPlausible =>
      [offset.x, offset.y, offset.z].every((v) => v.abs() <= maxOffset) &&
      [scale.x, scale.y, scale.z].every((v) => (v - 1).abs() <= maxScaleError);

  List<double> toJson() => [
    offset.x,
    offset.y,
    offset.z,
    scale.x,
    scale.y,
    scale.z,
  ];

  /// Null for anything malformed or implausible.
  static AccelerometerCorrection? fromJson(Object? json) {
    if (json is! List<Object?> || json.length != 6) return null;
    final v = [
      for (final e in json)
        if (e is num && e.isFinite) e.toDouble(),
    ];
    if (v.length != 6) return null;
    final result = AccelerometerCorrection(
      offset: (x: v[0], y: v[1], z: v[2]),
      scale: (x: v[3], y: v[4], z: v[5]),
    );
    return result.isPlausible ? result : null;
  }

  /// Fits the ellipsoid A x² + B y² + C z² + D x + E y + F z = 1, on which the
  /// resting readings of a phone lie, and turns it into a sphere of radius g.
  /// The phone need not be exactly level in any position. Null when the
  /// positions do not determine the answer or it is implausible.
  static AccelerometerCorrection? solve(
    List<({double x, double y, double z})> resting,
  ) {
    if (resting.length < 6) return null;
    // Least squares through the normal equations. Dividing by g keeps the
    // squared and linear terms of similar size.
    final m = List.generate(6, (_) => List<double>.filled(7, 0));
    for (final p in resting) {
      final x = p.x / _standardGravity;
      final y = p.y / _standardGravity;
      final z = p.z / _standardGravity;
      final row = [x * x, y * y, z * z, x, y, z];
      for (var i = 0; i < 6; i++) {
        for (var j = 0; j < 6; j++) {
          m[i][j] += row[i] * row[j];
        }
        m[i][6] += row[i];
      }
    }
    final v = _solveLinear(m);
    if (v == null || v[0] <= 0 || v[1] <= 0 || v[2] <= 0) return null;
    final centre = [for (var i = 0; i < 3; i++) -v[i + 3] / (2 * v[i])];
    var k = 1.0;
    for (var i = 0; i < 3; i++) {
      k += v[i] * centre[i] * centre[i];
    }
    final s = [for (var i = 0; i < 3; i++) math.sqrt(v[i] / k)];
    final result = AccelerometerCorrection(
      offset: (
        x: centre[0] * _standardGravity,
        y: centre[1] * _standardGravity,
        z: centre[2] * _standardGravity,
      ),
      scale: (x: s[0], y: s[1], z: s[2]),
    );
    return result.isPlausible ? result : null;
  }

  /// Gaussian elimination with partial pivoting on an n by n+1 matrix.
  static List<double>? _solveLinear(List<List<double>> m) {
    final n = m.length;
    for (var c = 0; c < n; c++) {
      var pivot = c;
      for (var r = c + 1; r < n; r++) {
        if (m[r][c].abs() > m[pivot][c].abs()) pivot = r;
      }
      if (!(m[pivot][c].abs() > 1e-6)) return null;
      final swapped = m[c];
      m[c] = m[pivot];
      m[pivot] = swapped;
      for (var r = 0; r < n; r++) {
        if (r == c) continue;
        final f = m[r][c] / m[c][c];
        for (var k = c; k <= n; k++) {
          m[r][k] -= f * m[c][k];
        }
      }
    }
    return [for (var i = 0; i < n; i++) m[i][n] / m[i][i]];
  }
}

/// The side of the phone that points up.
enum PhoneSide { screen, back, top, bottom, right, left }

/// Collects one resting average for each side of the phone.
class AccelerometerCalibrator {
  static const Duration _window = Duration(milliseconds: 1500);
  static const int _minSamples = 15;
  static const double _maxSpread = 0.15;

  /// Cosine of about 25°, how far from square a position may be.
  static const double _minAlignment = 0.9;

  final Map<PhoneSide, ({double x, double y, double z})> _resting = {};
  final Queue<({DateTime at, List<double> v})> _recent = Queue();

  Set<PhoneSide> get captured => _resting.keys.toSet();
  bool get isComplete => _resting.length == PhoneSide.values.length;

  /// Takes a raw sample. Returns the side it completed, if any.
  PhoneSide? add(double x, double y, double z, DateTime now) {
    if (_recent.isNotEmpty && now.isBefore(_recent.last.at)) _recent.clear();
    _recent.add((at: now, v: [x, y, z]));
    while (now.difference(_recent.first.at) > _window) {
      _recent.removeFirst();
    }
    if (_recent.length < _minSamples ||
        now.difference(_recent.first.at) < _window * 0.9) {
      return null;
    }
    final mean = [0.0, 0.0, 0.0];
    for (final s in _recent) {
      for (var i = 0; i < 3; i++) {
        mean[i] += s.v[i] / _recent.length;
      }
    }
    var spread = 0.0;
    for (final s in _recent) {
      for (var i = 0; i < 3; i++) {
        spread += math.pow(s.v[i] - mean[i], 2) / _recent.length;
      }
    }
    if (math.sqrt(spread) > _maxSpread) return null;
    final side = _sideOf(mean);
    if (side == null || _resting.containsKey(side)) return null;
    _resting[side] = (x: mean[0], y: mean[1], z: mean[2]);
    _recent.clear();
    return side;
  }

  AccelerometerCorrection? solve() =>
      isComplete ? AccelerometerCorrection.solve([..._resting.values]) : null;

  static PhoneSide? _sideOf(List<double> v) {
    final length = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
    if (length < 5) return null;
    const positive = [PhoneSide.right, PhoneSide.top, PhoneSide.screen];
    const negative = [PhoneSide.left, PhoneSide.bottom, PhoneSide.back];
    for (var i = 0; i < 3; i++) {
      if (v[i].abs() / length >= _minAlignment) {
        return v[i] > 0 ? positive[i] : negative[i];
      }
    }
    return null;
  }
}
