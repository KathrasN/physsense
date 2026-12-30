import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../physics/air_quality.dart';
import 'service_interfaces.dart';

/// Outdoor conditions from Open-Meteo. Coordinates are rounded to two decimals
/// (about 1 km) before they leave the device. The cache is in memory only.
class OpenMeteoClient implements EnvironmentClient {
  OpenMeteoClient({
    http.Client? client,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _clock = clock ?? DateTime.now;

  static const Duration cacheTtl = Duration(minutes: 10);

  /// How soon a failed endpoint is tried again while other data is available.
  static const Duration retryDelay = Duration(minutes: 1);

  static const int _maxPlaces = 8;
  static const List<String> _weatherFields = [
    'temperature_2m',
    'relative_humidity_2m',
    'surface_pressure',
    'pressure_msl',
    'uv_index',
  ];
  static const List<String> _airFields = [
    'pm2_5',
    'pm10',
    'us_aqi',
    'european_aqi',
    'uv_index',
  ];

  /// Most indices need averages, so the last 24 hours are fetched too.
  static const Map<Pollutant, String> _hourlyFields = {
    Pollutant.pm25: 'pm2_5',
    Pollutant.pm10: 'pm10',
    Pollutant.no2: 'nitrogen_dioxide',
    Pollutant.so2: 'sulphur_dioxide',
    Pollutant.co: 'carbon_monoxide',
    Pollutant.o3: 'ozone',
  };

  final Duration timeout;
  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _clock;
  final Map<String, _Place> _places = {};

  @override
  Future<EnvironmentalSnapshot?> fetch(
    double latitude,
    double longitude, {
    bool forceRefresh = false,
  }) async {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return null;
    }
    final lat = _round(latitude);
    final lon = _round(longitude);
    final key = '$lat,$lon';
    final place = _places.remove(key) ?? _Place();
    _places[key] = place;
    if (_places.length > _maxPlaces) _places.remove(_places.keys.first);

    final hasData = place.weather.data != null || place.air.data != null;
    await Future.wait([
      _refresh(
        place.weather,
        Uri.https('api.open-meteo.com', '/v1/forecast', {
          'latitude': lat,
          'longitude': lon,
          'current': _weatherFields.join(','),
        }),
        _weatherFields,
        force: forceRefresh,
        mayWait: hasData,
      ),
      _refresh(
        place.air,
        Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {
          'latitude': lat,
          'longitude': lon,
          'current': _airFields.join(','),
          'hourly': _hourlyFields.values.join(','),
          'past_hours': '23',
          'forecast_hours': '1',
          // The place's own time zone tells which index is used there.
          'timezone': 'auto',
        }),
        _airFields,
        force: forceRefresh,
        mayWait: hasData,
      ),
    ]);
    return _snapshot(place);
  }

  /// Closes the HTTP client only if this object created it.
  void dispose() {
    if (_ownsClient) _client.close();
  }

  static String _round(double degrees) {
    final text = degrees.toStringAsFixed(2);
    return text == '-0.00' ? '0.00' : text;
  }

  Future<void> _refresh(
    _Endpoint endpoint,
    Uri uri,
    List<String> fields, {
    required bool force,
    required bool mayWait,
  }) {
    final pending = endpoint.pending;
    if (pending != null) return pending;
    if (!force) {
      final failedAt = endpoint.failedAt;
      if (failedAt == null) {
        if (_isWithin(endpoint.fetchedAt, cacheTtl)) return Future.value();
      } else if (mayWait && _isWithin(failedAt, retryDelay)) {
        return Future.value();
      }
    }
    return endpoint.pending = _load(endpoint, uri, fields).whenComplete(() {
      endpoint.pending = null;
    });
  }

  bool _isWithin(DateTime? since, Duration limit) {
    if (since == null) return false;
    final age = _clock().difference(since);
    // A negative age means the device clock was set back.
    return !age.isNegative && age < limit;
  }

