import 'dart:math' as math;

import '../models/analysis_results.dart';

/// Pollutants that the indices use, with grams per mole for the gases.
enum Pollutant {
  pm25(null),
  pm10(null),
  no2(46.0055),
  so2(64.066),
  co(28.010),
  o3(47.998);

  const Pollutant(this.molarMass);
  final double? molarMass;

  /// µg/m³ in one part per billion, at 25 °C and 1 atm.
  double? get microgramsPerPpb => molarMass == null ? null : molarMass! / 24.45;
}

/// Mean over the last [hours] hours in µg/m³, or null when too few are known.
typedef PollutantMean = double? Function(Pollutant pollutant, int hours);

enum _Unit { micrograms, milligrams, ppb, ppm }

/// Averaging time in hours, unit, and the concentrations at the band edges.
typedef _Bands = (int, _Unit, List<double>);

/// An index made of straight lines between band edges, where the worst
/// pollutant counts.
class _Linear {
  const _Linear(this.index, this.bands);
  final List<double> index;
  final Map<Pollutant, _Bands> bands;

  double? sub(Pollutant pollutant, double value) {
    final edges = bands[pollutant]!.$3;
    for (var i = 1; i < edges.length; i++) {
      if (value <= edges[i]) {
        final fraction = (value - edges[i - 1]) / (edges[i] - edges[i - 1]);
        return index[i - 1] + fraction * (index[i] - index[i - 1]);
      }
    }
    return index[edges.length - 1];
  }
}

/// Central Pollution Control Board, National AQI. Its last band is open; the
/// upper edge here only sets how fast the index rises above 400.
const _india = _Linear(
  [0, 50, 100, 200, 300, 400, 500],
  {
    Pollutant.pm25: (24, _Unit.micrograms, [0, 30, 60, 90, 120, 250, 380]),
    Pollutant.pm10: (24, _Unit.micrograms, [0, 50, 100, 250, 350, 430, 510]),
    Pollutant.no2: (24, _Unit.micrograms, [0, 40, 80, 180, 280, 400, 520]),
    Pollutant.so2: (24, _Unit.micrograms, [0, 40, 80, 380, 800, 1600, 2400]),
    Pollutant.co: (8, _Unit.milligrams, [0, 1, 2, 10, 17, 34, 51]),
    Pollutant.o3: (8, _Unit.micrograms, [0, 50, 100, 168, 208, 748, 1288]),
  },
);

/// HJ 633-2026, table 3, hourly report.
const _china = _Linear(
  [0, 50, 100, 150, 200, 300, 400, 500],
  {
    Pollutant.pm25: (1, _Unit.micrograms, [0, 35, 60, 115, 150, 250, 350, 500]),
    Pollutant.pm10: (
      1,
      _Unit.micrograms,
      [0, 50, 120, 250, 350, 420, 500, 600],
    ),
    Pollutant.no2: (
      1,
      _Unit.micrograms,
      [0, 100, 200, 700, 1200, 2340, 3090, 3840],
    ),
    Pollutant.so2: (1, _Unit.micrograms, [0, 150, 500, 650, 800]),
    Pollutant.co: (1, _Unit.milligrams, [0, 5, 10, 35, 60, 90, 120, 150]),
    Pollutant.o3: (
      1,
      _Unit.micrograms,
      [0, 160, 200, 300, 400, 800, 1000, 1200],
    ),
  },
);

/// AirKorea, comprehensive air-quality index. Its forecast-weighted particle
/// average is replaced by the plain 24-hour mean.
const _korea = _Linear(
  [0, 50, 100, 250, 500],
  {
    Pollutant.pm25: (24, _Unit.micrograms, [0, 15, 35, 75, 500]),
    Pollutant.pm10: (24, _Unit.micrograms, [0, 30, 80, 150, 600]),
    Pollutant.no2: (1, _Unit.ppm, [0, 0.03, 0.06, 0.2, 2]),
    Pollutant.so2: (1, _Unit.ppm, [0, 0.02, 0.05, 0.15, 1]),
    Pollutant.co: (1, _Unit.ppm, [0, 2, 9, 15, 50]),
    Pollutant.o3: (1, _Unit.ppm, [0, 0.03, 0.09, 0.15, 0.6]),
  },
);

/// 40 CFR part 58, appendix G, as revised in 2024.
const _us = _Linear(
  [0, 50, 100, 150, 200, 300, 500],
  {
    Pollutant.pm25: (
      24,
      _Unit.micrograms,
      [0, 9, 35.4, 55.4, 125.4, 225.4, 325.4],
    ),
    Pollutant.pm10: (24, _Unit.micrograms, [0, 54, 154, 254, 354, 424, 604]),
    Pollutant.no2: (1, _Unit.ppb, [0, 53, 100, 360, 649, 1249, 2049]),
    Pollutant.so2: (1, _Unit.ppb, [0, 35, 75, 185, 304]),
    Pollutant.co: (8, _Unit.ppm, [0, 4.4, 9.4, 12.4, 15.4, 30.4, 50.4]),
    Pollutant.o3: (8, _Unit.ppm, [0, 0.054, 0.070, 0.085, 0.105, 0.2]),
  },
);

