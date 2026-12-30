import 'dart:math' as math;

const double _t0 = 288.15; // K
const double _lapse = 0.0065; // K/m
const double _g = 9.80665; // m/s²
const double _airMolarMass = 0.0289644; // kg/mol
const double _gasConstant = 8.31432; // J/(mol·K), the value ISA defines
const double _exponent = _g * _airMolarMass / (_gasConstant * _lapse);

/// Where the ISA troposphere formula reaches absolute zero.
const double _ceilingM = _t0 / _lapse;

/// Altitude above the [qnhHpa] level in the ISA troposphere (accurate up to
/// 11 km).
///
/// Throws [ArgumentError] if a pressure is not finite and positive.
double pressureToAltitude(double pressureHpa, {double qnhHpa = 1013.25}) {
  _requirePositive(pressureHpa, 'pressureHpa');
  _requirePositive(qnhHpa, 'qnhHpa');
  return _ceilingM * (1 - math.pow(pressureHpa / qnhHpa, 1 / _exponent));
}

/// Inverse of [pressureToAltitude].
///
/// Throws [ArgumentError] if [qnhHpa] is not finite and positive, or
/// [altitudeM] is not finite or is above the model's 44.3 km ceiling.
double altitudeToPressure(double altitudeM, {double qnhHpa = 1013.25}) {
  _requirePositive(qnhHpa, 'qnhHpa');
  return qnhHpa * _pressureRatio(altitudeM);
}

/// Sea-level pressure at which [pressureHpa] reads as [altitudeM].
///
/// Throws [ArgumentError] on the same inputs as [altitudeToPressure].
double qnhFromKnownAltitude(double pressureHpa, double altitudeM) {
  _requirePositive(pressureHpa, 'pressureHpa');
  return pressureHpa / _pressureRatio(altitudeM);
}

double _pressureRatio(double altitudeM) {
  if (!altitudeM.isFinite || altitudeM >= _ceilingM) {
    throw ArgumentError.value(altitudeM, 'altitudeM', 'outside the ISA model');
  }
  return math.pow(1 - altitudeM / _ceilingM, _exponent).toDouble();
}

void _requirePositive(double v, String name) {
  if (!v.isFinite || v <= 0) {
    throw ArgumentError.value(v, name, 'must be finite and positive');
  }
}

class AltitudeFusion {
  const AltitudeFusion({
    required this.altitudeM,
    required this.sigmaM,
    required this.usedBaro,
    required this.usedGnss,
  });
  final double altitudeM;
  final double sigmaM;
  final bool usedBaro;
  final bool usedGnss;
}

/// Inverse-variance fusion. An input is ignored if its altitude or sigma is
/// missing or not finite, or its sigma is not positive. Null when neither is
/// usable.
///
/// The default [baroSigmaM] corresponds to about 1 hPa of sea-level pressure
/// error.
AltitudeFusion? fuseAltitude({
  double? baroM,
  double baroSigmaM = 8,
  double? gnssM,
  double? gnssSigmaM,
}) {
  final baro = _usable(baroM, baroSigmaM);
  final gnss = _usable(gnssM, gnssSigmaM);
  if (baro == null && gnss == null) return null;
  if (baro == null || gnss == null) {
    final only = (baro ?? gnss)!;
    return AltitudeFusion(
      altitudeM: only.altitude,
      sigmaM: only.sigma,
      usedBaro: baro != null,
      usedGnss: gnss != null,
    );
  }
  final total = math.sqrt(baro.sigma * baro.sigma + gnss.sigma * gnss.sigma);
  final baroWeight = math.pow(gnss.sigma / total, 2).toDouble();
  return AltitudeFusion(
    altitudeM: baro.altitude * baroWeight + gnss.altitude * (1 - baroWeight),
    sigmaM: baro.sigma * (gnss.sigma / total),
    usedBaro: true,
    usedGnss: true,
  );
}

({double altitude, double sigma})? _usable(double? altitude, double? sigma) {
  if (altitude == null || sigma == null) return null;
  if (!altitude.isFinite || !sigma.isFinite || sigma <= 0) return null;
  return (altitude: altitude, sigma: sigma);
}
