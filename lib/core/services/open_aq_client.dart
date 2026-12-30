import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../physics/air_quality.dart';
import 'service_interfaces.dart';

/// Measurements of one station.
class StationReading {
  const StationReading({
    required this.info,
    required this.scale,
    required this.mean,
    this.pm25,
    this.pm10,
  });
  final StationInfo info;
  final AirQualityScale scale;

  /// Latest hourly means, µg/m³.
  final double? pm25;
  final double? pm10;

  /// Averages up to [StationInfo.measuredAt].
  final PollutantMean mean;
}

/// Nearest working air quality station, from OpenAQ through the project's own
/// server (`server/`). Only the area is sent, to about 11 km; the nearest
/// station is picked on the phone.
class OpenAqClient {
  OpenAqClient({
    required this._server,
    http.Client? client,
    this._clock = DateTime.now,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();

  static const Duration cacheTtl = Duration(minutes: 10);
  static const Duration retryDelay = Duration(minutes: 1);

  /// Stations silent for longer are passed over. National networks often reach
  /// OpenAQ two to four hours late.
  static const Duration maxAge = Duration(hours: 6);

  static const double _maxDistanceKm = 25;
  static const int _maxStationsTried = 3;

  final Uri _server;
  final http.Client _client;
  final DateTime Function() _clock;
  final Duration timeout;

  String? _place;
  StationReading? _reading;
  DateTime? _checkedAt;
  bool _failed = false;

  /// Null when no station within 25 km has recent particle data, or on
  /// failure with nothing recent in memory. Never throws.
  Future<StationReading?> nearest(
    double latitude,
    double longitude, {
    bool forceRefresh = false,
  }) async {
    final lat = latitude.toStringAsFixed(2);
    final lon = longitude.toStringAsFixed(2);
    final place = '$lat,$lon';
    if (place != _place) {
      _place = place;
      _reading = null;
      _checkedAt = null;
    }
    final checked = _checkedAt;
    if (checked != null && !forceRefresh) {
      final age = _clock().difference(checked);
      if (!age.isNegative && age < (_failed ? retryDelay : cacheTtl)) {
        return _recent(_reading);
      }
    }
    StationReading? found;
    var failed = false;
    try {
      found = await _find(latitude, longitude);
    } on Object {
      failed = true;
    }
    // Another place may have been asked for meanwhile.
    if (place != _place) return failed ? null : found;
    _checkedAt = _clock();
    _failed = failed;
    if (!failed) _reading = found;
    return _recent(_reading);
  }

  StationReading? _recent(StationReading? r) =>
      r != null && _clock().difference(r.info.measuredAt) <= maxAge ? r : null;

  Future<StationReading?> _find(double lat, double lon) async {
    final results = await _get('/v1/stations', {
      'lat': _area(lat),
      'lon': _area(lon),
    });
    final now = _clock();
    final stations =
        <_Station>[for (final json in results) ?_Station.parse(json, lat, lon)]
            .where(
              (s) =>
                  s.distanceKm <= _maxDistanceKm &&
                  now.difference(s.lastSeen) <= maxAge,
            )
            .toList()
          ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    for (final station in stations.take(_maxStationsTried)) {
      final reading = await _read(station, now);
      if (reading != null) return reading;
    }
    return null;
  }

  Future<StationReading?> _read(_Station station, DateTime now) async {
    final series = <Pollutant, List<({DateTime end, double value})>>{};
    await Future.wait([
      for (final MapEntry(key: pollutant, value: sensor)
          in station.sensors.entries)
        _get('/v1/sensors/${sensor.id}/hours').then((hours) {
          series[pollutant] = [
            for (final h in hours) ?_hour(h, pollutant, sensor.unit, now),
          ]..sort((a, b) => a.end.compareTo(b.end));
        }),
    ]);

    final latest = [
      for (final p in [Pollutant.pm25, Pollutant.pm10]) ?series[p]?.lastOrNull,
    ];
    if (latest.isEmpty) return null;
    final measuredAt = latest
        .map((h) => h.end)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    if (now.difference(measuredAt) > maxAge) return null;

    double? current(Pollutant p) {
      final last = series[p]?.lastOrNull;
      return last == null || now.difference(last.end) > maxAge
          ? null
          : last.value;
    }

    double? mean(Pollutant p, int hours) {
      final since = measuredAt.subtract(Duration(hours: hours));
      final values = [
        for (final h in series[p] ?? const <({DateTime end, double value})>[])
          if (h.end.isAfter(since)) h.value,
      ];
      if (values.isEmpty || values.length * 3 < hours * 2) return null;
      return values.reduce((a, b) => a + b) / values.length;
    }

    return StationReading(
      info: StationInfo(
        name: station.name,
        provider: station.provider,
        distanceKm: station.distanceKm,
        measuredAt: measuredAt,
      ),
      scale: scaleForTimezone(station.timezone),
      pm25: current(Pollutant.pm25),
      pm10: current(Pollutant.pm10),
      mean: mean,
    );
  }

  static ({DateTime end, double value})? _hour(
    Object? json,
    Pollutant pollutant,
    String unit,
    DateTime now,
  ) {
    if (json
        case {
          'value': final num value,
          'period': {'datetimeTo': {'utc': final String utc}},
        }
        when value.isFinite && value >= 0) {
      if (json case {'flagInfo': {'hasFlags': true}}) return null;
      final end = DateTime.tryParse(utc);
      final converted = _toMicrograms(pollutant, value.toDouble(), unit);
      if (end == null || converted == null) return null;
      // An hour still running ends in the future and is incomplete.
      return end.isAfter(now) ? null : (end: end, value: converted);
    }
    return null;
  }

  static double? _toMicrograms(Pollutant p, double value, String unit) {
    final perPpb = p.microgramsPerPpb;
    return switch (unit) {
      'µg/m³' || 'μg/m³' || 'ug/m3' => value,
      'mg/m³' => value * 1000,
      'ppb' when perPpb != null => value * perPpb,
      'ppm' when perPpb != null => value * 1000 * perPpb,
      _ => null,
    };
  }

  static String _area(double degrees) {
    final text = degrees.toStringAsFixed(1);
    return text == '-0.0' ? '0.0' : text;
  }

  Future<List<Object?>> _get(String path, [Map<String, String>? query]) async {
    final response = await _client
        .get(_server.replace(path: path, queryParameters: query))
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw http.ClientException(
        'Station server answered ${response.statusCode}',
      );
    }
    if (jsonDecode(utf8.decode(response.bodyBytes)) case {
      'results': final List<Object?> results,
    }) {
      return results;
    }
    throw const FormatException('Unexpected OpenAQ response');
  }
}

class _Station {
  const _Station({
    required this.name,
    required this.provider,
    required this.timezone,
    required this.distanceKm,
    required this.lastSeen,
    required this.sensors,
  });
  final String name;
  final String provider;
  final String? timezone;
  final double distanceKm;
  final DateTime lastSeen;
  final Map<Pollutant, ({int id, String unit})> sensors;

