import 'dart:math' as math;
import 'dart:typed_data';

import '../models/analysis_results.dart';
import '../models/quantity.dart';

const double _floorDbfs = -120;

/// A spectral peak below this is treated as silence.
const double _quietPeakDbfs = -90;
const double _lowestPeakHz = 20;

double _toDb(double amplitude) => 20 * math.log(amplitude) / math.ln10;

/// IEC 61672-1 frequency weighting, 0 dB at 1 kHz. Keeps its state between
/// calls, so consecutive frames are filtered as one signal.
///
/// The low-frequency poles use the bilinear transform. The 12.2 kHz poles are
/// too close to Nyquist for that: they use matched-z poles plus zeros chosen
/// so that the gain equals the analogue one at DC, a quarter of the sample
/// rate and Nyquist.
class WeightingFilter {
  /// Throws [ArgumentError] if [sampleRateHz] is below 8000.
  WeightingFilter(this.weighting, this.sampleRateHz) {
    if (sampleRateHz < 8000) {
      throw ArgumentError.value(sampleRateHz, 'sampleRateHz', 'below 8000');
    }
    if (weighting == AcousticWeighting.zWeighted) return;
    final low = _highPass(20.598997);
    _sections.add(_Biquad.cascade(low, low));
    if (weighting == AcousticWeighting.aWeighted) {
      _sections.add(
        _Biquad.cascade(_highPass(107.65265), _highPass(737.86223)),
      );
    }
    _sections.add(_doubleLowPass(12194.217));
    _scale = 1 / _rawGain(1000);
  }

  final AcousticWeighting weighting;
  final int sampleRateHz;
  final List<_Biquad> _sections = [];
  double _scale = 1;

  /// Returns the weighted samples. Non-finite samples count as 0 so that they
  /// cannot poison the state.
  Float64List process(List<double> samples) {
    final out = Float64List(samples.length);
    for (var i = 0; i < out.length; i++) {
      final s = samples[i];
      out[i] = s.isFinite ? s * _scale : 0;
    }
    for (final section in _sections) {
      section.processInPlace(out);
    }
    return out;
  }

  void reset() {
    for (final section in _sections) {
      section.z1 = 0;
      section.z2 = 0;
    }
  }

  /// Steady-state gain at [hz]; negative infinity at 0 Hz for A and C.
  ///
  /// Throws [ArgumentError] outside 0..Nyquist.
  double gainDbAt(double hz) {
    if (!(hz >= 0 && hz <= sampleRateHz / 2)) {
      throw ArgumentError.value(hz, 'hz', 'outside 0..Nyquist');
    }
    return _toDb(_rawGain(hz) * _scale);
  }

  double _rawGain(double hz) {
    final w = 2 * math.pi * hz / sampleRateHz;
    return _sections.fold(1, (gain, s) => gain * s.gainAt(w));
  }

  _FirstOrder _highPass(double cornerHz) {
    final k = math.tan(math.pi * cornerHz / sampleRateHz);
    final b = 1 / (1 + k);
    return (b0: b, b1: -b, a1: (k - 1) / (k + 1));
  }

  /// Double pole at [cornerHz]. The squared numerator gain is
  /// n0·cos²(w/2) + n1·sin²(w/2) + n2·sin²(w), solved from the analogue gain
  /// at w = 0, π/2 and π, then factored into coefficients.
  _Biquad _doubleLowPass(double cornerHz) {
    final pole = math.exp(-2 * math.pi * cornerHz / sampleRateHz);
    double analoguePower(double hz) {
      final r = hz / cornerHz;
      return 1 / ((1 + r * r) * (1 + r * r));
    }

    final root0 = math.pow(1 - pole, 2).toDouble();
    final root1 =
        math.pow(1 + pole, 2) * math.sqrt(analoguePower(sampleRateHz / 2));
    final n2 =
        math.pow(1 + pole * pole, 2) * analoguePower(sampleRateHz / 4) -
        (root0 * root0 + root1 * root1) / 2;
    final mean = (root0 + root1) / 2;
    final b0 = (mean + math.sqrt(mean * mean + n2)) / 2;
    return _Biquad(
      b0,
      (root0 - root1) / 2,
      -n2 / (4 * b0),
      -2 * pole,
      pole * pole,
    );
  }
}

typedef _FirstOrder = ({double b0, double b1, double a1});

/// Second-order section in transposed direct form II.
class _Biquad {
  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  _Biquad.cascade(_FirstOrder p, _FirstOrder q)
    : b0 = p.b0 * q.b0,
      b1 = p.b0 * q.b1 + p.b1 * q.b0,
      b2 = p.b1 * q.b1,
      a1 = p.a1 + q.a1,
      a2 = p.a1 * q.a1;

  final double b0, b1, b2, a1, a2;
  double z1 = 0, z2 = 0;

  void processInPlace(Float64List data) {
    var s1 = z1, s2 = z2;
    for (var i = 0; i < data.length; i++) {
      final x = data[i];
      final y = b0 * x + s1;
      s1 = b1 * x - a1 * y + s2;
      s2 = b2 * x - a2 * y;
      data[i] = y;
    }
    z1 = s1;
    z2 = s2;
  }

  double gainAt(double w) {
    double abs(double c0, double c1, double c2) {
      final re = c0 + c1 * math.cos(w) + c2 * math.cos(2 * w);
      final im = c1 * math.sin(w) + c2 * math.sin(2 * w);
      return math.sqrt(re * re + im * im);
    }

    return abs(b0, b1, b2) / abs(1, a1, a2);
  }
}

