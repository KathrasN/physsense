import 'dart:typed_data';

import '../physics/air_quality.dart' show PollutantMean;
import 'quantity.dart';

/// FFT output. [magnitudesDbfs][i] is the level at [frequenciesHz][i].
class SpectrumResult {
  const SpectrumResult({
    required this.frequenciesHz,
    required this.magnitudesDbfs,
    required this.dominantFrequencyHz,
  });
  final Float64List frequenciesHz;
  final Float64List magnitudesDbfs;

  /// Null when the signal is too quiet to have a meaningful peak.
  final double? dominantFrequencyHz;
}

/// Everything the acoustic screen shows for one audio frame.
class AcousticSnapshot {
  const AcousticSnapshot({
    required this.dbfs,
    required this.splA,
    required this.splC,
    required this.splZ,
    required this.peakHoldSpl,
    required this.isClipped,
    required this.spectrum,
    required this.source,
    required this.timestamp,
  });

  /// Unweighted level relative to full scale.
  final double dbfs;
  final double splA;
  final double splC;
  final double splZ;

  /// Highest SPL since the last reset, in the selected weighting.
  final double peakHoldSpl;
  final bool isClipped;
  final SpectrumResult spectrum;
  final String source;
  final DateTime timestamp;

  double splFor(AcousticWeighting w) => switch (w) {
    AcousticWeighting.aWeighted => splA,
    AcousticWeighting.cWeighted => splC,
    AcousticWeighting.zWeighted => splZ,
  };
}

/// The official air quality indices that the app knows. They are
/// different scales for the same air, so a number means nothing without its
/// scale.
enum AirQualityScale {
  india('India AQI'),
  european('European AQI'),
  uk('UK DAQI'),
  china('China AQI'),
  korea('Korea CAI'),
  canada('Canada AQHI'),
  us('US AQI');

  const AirQualityScale(this.label);
  final String label;
}

/// A monitoring station whose readings replace modelled ones.
class StationInfo {
  const StationInfo({
    required this.name,
    required this.provider,
    required this.distanceKm,
    required this.measuredAt,
  });
  final String name;

  /// Who runs it or publishes its data, for attribution.
  final String provider;
  final double distanceKm;
  final DateTime measuredAt;
}

/// Outdoor data for one place. Any field may be null after a partial failure.
class EnvironmentalSnapshot {
  const EnvironmentalSnapshot({
    required this.fetchedAt,
    this.airQuality,
    this.localAirQuality,
    this.localScale,
    this.pm25,
    this.pm10,
    this.uvIndex,
    this.temperatureC,
    this.relativeHumidity,
    this.surfacePressureHpa,
    this.pressureMslHpa,
    this.isStale = false,
    this.station,
    this.stationKinds = const {},
    this.modelMean,
  });
  final DateTime fetchedAt;

  /// On the US scale. No index is official worldwide, and this one is the most
  /// used internationally.
  final double? airQuality;

  /// On [localScale], the official one of the country.
  final double? localAirQuality;
  final AirQualityScale? localScale;
  final double? pm25;
  final double? pm10;
  final double? uvIndex;
  final double? temperatureC;
  final double? relativeHumidity;
  final double? surfacePressureHpa;
  final double? pressureMslHpa;
  final bool isStale;

  /// The station that measured [stationKinds]. Everything else is modelled.
  final StationInfo? station;
  final Set<QuantityKind> stationKinds;

  /// Modelled averages, to complete an index where a station lacks a pollutant.
  final PollutantMean? modelMean;
}

class HistoryPoint {
  const HistoryPoint(this.timestamp, this.value);
  final DateTime timestamp;
  final double value;
}