/// UK Health Security Agency: the highest concentration in each of the steps
/// 1 to 9. The official sulphur dioxide value is a 15-minute mean, which
/// hourly data can only understate.
const Map<Pollutant, (int, List<double>)> _uk = {
  Pollutant.pm25: (24, [11, 23, 35, 41, 47, 53, 58, 64, 70]),
  Pollutant.pm10: (24, [16, 33, 50, 58, 66, 75, 83, 91, 100]),
  Pollutant.no2: (1, [67, 134, 200, 267, 334, 400, 467, 534, 600]),
  Pollutant.o3: (8, [33, 66, 100, 120, 140, 160, 187, 213, 240]),
  Pollutant.so2: (1, [88, 177, 266, 354, 443, 532, 710, 887, 1064]),
};

double? _convert(Pollutant p, double micrograms, _Unit unit) {
  final perPpb = p.microgramsPerPpb;
  return switch (unit) {
    _Unit.micrograms => micrograms,
    _Unit.milligrams => micrograms / 1000,
    _Unit.ppb => perPpb == null ? null : micrograms / perPpb,
    _Unit.ppm => perPpb == null ? null : micrograms / perPpb / 1000,
  };
}

Map<Pollutant, double> _subIndices(_Linear scale, PollutantMean mean) => {
  for (final MapEntry(key: p, value: (hours, unit, _)) in scale.bands.entries)
    if (mean(p, hours) case final value? when value.isFinite && value >= 0)
      p: ?scale.sub(p, _convert(p, value, unit)!),
};

bool _hasParticles(Map<Pollutant, double> sub) =>
    sub.containsKey(Pollutant.pm25) || sub.containsKey(Pollutant.pm10);

/// The index on [scale], or null when the official method needs more data. The
/// European bands are not computed here: Open-Meteo supplies that index.
double? airQualityIndex(AirQualityScale scale, PollutantMean mean) {
  switch (scale) {
    case AirQualityScale.india:
      final sub = _subIndices(_india, mean);
      // Officially three pollutants, one of them a particle size.
      return sub.length < 3 || !_hasParticles(sub)
          ? null
          : sub.values.reduce(math.max);
    case AirQualityScale.china || AirQualityScale.us:
      final sub = _subIndices(scale == AirQualityScale.us ? _us : _china, mean);
      return _hasParticles(sub) ? sub.values.reduce(math.max) : null;
    case AirQualityScale.korea:
      final sub = _subIndices(_korea, mean);
      if (!_hasParticles(sub)) return null;
      final unhealthy = sub.values.where((v) => v > 100).length;
      final extra = unhealthy >= 3
          ? 75
          : unhealthy == 2
          ? 50
          : 0;
      return math.min(500, sub.values.reduce(math.max) + extra);
    case AirQualityScale.uk:
      final steps = <Pollutant, double>{
        for (final MapEntry(key: p, value: (hours, limits)) in _uk.entries)
          if (mean(p, hours) case final value? when value.isFinite)
            p: 1.0 + limits.where((limit) => value.round() > limit).length,
      };
      return _hasParticles(steps) ? steps.values.reduce(math.max) : null;
    case AirQualityScale.canada:
      // Stieb and others, 2008: added risk from three pollutants together.
      final o3 = mean(Pollutant.o3, 3);
      final no2 = mean(Pollutant.no2, 3);
      final pm25 = mean(Pollutant.pm25, 3);
      if (o3 == null || no2 == null || pm25 == null) return null;
      double risk(double k, double x) => math.exp(k * x) - 1;
      final sum =
          risk(0.000537, _convert(Pollutant.o3, o3, _Unit.ppb)!) +
          risk(0.000871, _convert(Pollutant.no2, no2, _Unit.ppb)!) +
          risk(0.000487, pm25);
      return math.max(1, 1000 / 10.4 * sum);
    case AirQualityScale.european:
      return null;
  }
}

/// The averaging time of fine particles on [scale], in hours.
int particleHours(AirQualityScale scale) => switch (scale) {
  AirQualityScale.china || AirQualityScale.european => 1,
  AirQualityScale.canada => 3,
  _ => 24,
};

const Set<String> _ukZones = {
  'Europe/London',
  'Europe/Belfast',
  'Europe/Jersey',
  'Europe/Guernsey',
  'Europe/Isle_of_Man',
};

