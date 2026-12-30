import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';

void main() {
  /// Every average the same, whatever its length, unless [hours] is given.
  double? index(
    AirQualityScale scale,
    Map<Pollutant, double> values, {
    int? hours,
  }) => airQualityIndex(
    scale,
    (p, n) => hours == null || n == hours ? values[p] : null,
  );

  const clean = {Pollutant.no2: 0.0, Pollutant.so2: 0.0, Pollutant.o3: 0.0};

  test('particles match the published band edges', () {
    for (final (scale, pm25, expected) in [
      (AirQualityScale.india, 0.0, 0.0),
      (AirQualityScale.india, 30.0, 50.0),
      (AirQualityScale.india, 60.0, 100.0),
      (AirQualityScale.india, 90.0, 200.0),
      (AirQualityScale.india, 105.0, 250.0),
      (AirQualityScale.india, 250.0, 400.0),
      (AirQualityScale.india, 900.0, 500.0),
      (AirQualityScale.us, 9.0, 50.0),
      (AirQualityScale.us, 35.4, 100.0),
      (AirQualityScale.us, 125.4, 200.0),
      (AirQualityScale.us, 225.4, 300.0),
      (AirQualityScale.china, 60.0, 100.0),
      (AirQualityScale.china, 115.0, 150.0),
      (AirQualityScale.korea, 35.0, 100.0),
      (AirQualityScale.korea, 75.0, 250.0),
      (AirQualityScale.uk, 11.0, 1.0),
      (AirQualityScale.uk, 12.0, 2.0),
      (AirQualityScale.uk, 53.0, 6.0),
      (AirQualityScale.uk, 71.0, 10.0),
    ]) {
      expect(
        index(scale, {...clean, Pollutant.pm25: pm25}),
        closeTo(expected, 1e-9),
        reason: '${scale.name} $pm25',
      );
    }
  });

  test('gases are converted to the units of each scale', () {
    double? gas(AirQualityScale scale, Pollutant p, double micrograms) =>
        index(scale, {...clean, Pollutant.pm10: 0, p: micrograms});
    double ppb(Pollutant p, double v) => v * p.microgramsPerPpb!;

    expect(gas(AirQualityScale.india, Pollutant.co, 10000), 200);
    expect(
      gas(AirQualityScale.us, Pollutant.o3, ppb(Pollutant.o3, 70)),
      closeTo(100, 1e-6),
    );
    expect(
      gas(AirQualityScale.us, Pollutant.no2, ppb(Pollutant.no2, 100)),
      closeTo(100, 1e-6),
    );
    expect(
      gas(AirQualityScale.korea, Pollutant.o3, ppb(Pollutant.o3, 90)),
      closeTo(100, 1e-6),
    );
    // Official caps for pollutants that do not define the top bands.
    expect(gas(AirQualityScale.china, Pollutant.so2, 5000), 200);
    expect(gas(AirQualityScale.us, Pollutant.o3, 5000), 300);
  });

  test('Korea adds points when several pollutants are unhealthy', () {
    final two = {...clean, Pollutant.pm25: 75.0, Pollutant.pm10: 100.0};
    expect(index(AirQualityScale.korea, two), 300);
    final three = {...two, Pollutant.o3: 250.0};
    expect(index(AirQualityScale.korea, three), 325);
  });

  test('Canada adds the risks of three pollutants', () {
    // 30 ppb ozone, 15 ppb nitrogen dioxide, 10 µg/m³ particles:
    // 96.1538 * (0.016240 + 0.013151 + 0.004882) = 3.2955.
    final values = {
      Pollutant.o3: 30 * Pollutant.o3.microgramsPerPpb!,
      Pollutant.no2: 15 * Pollutant.no2.microgramsPerPpb!,
      Pollutant.pm25: 10.0,
    };
    expect(index(AirQualityScale.canada, values), closeTo(3.2955, 0.001));
    expect(index(AirQualityScale.canada, values, hours: 24), isNull);
    expect(
      index(AirQualityScale.canada, {...values}..remove(Pollutant.o3)),
      isNull,
    );
  });

  test('no index without particles, or in India without three pollutants', () {
    for (final scale in AirQualityScale.values) {
      expect(index(scale, clean), isNull, reason: scale.name);
    }
    expect(
      index(AirQualityScale.india, {Pollutant.pm25: 10, Pollutant.no2: 10}),
      isNull,
    );
    expect(index(AirQualityScale.us, {Pollutant.pm25: 9}), 50);
  });

  test('the country decides the scale', () {
    for (final (zone, scale) in [
      ('Asia/Kolkata', AirQualityScale.india),
      ('Asia/Shanghai', AirQualityScale.china),
      ('Asia/Seoul', AirQualityScale.korea),
      ('America/Toronto', AirQualityScale.canada),
      ('America/New_York', AirQualityScale.us),
      ('Europe/London', AirQualityScale.uk),
      ('Europe/Berlin', AirQualityScale.european),
      ('Atlantic/Canary', AirQualityScale.european),
      ('Europe/Moscow', AirQualityScale.us),
      ('Asia/Dubai', AirQualityScale.us),
      (null, AirQualityScale.us),
    ]) {
      expect(scaleForTimezone(zone), scale, reason: '$zone');
    }
  });

  test('categories follow the number shown', () {
    expect(airQualityCategory(AirQualityScale.india, 100.4), 'Satisfactory');
    expect(airQualityCategory(AirQualityScale.india, 480), 'Severe');
    expect(airQualityCategory(AirQualityScale.us, 40), 'Good');
    expect(airQualityCategory(AirQualityScale.european, 41), 'Moderate');
    expect(airQualityCategory(AirQualityScale.uk, 10), 'Very high');
    expect(airQualityCategory(AirQualityScale.canada, 7), 'High risk');
    expect(airQualityCategory(AirQualityScale.korea, 260), 'Very unhealthy');
    expect(airQualityCategory(AirQualityScale.china, 60), 'Good');
  });

  test('distance', () {
    expect(kilometresBetween(0, 0, 0, 1), closeTo(111.195, 0.01));
    expect(kilometresBetween(50, 8, 50, 8), 0);
  });
}