  /// Null for mobile stations, those without a particle sensor, and low-cost
  /// sensors: they overread in damp air and may stand on someone's balcony.
  static _Station? parse(Object? json, double lat, double lon) {
    if (json case {
      'coordinates': {
        'latitude': final num stationLat,
        'longitude': final num stationLon,
      },
      'datetimeLast': {'utc': final String utc},
      'sensors': final List<Object?> list,
    }) {
      final lastSeen = DateTime.tryParse(utc);
      final sensors = <Pollutant, ({int id, String unit})>{};
      for (final sensor in list) {
        if (sensor case {
          'id': final int id,
          'parameter': {'name': final String name, 'units': final String unit},
        }) {
          final pollutant = Pollutant.values.asNameMap()[name];
          if (pollutant == null) continue;
          sensors.putIfAbsent(pollutant, () => (id: id, unit: unit));
        }
      }
      // The flag is missing on some official stations, but only those also
      // measure gases.
      final isReference = json['isMonitor'] == true || sensors.length >= 3;
      if (lastSeen == null ||
          !isReference ||
          json['isMobile'] == true ||
          !(sensors.containsKey(Pollutant.pm25) ||
              sensors.containsKey(Pollutant.pm10))) {
        return null;
      }
      return _Station(
        name: switch (json['name'] ?? json['locality']) {
          final String s when s.trim().isNotEmpty => s.trim(),
          _ => 'Unnamed station',
        },
        provider: switch (json['provider']) {
          {'name': final String s} when s.trim().isNotEmpty => s.trim(),
          _ => 'OpenAQ',
        },
        timezone: switch (json['timezone']) {
          final String s => s,
          _ => null,
        },
        distanceKm: kilometresBetween(
          lat,
          lon,
          stationLat.toDouble(),
          stationLon.toDouble(),
        ),
        lastSeen: lastSeen,
        sensors: sensors,
      );
    }
    return null;
  }
}

/// Models for everything, with a nearby station's measurements in their place
/// where there are any.
class StationFirstEnvironmentClient implements EnvironmentClient {
  StationFirstEnvironmentClient({
    required this._models,
    required this._stations,
  });

  final EnvironmentClient _models;
  final OpenAqClient _stations;

  @override
  Future<EnvironmentalSnapshot?> fetch(
    double latitude,
    double longitude, {
    bool forceRefresh = false,
  }) async {
    final (model, station) = await (
      _models.fetch(latitude, longitude, forceRefresh: forceRefresh),
      _stations.nearest(latitude, longitude, forceRefresh: forceRefresh),
    ).wait;
    if (station == null) return model;
    final scale = station.scale;
    // A pollutant that the station lacks comes from the model, but without
    // measured particles the whole index does.
    double? index(AirQualityScale scale) {
      final hours = particleHours(scale);
      if (station.mean(Pollutant.pm25, hours) == null &&
          station.mean(Pollutant.pm10, hours) == null) {
        return null;
      }
      return airQualityIndex(
        scale,
        (p, n) => station.mean(p, n) ?? model?.modelMean?.call(p, n),
      );
    }

    final international = index(AirQualityScale.us);
    final local = index(scale);
    return EnvironmentalSnapshot(
      fetchedAt: model?.fetchedAt ?? station.info.measuredAt,
      airQuality: international ?? model?.airQuality,
      localAirQuality: local ?? model?.localAirQuality,
      localScale: scale,
      pm25: station.pm25 ?? model?.pm25,
      pm10: station.pm10 ?? model?.pm10,
      uvIndex: model?.uvIndex,
      temperatureC: model?.temperatureC,
      relativeHumidity: model?.relativeHumidity,
      surfacePressureHpa: model?.surfacePressureHpa,
      pressureMslHpa: model?.pressureMslHpa,
      isStale: model?.isStale ?? false,
      station: station.info,
      stationKinds: {
        if (international != null) QuantityKind.airQuality,
        if (local != null) QuantityKind.localAirQuality,
        if (station.pm25 != null) QuantityKind.pm25,
        if (station.pm10 != null) QuantityKind.pm10,
      },
    );
  }
}
