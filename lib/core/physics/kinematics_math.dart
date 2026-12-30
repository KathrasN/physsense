import 'dart:math' as math;

const double _degrees = 180 / math.pi;

/// Below this the accelerometer no longer says which way is down, m/s².
const double _minGravity = 1;

double magnitude(double x, double y, double z) =>
    math.sqrt(x * x + y * y + z * z);

/// Orientation in degrees from a gravity-dominated accelerometer reading.
///
/// - pitch, -90..90: positive when the top edge is raised.
/// - roll, -90..90: positive when the right edge is lowered. It stays stable
///   when the phone is upright; use inclination to tell face up from down.
/// - inclination: 0 flat face up, 90 upright, 180 face down.
///
/// Null in free fall or for non-finite input.
({double pitch, double roll, double inclination})? tiltAngles(
  double ax,
  double ay,
  double az,
) {
  final g = magnitude(ax, ay, az);
  if (!g.isFinite || g < _minGravity) return null;
  return (
    pitch: math.atan2(ay, math.sqrt(ax * ax + az * az)) * _degrees,
    roll: math.atan2(-ax, math.sqrt(ay * ay + az * az)) * _degrees,
    inclination: math.atan2(math.sqrt(ax * ax + ay * ay), az) * _degrees,
  );
}

/// RMS of [magnitudes] about their mean, which removes gravity. 0 when empty.
double vibrationRms(List<double> magnitudes) {
  if (magnitudes.isEmpty) return 0;
  var mean = 0.0;
  for (final m in magnitudes) {
    mean += m;
  }
  mean /= magnitudes.length;
  var sum = 0.0;
  for (final m in magnitudes) {
    sum += (m - mean) * (m - mean);
  }
  return math.sqrt(sum / magnitudes.length);
}

/// Tilt-compensated magnetic heading of the device's top (y axis), degrees
/// clockwise from magnetic north in [0, 360).
///
/// Null when it is undefined: free fall, no field, a field parallel to
/// gravity, or the y axis within about 3° of vertical.
double? magneticHeading({
  required double ax,
  required double ay,
  required double az,
  required double mx,
  required double my,
  required double mz,
}) {
  final g = magnitude(ax, ay, az);
  final b = magnitude(mx, my, mz);
  if (!g.isFinite || !b.isFinite || g < _minGravity || b < 1) return null;
  final ux = ax / g, uy = ay / g, uz = az / g;

  // East = field x up; its length is the field's horizontal fraction.
  var ex = (my * uz - mz * uy) / b;
  var ey = (mz * ux - mx * uz) / b;
  var ez = (mx * uy - my * ux) / b;
  final horizontal = magnitude(ex, ey, ez);
  if (horizontal < 0.02) return null;
  ex /= horizontal;
  ey /= horizontal;
  ez /= horizontal;
  final northY = uz * ex - ux * ez;

  if (math.sqrt(ey * ey + northY * northY) < 0.05) return null;
  final heading = math.atan2(ey, northY) * _degrees;
  final wrapped = heading < 0 ? heading + 360 : heading;
  return wrapped >= 360 ? 0 : wrapped;
}

/// True when the field strength cannot be the Earth's alone.
bool hasMagneticInterference(double microtesla) =>
    !(microtesla >= 25 && microtesla <= 65);

/// Exposure value at ISO 100. Throws [ArgumentError] unless every input is
/// finite and positive.
double exposureValue100({
  required double iso,
  required double exposureSeconds,
  required double aperture,
}) {
  for (final v in [iso, exposureSeconds, aperture]) {
    if (!v.isFinite || v <= 0) {
      throw ArgumentError.value(v, null, 'must be finite and positive');
    }
  }
  return math.log(aperture * aperture / exposureSeconds * 100 / iso) / math.ln2;
}

/// Approximate incident illuminance in lux.
double illuminanceFromEv100(double ev100) =>
    2.5 * math.pow(2, ev100).toDouble();