/// In Europe by name, but outside the area of the European index.
const Set<String> _notEuropean = {
  'Europe/Moscow',
  'Europe/Kaliningrad',
  'Europe/Samara',
  'Europe/Volgograd',
  'Europe/Saratov',
  'Europe/Kirov',
  'Europe/Astrakhan',
  'Europe/Ulyanovsk',
  'Europe/Minsk',
};
const Set<String> _alsoEuropean = {
  'Asia/Nicosia',
  'Asia/Famagusta',
  'Arctic/Longyearbyen',
  'Atlantic/Reykjavik',
  'Atlantic/Canary',
  'Atlantic/Madeira',
  'Atlantic/Azores',
  'Africa/Ceuta',
};
const Set<String> _chinaZones = {
  'Asia/Shanghai',
  'Asia/Urumqi',
  'Asia/Chongqing',
  'Asia/Harbin',
};
const Set<String> _canadaZones = {
  'America/Atikokan',
  'America/Blanc-Sablon',
  'America/Cambridge_Bay',
  'America/Creston',
  'America/Dawson',
  'America/Dawson_Creek',
  'America/Edmonton',
  'America/Fort_Nelson',
  'America/Glace_Bay',
  'America/Goose_Bay',
  'America/Halifax',
  'America/Inuvik',
  'America/Iqaluit',
  'America/Moncton',
  'America/Montreal',
  'America/Nipigon',
  'America/Pangnirtung',
  'America/Rainy_River',
  'America/Rankin_Inlet',
  'America/Regina',
  'America/Resolute',
  'America/St_Johns',
  'America/Swift_Current',
  'America/Thunder_Bay',
  'America/Toronto',
  'America/Vancouver',
  'America/Whitehorse',
  'America/Winnipeg',
  'America/Yellowknife',
};

/// The official scale at a place in [timezone] (an IANA name, which also tells
/// the country). The US scale is the usual international one, so it serves
/// wherever the local scale is not supported.
AirQualityScale scaleForTimezone(String? timezone) => switch (timezone) {
  'Asia/Kolkata' || 'Asia/Calcutta' => AirQualityScale.india,
  'Asia/Seoul' => AirQualityScale.korea,
  final t? when _chinaZones.contains(t) => AirQualityScale.china,
  final t? when _canadaZones.contains(t) => AirQualityScale.canada,
  final t? when _ukZones.contains(t) => AirQualityScale.uk,
  final t? when _alsoEuropean.contains(t) => AirQualityScale.european,
  final t? when t.startsWith('Europe/') && !_notEuropean.contains(t) =>
    AirQualityScale.european,
  _ => AirQualityScale.us,
};

/// The official word for [index] on [scale].
String airQualityCategory(AirQualityScale scale, double index) {
  final (_, names) = _categories(scale);
  return names[airQualityBand(scale, index).band];
}

/// Which of the scale's bands [index] falls in, counted from 0, and how many
/// there are.
({int band, int count}) airQualityBand(AirQualityScale scale, double index) {
  final (limits, names) = _categories(scale);
  final shown = index.round();
  final band = limits.indexWhere((limit) => shown <= limit);
  return (band: band < 0 ? names.length - 1 : band, count: names.length);
}

/// The highest index of every band but the last, and the name of each band.
(List<int>, List<String>) _categories(AirQualityScale scale) {
  const usNames = [
    'Good',
    'Moderate',
    'Unhealthy for sensitive groups',
    'Unhealthy',
    'Very unhealthy',
    'Hazardous',
  ];
  return switch (scale) {
    AirQualityScale.india => (
      const [50, 100, 200, 300, 400],
      const [
        'Good',
        'Satisfactory',
        'Moderately polluted',
        'Poor',
        'Very poor',
        'Severe',
      ],
    ),
    AirQualityScale.european => (
      const [20, 40, 60, 80, 100],
      const ['Good', 'Fair', 'Moderate', 'Poor', 'Very poor', 'Extremely poor'],
    ),
    AirQualityScale.china => (
      const [50, 100, 150, 200, 300],
      const [
        'Excellent',
        'Good',
        'Lightly polluted',
        'Moderately polluted',
        'Heavily polluted',
        'Severely polluted',
      ],
    ),
    AirQualityScale.korea => (
      const [50, 100, 250],
      const ['Good', 'Moderate', 'Unhealthy', 'Very unhealthy'],
    ),
    AirQualityScale.canada => (
      const [3, 6, 10],
      const ['Low risk', 'Moderate risk', 'High risk', 'Very high risk'],
    ),
    AirQualityScale.uk => (
      const [3, 6, 9],
      const ['Low', 'Moderate', 'High', 'Very high'],
    ),
    AirQualityScale.us => (const [50, 100, 150, 200, 300], usNames),
  };
}

/// Great-circle distance in kilometres.
double kilometresBetween(double lat1, double lon1, double lat2, double lon2) {
  const radians = math.pi / 180;
  final a =
      math.pow(math.sin((lat2 - lat1) * radians / 2), 2) +
      math.cos(lat1 * radians) *
          math.cos(lat2 * radians) *
          math.pow(math.sin((lon2 - lon1) * radians / 2), 2);
  return 2 * 6371.0088 * math.asin(math.min(1, math.sqrt(a)));
}
