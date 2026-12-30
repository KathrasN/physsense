import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';

const a = AcousticWeighting.aWeighted;
const c = AcousticWeighting.cWeighted;
const z = AcousticWeighting.zWeighted;

/// IEC 61672-1 table 3: A and C weightings and class 1 limits, by band number
/// n, where the exact frequency is 10^(n/10) Hz.
const table = <int, ({double a, double c, double plus, double minus})>{
  13: (a: -50.5, c: -6.2, plus: 2.0, minus: 2.0), // 20
  15: (a: -39.4, c: -3.0, plus: 1.5, minus: 1.5), // 31.5
  18: (a: -26.2, c: -0.8, plus: 1.0, minus: 1.0), // 63
  21: (a: -16.1, c: -0.2, plus: 1.0, minus: 1.0), // 125
  24: (a: -8.6, c: 0.0, plus: 1.0, minus: 1.0), // 250
  27: (a: -3.2, c: 0.0, plus: 1.0, minus: 1.0), // 500
  30: (a: 0.0, c: 0.0, plus: 0.7, minus: 0.7), // 1k
  33: (a: 1.2, c: -0.2, plus: 1.0, minus: 1.0), // 2k
  36: (a: 1.0, c: -0.8, plus: 1.0, minus: 1.0), // 4k
  39: (a: -1.1, c: -3.0, plus: 1.5, minus: 2.5), // 8k
  40: (a: -2.5, c: -4.4, plus: 2.0, minus: 3.0), // 10k
  42: (a: -6.6, c: -8.5, plus: 2.5, minus: 16.0), // 16k
};

double bandHz(int n) => math.pow(10, n / 10).toDouble();

Float64List sine(
  double hz,
  int rate,
  int length, {
  double amplitude = 1,
  double offset = 0,
}) => Float64List.fromList([
  for (var i = 0; i < length; i++)
    offset + amplitude * math.sin(2 * math.pi * hz * i / rate),
]);

