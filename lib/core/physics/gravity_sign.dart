import 'dart:math' as math;

/// Works out which way a browser counts acceleration.
///
/// The standard says that a phone lying face up reads z = +9.8. Safari on
/// iPhone sends the opposite sign. The orientation angles mean the same
/// everywhere, so comparing the two settles it without guessing by browser.
class GravitySign {
  /// [initial] is used until the first angles arrive.
  GravitySign({required double initial}) : _sign = initial;

  double _sign;
  double _agreement = 0;
  ({double x, double y, double z})? _up;

  /// Angles of a `deviceorientation` event, in degrees.
  void setOrientation(double beta, double gamma) =>
      _up = upFromAngles(beta, gamma);

  /// Multiply an acceleration that includes gravity by this.
  double add(double x, double y, double z) {
    final up = _up;
    final length = math.sqrt(x * x + y * y + z * z);
    if (up == null || length < 1) return _sign;
    // Remembers about ten samples, so that a jolt cannot flip the sign.
    _agreement = _agreement * 0.9 + (x * up.x + y * up.y + z * up.z) / length;
    if (_agreement.abs() > 1) _sign = _agreement.sign;
    return _sign;
  }

  /// Direction away from the ground, in the phone's own axes.
  static ({double x, double y, double z}) upFromAngles(
    double beta,
    double gamma,
  ) {
    final b = beta * math.pi / 180;
    final g = gamma * math.pi / 180;
    return (
      x: -math.cos(b) * math.sin(g),
      y: math.sin(b),
      z: math.cos(b) * math.cos(g),
    );
  }
}

/// Compass direction of the top of the phone, from the angles of an absolute
/// `deviceorientation` event in degrees. Null when the top points straight up
/// or down.
double? headingFromAngles(double alpha, double beta) {
  final level = math.cos(beta * math.pi / 180);
  if (level.abs() < 0.05) return null;
  return (level > 0 ? 360 - alpha : 540 - alpha) % 360;
}