  Future<void> _load(_Endpoint endpoint, Uri uri, List<String> fields) async {
    try {
      final response = await _client.get(uri).timeout(timeout);
      final body = _body(response);
      final data = body == null ? null : _current(body, fields);
      if (data != null) {
        final timezone = body!['timezone'];
        endpoint
          ..data = data
          ..timezone = timezone is String ? timezone : null
          ..hours = _hours(body['hourly'])
          ..fetchedAt = _clock()
          ..failedAt = null;
        return;
      }
    } catch (_) {
      // Offline, timed out, closed or malformed: all count as a failure.
    }
    endpoint.failedAt = _clock();
  }

  static Map<String, Object?>? _body(http.Response response) {
    if (response.statusCode != 200) return null;
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    return body is Map<String, Object?> && body['error'] != true ? body : null;
  }

  static Map<Pollutant, List<num?>> _hours(Object? hourly) => {
    if (hourly is Map<String, Object?>)
      for (final MapEntry(key: pollutant, value: field)
          in _hourlyFields.entries)
        if (hourly[field] case final List<Object?> values)
          pollutant: [
            for (final v in values) v is num && v.isFinite && v >= 0 ? v : null,
          ],
  };

  /// Null when less than two thirds of the hours are known.
  static double? _mean(List<num?>? values, int hours) {
    if (values == null) return null;
    final recent = values
        .skip(values.length > hours ? values.length - hours : 0)
        .nonNulls
        .toList();
    if (recent.isEmpty || recent.length * 3 < hours * 2) return null;
    return recent.reduce((a, b) => a + b) / recent.length;
  }

  static Map<String, double>? _current(
    Map<String, Object?> body,
    List<String> fields,
  ) {
    final current = body['current'];
    if (current is! Map<String, Object?>) return null;
    final data = <String, double>{};
    for (final field in fields) {
      final value = current[field];
      if (value is num && value.isFinite) data[field] = value.toDouble();
    }
    return data.isEmpty ? null : data;
  }

  EnvironmentalSnapshot? _snapshot(_Place place) {
    final weather = place.weather;
    final air = place.air;
    final used = [weather, air].where((e) => e.data != null).toList();
    if (used.isEmpty) return null;
    final scale = air.data == null ? null : scaleForTimezone(air.timezone);
    final hours = air.hours;
    double? mean(Pollutant p, int n) => _mean(hours[p], n);
    return EnvironmentalSnapshot(
      // The oldest part, so that the age shown is never understated.
      fetchedAt: used
          .map((e) => e.fetchedAt!)
          .reduce((a, b) => a.isBefore(b) ? a : b),
      temperatureC: weather.data?['temperature_2m'],
      relativeHumidity: weather.data?['relative_humidity_2m'],
      surfacePressureHpa: weather.data?['surface_pressure'],
      pressureMslHpa: weather.data?['pressure_msl'],
      pm25: air.data?['pm2_5'],
      pm10: air.data?['pm10'],
      airQuality: air.data?['us_aqi'],
      localScale: scale,
      localAirQuality: switch (scale) {
        AirQualityScale.european => air.data?['european_aqi'],
        AirQualityScale.us => air.data?['us_aqi'],
        null => null,
        _ => airQualityIndex(scale, mean),
      },
      uvIndex: weather.data?['uv_index'] ?? air.data?['uv_index'],
      isStale: used.any((e) => e.failedAt != null),
      modelMean: air.data == null ? null : mean,
    );
  }
}

class _Place {
  final _Endpoint weather = _Endpoint();
  final _Endpoint air = _Endpoint();
}

class _Endpoint {
  Map<String, double>? data;

  /// Air quality only.
  Map<Pollutant, List<num?>> hours = const {};
  String? timezone;
  DateTime? fetchedAt;

  /// Set when the latest attempt failed; [data] is then stale.
  DateTime? failedAt;
  Future<void>? pending;
}