void main() {
  group('WeightingFilter', () {
    for (final rate in [44100, 48000]) {
      for (final w in [a, c]) {
        test('${w.name} at $rate Hz meets IEC 61672-1 class 1', () {
          final filter = WeightingFilter(w, rate);
          table.forEach((n, row) {
            final hz = bandHz(n);
            final target = w == a ? row.a : row.c;

            // Two seconds: the first lets the 20 Hz poles settle.
            filter.reset();
            final input = sine(hz, rate, 2 * rate, amplitude: 0.5);
            final output = filter.process(input);
            final measured =
                rmsDbfs(output.sublist(rate)) - rmsDbfs(input.sublist(rate));

            for (final gain in [filter.gainDbAt(hz), measured]) {
              expect(
                gain - target,
                inInclusiveRange(-row.minus, row.plus),
                reason: '$hz Hz',
              );
              // The design is far tighter than class 1 up to 10 kHz; 0.05 of
              // this is the table's own rounding.
              if (n <= 40) {
                expect(gain, closeTo(target, 0.2), reason: '$hz Hz');
              }
            }
            expect(measured, closeTo(filter.gainDbAt(hz), 0.02));
          });
        });
      }
    }

    test('is exactly 0 dB at 1 kHz at every usual rate', () {
      for (final rate in [8000, 16000, 22050, 44100, 48000, 96000, 192000]) {
        for (final w in AcousticWeighting.values) {
          final f = WeightingFilter(w, rate);
          expect(f.gainDbAt(1000), closeTo(0, 1e-9));
          expect(f.gainDbAt(rate / 2).isFinite, isTrue);
        }
      }
    });

    test('Z passes the signal through', () {
      final input = sine(440, 48000, 100);
      expect(WeightingFilter(z, 48000).process(input), input);
    });

    test('blocks give the same result as the whole signal', () {
      final random = math.Random(7);
      final signal = [
        for (var i = 0; i < 10000; i++) random.nextDouble() * 2 - 1,
      ];
      for (final w in [a, c]) {
        final whole = WeightingFilter(w, 48000).process(signal);
        final filter = WeightingFilter(w, 48000);
        final parts = [
          for (final (from, to) in [
            (0, 1),
            (1, 4097),
            (4097, 4097),
            (4097, 10000),
          ])
            ...filter.process(signal.sublist(from, to)),
        ];
        expect(parts, whole);
      }
    });

    test('reset clears the state', () {
      final input = sine(300, 48000, 500);
      final filter = WeightingFilter(a, 48000);
      final first = filter.process(input);
      expect(filter.process(input), isNot(first));
      filter.reset();
      expect(filter.process(input), first);
    });

    test('a non-finite sample does not poison later output', () {
      final filter = WeightingFilter(a, 48000)
        ..process([double.nan, double.infinity]);
      expect(
        filter.process(sine(1000, 48000, 100)),
        everyElement(isNot(isNaN)),
      );
    });

    test('DC, bad frequencies and bad rates', () {
      expect(WeightingFilter(a, 48000).gainDbAt(0), double.negativeInfinity);
      for (final hz in [-1.0, 24001.0, double.nan]) {
        expect(
          () => WeightingFilter(a, 48000).gainDbAt(hz),
          throwsArgumentError,
        );
      }
      expect(() => WeightingFilter(a, 0), throwsArgumentError);
    });
  });

  group('rmsDbfs and isClipped', () {
    test('levels', () {
      expect(rmsDbfs(sine(1000, 48000, 48000)), closeTo(-3.0103, 1e-3));
      expect(rmsDbfs([1, -1, 1, -1]), closeTo(0, 1e-12));
      expect(rmsDbfs([0.1, -0.1]), closeTo(-20, 1e-9));
    });
    test('floor', () {
      expect(rmsDbfs([]), -120);
      expect(rmsDbfs([0, 0]), -120);
      expect(rmsDbfs([1e-9]), -120);
    });
    test('clipping', () {
      expect(isClipped([0.5, -0.99]), isTrue);
      expect(isClipped([0.99]), isTrue);
      expect(isClipped([0.98, -0.98]), isFalse);
      expect(isClipped([]), isFalse);
    });
  });

  group('computeSpectrum', () {
    test('matches a direct DFT', () {
      final random = math.Random(3);
      final x = [for (var i = 0; i < 64; i++) random.nextDouble() * 2 - 1];
      final levels = computeSpectrum(x, 6400).magnitudesDbfs;
      for (var k = 1; k < 32; k++) {
        var re = 0.0, im = 0.0, sum = 0.0;
        for (var i = 0; i < 64; i++) {
          final w = math.pow(math.sin(math.pi * i / 64), 2);
          sum += w;
          re += w * x[i] * math.cos(2 * math.pi * k * i / 64);
          im -= w * x[i] * math.sin(2 * math.pi * k * i / 64);
        }
        final rms = 2 * math.sqrt(re * re + im * im) / sum / math.sqrt2;
        expect(levels[k], closeTo(20 * math.log(rms) / math.ln10, 1e-6));
      }
    });

    test('a bin-centred sine reads 20 log10(A / sqrt 2)', () {
      // Bin 100 of 4096 at 48 kHz.
      const hz = 100 * 48000 / 4096;
      final s = computeSpectrum(sine(hz, 48000, 4096, amplitude: 0.1), 48000);
      expect(s.frequenciesHz, hasLength(2049));
      expect(s.frequenciesHz[100], closeTo(hz, 1e-9));
      expect(s.frequenciesHz.last, 24000);
      expect(s.magnitudesDbfs[100], closeTo(-23.0103, 1e-3));
      expect(s.dominantFrequencyHz, closeTo(hz, 1e-3));
    });

    test('interpolates peaks between bins', () {
      for (final rate in [44100, 48000]) {
        for (final hz in [50.0, 440.0, 1000.0, 2500.0, 15000.0]) {
          final s = computeSpectrum(
            Float32List.fromList(sine(hz, rate, 4096)),
            rate,
          );
          expect(s.dominantFrequencyHz, closeTo(hz, 0.5));
          // Hann scalloping loss is at most 1.42 dB.
          expect(
            s.magnitudesDbfs.reduce(math.max),
            inInclusiveRange(-3.02 - 1.43, -3.0),
          );
        }
      }
    });

    test('picks the stronger of two tones', () {
      final x = sine(440, 48000, 4096, amplitude: 0.1);
      final y = sine(3000, 48000, 4096, amplitude: 0.3);
      final s = computeSpectrum([
        for (var i = 0; i < 4096; i++) x[i] + y[i],
      ], 48000);
      expect(s.dominantFrequencyHz, closeTo(3000, 0.5));
    });

    test('ignores DC and infrasound', () {
      final dc = sine(440, 48000, 4096, amplitude: 0.01, offset: 0.5);
      expect(computeSpectrum(dc, 48000).dominantFrequencyHz, closeTo(440, 0.5));
      // 12 Hz is loud, 440 Hz quiet.
      final low = sine(12, 48000, 4096);
      final tone = sine(440, 48000, 4096, amplitude: 0.01);
      expect(
        computeSpectrum([
          for (var i = 0; i < 4096; i++) low[i] + tone[i],
        ], 48000).dominantFrequencyHz,
        closeTo(440, 0.5),
      );
    });

    test('silence, constant and near-silent input have no dominant', () {
      for (final x in [
        Float64List(4096),
        Float64List(4096)..fillRange(0, 4096, 0.5),
        sine(1000, 48000, 4096, amplitude: 1e-5),
      ]) {
        final s = computeSpectrum(x, 48000);
        expect(s.dominantFrequencyHz, isNull);
        expect(s.magnitudesDbfs, everyElement(greaterThanOrEqualTo(-120)));
      }
    });

    test('uses the last power-of-two samples', () {
      final x = [...List.filled(500, 0.9), ...sine(1000, 48000, 1024)];
      final s = computeSpectrum(x, 48000);
      expect(s.frequenciesHz, hasLength(513));
      expect(
        s.magnitudesDbfs,
        computeSpectrum(x.sublist(500), 48000).magnitudesDbfs,
      );
    });

    test('too short is empty, bad rate throws', () {
      final s = computeSpectrum([0.1, 0.2], 48000);
      expect(s.frequenciesHz, isEmpty);
      expect(s.magnitudesDbfs, isEmpty);
      expect(s.dominantFrequencyHz, isNull);
      expect(() => computeSpectrum(Float64List(64), 0), throwsArgumentError);
    });

    test('earlier results are not overwritten by later calls', () {
      final first = computeSpectrum(sine(1000, 48000, 4096), 48000);
      final copy = Float64List.fromList(first.magnitudesDbfs);
      computeSpectrum(Float64List(4096), 48000);
      expect(first.magnitudesDbfs, copy);
    });
  });
}