/// RMS level relative to 1.0, not below -120. Non-finite samples count as 0.
double rmsDbfs(List<double> samples) {
  var sum = 0.0;
  for (var i = 0; i < samples.length; i++) {
    final s = samples[i];
    if (s.isFinite) sum += s * s;
  }
  if (sum == 0) return _floorDbfs;
  return math.max(_floorDbfs, _toDb(math.sqrt(sum / samples.length)));
}

/// Whether any sample is at or beyond 99 % of full scale.
bool isClipped(List<double> samples) {
  for (var i = 0; i < samples.length; i++) {
    if (samples[i].abs() >= 0.99) return true;
  }
  return false;
}

/// Hann-windowed spectrum of the most recent power-of-two samples.
///
/// Levels are RMS: a sine of amplitude A centred on a bin reads
/// 20·log10(A/√2). Between bins it reads up to 1.4 dB lower. The dominant
/// frequency is the strongest local peak from 20 Hz up, or null in silence.
/// With fewer than 16 samples the result is empty.
///
/// Throws [ArgumentError] if [sampleRateHz] is not positive.
SpectrumResult computeSpectrum(List<double> samples, int sampleRateHz) {
  if (sampleRateHz <= 0) {
    throw ArgumentError.value(sampleRateHz, 'sampleRateHz', 'must be positive');
  }
  if (samples.length < 16) {
    return SpectrumResult(
      frequenciesHz: Float64List(0),
      magnitudesDbfs: Float64List(0),
      dominantFrequencyHz: null,
    );
  }
  final n = 1 << (samples.length.bitLength - 1);
  final fft = _fftCache[n] ??= _Fft(n);
  fft.run(samples, samples.length - n);

  final half = n ~/ 2;
  final binHz = sampleRateHz / n;
  final frequencies = Float64List(half + 1);
  final levels = Float64List(half + 1);
  // Work in power to avoid square roots. DC and Nyquist have no mirror bin,
  // hence 1 there and 2 = (2/√2)² elsewhere.
  final windowGain = 1 / (fft.windowSum * fft.windowSum);
  for (var k = 0; k <= half; k++) {
    final re = fft.re[k], im = fft.im[k];
    final mirror = k == 0 || k == half ? 1 : 2;
    final power = (re * re + im * im) * windowGain * mirror;
    frequencies[k] = k * binHz;
    levels[k] = power <= 1e-12 ? _floorDbfs : 10 * math.log(power) / math.ln10;
  }

  // A Hann window spreads DC into bin 1, so start no lower than bin 2.
  var peak = -1;
  for (var k = math.max(2, (_lowestPeakHz / binHz).floor()); k < half; k++) {
    if (levels[k] >= _quietPeakDbfs &&
        levels[k] >= levels[k - 1] &&
        levels[k] > levels[k + 1] &&
        (peak < 0 || levels[k] > levels[peak])) {
      final hz = _interpolate(levels, k) * binHz;
      if (hz >= _lowestPeakHz) peak = k;
    }
  }
  return SpectrumResult(
    frequenciesHz: frequencies,
    magnitudesDbfs: levels,
    dominantFrequencyHz: peak < 0 ? null : _interpolate(levels, peak) * binHz,
  );
}

/// Vertex, in bins, of the parabola through the levels around peak [k].
double _interpolate(Float64List levels, int k) {
  final a = levels[k - 1], b = levels[k], c = levels[k + 1];
  return k + 0.5 * (a - c) / (a - 2 * b + c);
}

final Map<int, _Fft> _fftCache = {};

/// Radix-2 FFT of one size, with its window, tables and scratch buffers.
class _Fft {
  _Fft(this.size)
    : re = Float64List(size),
      im = Float64List(size),
      _window = Float64List(size),
      _cos = Float64List(size ~/ 2),
      _sin = Float64List(size ~/ 2),
      _reversed = Uint32List(size) {
    final step = 2 * math.pi / size;
    for (var i = 0; i < size; i++) {
      _window[i] = 0.5 - 0.5 * math.cos(step * i);
      _reversed[i] = (_reversed[i >> 1] >> 1) | (i.isOdd ? size >> 1 : 0);
    }
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = math.cos(step * i);
      _sin[i] = math.sin(step * i);
    }
  }

  final int size;
  final Float64List re, im;
  final Float64List _window, _cos, _sin;
  final Uint32List _reversed;

  /// Sum of the periodic Hann window.
  double get windowSum => size / 2;

  /// Transforms [size] windowed samples from [offset] into [re] and [im].
  void run(List<double> samples, int offset) {
    for (var i = 0; i < size; i++) {
      final s = samples[offset + i];
      re[_reversed[i]] = s.isFinite ? s * _window[i] : 0;
    }
    im.fillRange(0, size, 0);
    for (var half = 1; half < size; half *= 2) {
      final stride = size ~/ (2 * half);
      for (var start = 0; start < size; start += 2 * half) {
        for (var j = 0; j < half; j++) {
          final c = _cos[j * stride], s = _sin[j * stride];
          final p = start + j, q = p + half;
          final tr = re[q] * c + im[q] * s;
          final ti = im[q] * c - re[q] * s;
          re[q] = re[p] - tr;
          im[q] = im[p] - ti;
          re[p] += tr;
          im[p] += ti;
        }
      }
    }
  }
}
