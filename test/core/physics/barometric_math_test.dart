import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/physics/physics.dart';

void main() {
  group('ISA', () {
    // ICAO standard atmosphere tables, geopotential altitude.
    final table = {
      0.0: 1013.25,
      1000.0: 898.746,
      5000.0: 540.199,
      11000.0: 226.321,
    };
    test('matches the published table both ways', () {
      table.forEach((h, p) {
        expect(altitudeToPressure(h), closeTo(p, 0.01));
        expect(pressureToAltitude(p), closeTo(h, 0.5));
      });
    });

    test('functions are exact inverses, also below sea level', () {
      for (final qnh in [950.0, 1013.25, 1050.0]) {
        for (final h in [-430.0, 0.0, 123.456, 8848.0]) {
          final p = altitudeToPressure(h, qnhHpa: qnh);
          expect(pressureToAltitude(p, qnhHpa: qnh), closeTo(h, 1e-7));
          expect(qnhFromKnownAltitude(p, h), closeTo(qnh, 1e-9));
        }
      }
    });

    test('1 hPa is about 8.3 m near sea level', () {
      expect(
        pressureToAltitude(1012.25) - pressureToAltitude(1013.25),
        closeTo(8.32, 0.02),
      );
    });

    test('invalid input throws ArgumentError', () {
      for (final bad in [0.0, -1.0, double.nan, double.infinity]) {
        expect(() => pressureToAltitude(bad), throwsArgumentError);
        expect(
          () => pressureToAltitude(1000, qnhHpa: bad),
          throwsArgumentError,
        );
        expect(() => altitudeToPressure(0, qnhHpa: bad), throwsArgumentError);
        expect(() => qnhFromKnownAltitude(bad, 0), throwsArgumentError);
      }
      for (final bad in [double.nan, double.infinity, 45000.0]) {
        expect(() => altitudeToPressure(bad), throwsArgumentError);
        expect(() => qnhFromKnownAltitude(1000, bad), throwsArgumentError);
      }
    });
  });

  group('fuseAltitude', () {
    test('weights by inverse variance', () {
      // Weights 1/9 and 1/36, so 4:1; sigma = sqrt(1 / (5/36)).
      final f = fuseAltitude(
        baroM: 100,
        baroSigmaM: 3,
        gnssM: 110,
        gnssSigmaM: 6,
      )!;
      expect(f.altitudeM, closeTo(102, 1e-9));
      expect(f.sigmaM, closeTo(2.683282, 1e-6));
      expect((f.usedBaro, f.usedGnss), (true, true));
    });

    test('uses the only usable input', () {
      final baro = fuseAltitude(baroM: 50, baroSigmaM: 4, gnssM: 70)!;
      expect((baro.altitudeM, baro.sigmaM), (50, 4));
      expect((baro.usedBaro, baro.usedGnss), (true, false));

      final gnss = fuseAltitude(gnssM: 70, gnssSigmaM: 5)!;
      expect((gnss.altitudeM, gnss.sigmaM), (70, 5));
      expect((gnss.usedBaro, gnss.usedGnss), (false, true));
    });

    test('ignores bad values and sigmas', () {
      for (final bad in [0.0, -2.0, double.nan, double.infinity]) {
        final f = fuseAltitude(
          baroM: 50,
          baroSigmaM: 4,
          gnssM: 70,
          gnssSigmaM: bad,
        )!;
        expect((f.altitudeM, f.usedGnss), (50, false));
        final g = fuseAltitude(
          baroM: 50,
          baroSigmaM: bad,
          gnssM: 70,
          gnssSigmaM: 5,
        )!;
        expect((g.altitudeM, g.usedBaro), (70, false));
      }
      final f = fuseAltitude(baroM: double.nan, gnssM: 70, gnssSigmaM: 5)!;
      expect((f.altitudeM, f.usedBaro), (70, false));
    });

    test('is null when nothing is usable', () {
      expect(fuseAltitude(), isNull);
      expect(fuseAltitude(baroM: double.infinity, gnssM: 3), isNull);
    });
  });
}
