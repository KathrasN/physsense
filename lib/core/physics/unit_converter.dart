import '../models/quantity.dart';

const double _hPaPerInHg = 33.86389;
const double _metresPerFoot = 0.3048;

/// Converts a canonical value for display. Units without an imperial
/// counterpart are returned unchanged.
({double value, String unit}) convertForDisplay(
  double value,
  String canonicalUnit,
  UnitSystem system,
) {
  if (system == UnitSystem.metric) return (value: value, unit: canonicalUnit);
  return switch (canonicalUnit) {
    'hPa' => (value: value / _hPaPerInHg, unit: 'inHg'),
    'm' => (value: value / _metresPerFoot, unit: 'ft'),
    '°C' => (value: value * 9 / 5 + 32, unit: '°F'),
    'm/s²' => (value: value / _metresPerFoot, unit: 'ft/s²'),
    _ => (value: value, unit: canonicalUnit),
  };
}
