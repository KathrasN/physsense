import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';

void main() {
  void imperial(double v, String unit, double expected, String expectedUnit) {
    final r = convertForDisplay(v, unit, UnitSystem.imperial);
    expect(r.value, closeTo(expected, 1e-3));
    expect(r.unit, expectedUnit);
  }

  test('imperial', () {
    imperial(1013.25, 'hPa', 29.921, 'inHg');
    imperial(1609.344, 'm', 5280, 'ft');
    imperial(100, '°C', 212, '°F');
    imperial(-40, '°C', -40, '°F');
    imperial(9.80665, 'm/s²', 32.174, 'ft/s²');
  });

  test('other units are unchanged in imperial', () {
    for (final u in ['dB', 'Hz', 'lx', 'rad/s', '°', 'µT', '%', 'µg/m³', '']) {
      expect(convertForDisplay(12.5, u, UnitSystem.imperial), (
        value: 12.5,
        unit: u,
      ));
    }
  });

  test('metric is unchanged', () {
    for (final u in ['hPa', 'm', '°C', 'm/s²']) {
      expect(convertForDisplay(12.5, u, UnitSystem.metric), (
        value: 12.5,
        unit: u,
      ));
    }
  });
}
