import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/open_meteo_client.dart';

// Bodies as returned by the live API for 52.52, 13.41.
const weatherBody =
    '{"latitude":52.512604,"longitude":13.419517,"elevation":38.0,'
    '"current":{"time":"2026-12-29T18:45","interval":900,'
    '"temperature_2m":7.4,"relative_humidity_2m":70,'
    '"surface_pressure":1007.6,"pressure_msl":1012.3,"uv_index":1.5}}';
const airBody =
    '{"latitude":52.5,"longitude":13.400002,"elevation":38.0,'
    '"timezone":"Europe/Berlin",'
    '"current":{"time":"2026-12-29T18:00","interval":3600,"us_aqi":33,'
    '"european_aqi":30,"pm2_5":10.1,"pm10":14.2,"uv_index":1.25}}';

typedef Reply = FutureOr<http.Response> Function();

class CloseSpy extends http.BaseClient {
  bool closed = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw http.ClientException('unused');
  @override
  void close() => closed = true;
}

http.Response json(String body, [int status = 200]) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final start = DateTime.utc(2026, 1, 1, 12);
  late DateTime now;
  late List<Uri> requests;
  late Reply weather;
  late Reply air;
  late OpenMeteoClient client;

  Never offline() => throw http.ClientException('offline');

  setUp(() {
    now = start;
    requests = [];
    weather = () => json(weatherBody);
    air = () => json(airBody);
    client = OpenMeteoClient(
      clock: () => now,
      timeout: const Duration(milliseconds: 50),
      client: MockClient((request) async {
        requests.add(request.url);
        return request.url.host == 'api.open-meteo.com' ? weather() : air();
      }),
    );
  });

  test(
    'requests exactly the documented URLs with rounded coordinates',
    () async {
      await client.fetch(52.523456, 13.408765);
      expect(requests.map((u) => Uri.decodeFull('$u').replaceAll('%2C', ',')), {
        'https://api.open-meteo.com/v1/forecast?latitude=52.52&longitude=13.41'
            '&current=temperature_2m,relative_humidity_2m,surface_pressure,'
            'pressure_msl,uv_index',
        'https://air-quality-api.open-meteo.com/v1/air-quality?latitude=52.52'
            '&longitude=13.41&current=pm2_5,pm10,us_aqi,european_aqi,uv_index'
            '&hourly=pm2_5,pm10,nitrogen_dioxide,sulphur_dioxide,'
            'carbon_monoxide,ozone&past_hours=23&forecast_hours=1'
            '&timezone=auto',
      });
    },
  );

  test('maps every field', () async {
    final s = (await client.fetch(52.52, 13.41))!;
    expect(s.temperatureC, 7.4);
    expect(s.relativeHumidity, 70);
    expect(s.surfacePressureHpa, 1007.6);
    expect(s.pressureMslHpa, 1012.3);
    expect(s.uvIndex, 1.5);
    expect(s.localAirQuality, 30);
    expect(s.airQuality, 33);
    expect(s.pm25, 10.1);
    expect(s.pm10, 14.2);
    expect(s.fetchedAt, start);
    expect(s.isStale, isFalse);
  });

  group('the local index is on the scale of the place', () {
    String body(String? timezone, {int hours = 24, Object pm25 = 105}) =>
        jsonEncode({
          'timezone': ?timezone,
          'current': {'us_aqi': 33, 'european_aqi': 30, 'pm2_5': 10.1},
          'hourly': {
            'pm2_5': List.filled(hours, pm25),
            'pm10': List.filled(hours, 50),
            // Only the last 8 hours count: 2 mg/m³ is index 100.
            'carbon_monoxide': [
              ...List.filled(hours < 8 ? 0 : hours - 8, 30000),
              ...List.filled(hours < 8 ? hours : 8, 2000),
            ],
          },
        });

    for (final (timezone, scale, value) in [
      ('Asia/Kolkata', AirQualityScale.india, 250.0),
      ('Europe/Berlin', AirQualityScale.european, 30.0),
      ('America/New_York', AirQualityScale.us, 33.0),
      (null, AirQualityScale.us, 33.0),
    ]) {
      test('$timezone uses ${scale.label}', () async {
        air = () => json(body(timezone));
        final s = (await client.fetch(28.61, 77.21))!;
        expect(s.localScale, scale);
        expect(s.localAirQuality, closeTo(value, 1e-9));
        expect(s.airQuality, 33);
        expect(s.station, isNull);
      });
    }

    test('too few hours give no Indian index', () async {
      air = () => json(body('Asia/Kolkata', hours: 10));
      final s = (await client.fetch(28.61, 77.21))!;
      expect(s.localAirQuality, isNull);
      expect(s.airQuality, 33);
    });
  });

  test('weather failure keeps air quality, with its UV index', () async {
    weather = offline;
    final s = (await client.fetch(52.52, 13.41))!;
    expect(s.pm25, 10.1);
    expect(s.uvIndex, 1.25);
    expect(s.temperatureC, isNull);
    expect(s.pressureMslHpa, isNull);
    expect(s.isStale, isFalse);
  });

  test('air quality failure keeps weather', () async {
    air = () => json('busy', 503);
    final s = (await client.fetch(52.52, 13.41))!;
    expect(s.pressureMslHpa, 1012.3);
    expect(s.airQuality, isNull);
    expect(s.isStale, isFalse);
  });

  test('a partial result is retried early, only for what failed', () async {
    air = offline;
    await client.fetch(52.52, 13.41);
    now = start.add(const Duration(seconds: 30));
    await client.fetch(52.52, 13.41);
    expect(requests, hasLength(2));

    air = () => json(airBody);
    now = start.add(const Duration(minutes: 2));
    final s = (await client.fetch(52.52, 13.41))!;
    expect(requests, hasLength(3));
    expect(requests.last.host, 'air-quality-api.open-meteo.com');
    expect(s.localAirQuality, 30);
    expect(s.airQuality, 33);
    expect(s.fetchedAt, start, reason: 'the weather part is that old');
  });

  test('cache is used inside 10 minutes and refreshed at 10', () async {
    await client.fetch(52.52, 13.41);
    now = start.add(const Duration(minutes: 9, seconds: 59));
    expect((await client.fetch(52.5212, 13.4088))!.fetchedAt, start);
    expect(requests, hasLength(2));
    now = start.add(const Duration(minutes: 10));
    expect((await client.fetch(52.52, 13.41))!.fetchedAt, now);
    expect(requests, hasLength(4));
  });

  test('forceRefresh bypasses the cache', () async {
    await client.fetch(52.52, 13.41);
    await client.fetch(52.52, 13.41, forceRefresh: true);
    expect(requests, hasLength(4));
  });

  test('total failure serves the old data as stale, then recovers', () async {
    await client.fetch(52.52, 13.41);
    weather = offline;
    air = offline;
    now = start.add(const Duration(minutes: 20));
    final stale = (await client.fetch(52.52, 13.41))!;
    expect(stale.isStale, isTrue);
    expect(stale.fetchedAt, start);
    expect(stale.temperatureC, 7.4);
    expect(stale.pm10, 14.2);

    weather = () => json(weatherBody);
    air = () => json(airBody);
    now = start.add(const Duration(minutes: 22));
    final fresh = (await client.fetch(52.52, 13.41))!;
    expect(fresh.isStale, isFalse);
    expect(fresh.fetchedAt, now);
  });

  test('partial failure fills from cache and marks the result stale', () async {
    await client.fetch(52.52, 13.41);
    air = offline;
    weather = () => json(weatherBody.replaceFirst('7.4', '9.9'));
    now = start.add(const Duration(minutes: 11));
    final s = (await client.fetch(52.52, 13.41))!;
    expect(s.temperatureC, 9.9);
    expect(s.pm25, 10.1);
    expect(s.isStale, isTrue);
    expect(s.fetchedAt, start);
  });

  test('another place never gets this place\'s data', () async {
    await client.fetch(52.52, 13.41);
    weather = offline;
    air = offline;
    expect(await client.fetch(52.53, 13.41), isNull);
  });

  test('a total failure with nothing cached is retried at once', () async {
    weather = offline;
    air = offline;
    expect(await client.fetch(52.52, 13.41), isNull);
    weather = () => json(weatherBody);
    air = () => json(airBody);
    expect((await client.fetch(52.52, 13.41))!.localAirQuality, 30);
  });

  for (final (name, body) in [
    ('truncated JSON', '{"current":{"temperature_2m":7'),
    ('HTML', '<html></html>'),
    ('a JSON array', '[1,2]'),
    ('no current block', '{"latitude":52.5}'),
    ('current of the wrong type', '{"current":[7.4]}'),
    ('API error', '{"error":true,"reason":"x","current":{"pm10":1}}'),
  ]) {
    test('malformed body is a failure: $name', () async {
      weather = () => json(body);
      air = () => json(body);
      expect(await client.fetch(52.52, 13.41), isNull);
    });
  }

  test('drops mistyped, null and non-finite fields only', () async {
    weather = () => json(
      '{"current":{"temperature_2m":"7.4","relative_humidity_2m":null,'
      '"surface_pressure":1e999,"pressure_msl":1012.3}}',
    );
    final s = (await client.fetch(52.52, 13.41))!;
    expect(s.temperatureC, isNull);
    expect(s.relativeHumidity, isNull);
    expect(s.surfacePressureHpa, isNull);
    expect(s.pressureMslHpa, 1012.3);
  });

  test('a hanging endpoint times out without losing the other', () async {
    weather = () => Completer<http.Response>().future;
    final s = (await client.fetch(52.52, 13.41))!;
    expect(s.temperatureC, isNull);
    expect(s.pm25, 10.1);
  });

  test('both requests are in flight together and callers coalesce', () async {
    final gate = Completer<void>();
    weather = () => gate.future.then((_) => json(weatherBody));
    air = () => gate.future.then((_) => json(airBody));
    final a = client.fetch(52.52, 13.41);
    final b = client.fetch(52.5201, 13.4099, forceRefresh: true);
    await pumpEventQueue();
    expect(requests.map((u) => u.host).toSet(), hasLength(2));
    expect(requests, hasLength(2));
    gate.complete();
    expect((await a)!.temperatureC, 7.4);
    expect((await b)!.temperatureC, 7.4);
  });

  test('invalid coordinates send nothing', () async {
    expect(await client.fetch(double.nan, 0), isNull);
    expect(await client.fetch(90.1, 0), isNull);
    expect(await client.fetch(0, -181), isNull);
    expect(requests, isEmpty);
  });

  test('negative zero shares the cache entry of zero', () async {
    await client.fetch(-0.001, 0.001);
    await client.fetch(0, 0);
    expect(requests, hasLength(2));
    expect(requests.first.queryParameters['latitude'], '0.00');
  });

  test('dispose leaves an injected client open', () {
    final spy = CloseSpy();
    OpenMeteoClient(client: spy).dispose();
    expect(spy.closed, isFalse);
  });

  test('dispose closes a client it created', () {
    final spy = CloseSpy();
    http.runWithClient(() => OpenMeteoClient().dispose(), () => spy);
    expect(spy.closed, isTrue);
  });
}
