import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/physics/physics.dart';
import 'package:phys_sense/core/services/open_aq_client.dart';

import '../../support/fake_services.dart';

final DateTime now = DateTime.utc(2026, 1, 2, 12, 20);
final DateTime lastHour = DateTime.utc(2026, 1, 2, 12);

Map<String, Object?> station(
  int id, {
  double latitude = 28.61,
  bool monitor = true,
  bool mobile = false,
  Duration age = Duration.zero,
  Map<String, String> parameters = const {
    'pm25': 'µg/m³',
    'pm10': 'µg/m³',
    'no2': 'ppb',
  },
}) => {
  'id': id,
  'name': 'Station $id',
  'timezone': 'Asia/Kolkata',
  'provider': {'id': 1, 'name': 'CPCB'},
  'isMobile': mobile,
  'isMonitor': monitor,
  'coordinates': {'latitude': latitude, 'longitude': 77.21},
  'datetimeLast': {'utc': lastHour.subtract(age).toIso8601String()},
  'sensors': [
    for (final (i, e) in parameters.entries.indexed)
      {
        'id': id * 10 + i,
        'parameter': {'id': i, 'name': e.key, 'units': e.value},
      },
  ],
};

List<Object?> hours(double value, {int count = 24, DateTime? last}) => [
  for (var i = 0; i < count; i++)
    {
      'value': value,
      'flagInfo': {'hasFlags': false},
      'period': {
        'datetimeTo': {
          'utc': (last ?? lastHour)
              .subtract(Duration(hours: i))
              .toIso8601String(),
        },
      },
    },
];

void main() {
  late List<http.Request> requests;
  late List<Object?> stations;
  late Map<int, List<Object?>> series;
  late int status;
  late DateTime clock;
  late OpenAqClient client;

  setUp(() {
    requests = [];
    status = 200;
    clock = now;
    stations = [station(1)];
    series = {10: hours(105), 11: hours(100), 12: hours(10)};
    client = OpenAqClient(
      server: Uri.https('stations.test'),
      clock: () => clock,
      client: MockClient((request) async {
        requests.add(request);
        final path = request.url.pathSegments;
        final results = path[1] == 'stations'
            ? stations
            : series[int.parse(path[2])] ?? const <Object?>[];
        return http.Response.bytes(
          utf8.encode(jsonEncode({'results': results})),
          status,
        );
      }),
    );
  });

  test('sends only the area to the server', () async {
    await client.nearest(28.6139, 77.2090);
    final url = requests.first.url;
    expect('$url', 'https://stations.test/v1/stations?lat=28.6&lon=77.2');
    expect('${requests[1].url}', 'https://stations.test/v1/sensors/10/hours');
  });

  test('ignores stations over 25 km away', () async {
    stations = [station(1, latitude: 28.85)];
    expect(await client.nearest(28.6139, 77.2090), isNull);
    expect(requests, hasLength(1));
  });

  test('gives current values and 24-hour averages', () async {
    final r = (await client.nearest(28.61, 77.21))!;
    expect(r.pm25, 105);
    expect(r.pm10, 100);
    expect(r.scale, AirQualityScale.india);
    expect(r.mean(Pollutant.pm25, 24), 105);
    // 10 ppb of nitrogen dioxide.
    expect(r.mean(Pollutant.no2, 24), closeTo(18.8, 0.1));
    expect(r.info.name, 'Station 1');
    expect(r.info.provider, 'CPCB');
    expect(r.info.distanceKm, closeTo(0, 0.01));
    expect(r.info.measuredAt, lastHour);
  });

  test('too few hours give concentrations but no index', () async {
    series[10] = hours(105, count: 5);
    series[11] = hours(100, count: 5);
    final r = (await client.nearest(28.61, 77.21))!;
    expect(r.pm25, 105);
    expect(r.mean(Pollutant.pm25, 24), isNull);
    expect(r.mean(Pollutant.pm25, 1), 105);
  });

  test('prefers the nearest live reference station', () async {
    stations = [
      station(5, monitor: false, parameters: const {'pm25': 'µg/m³'}),
      station(6, age: const Duration(days: 2)),
      station(7, mobile: true),
      station(8, parameters: const {'no2': 'ppb'}),
      station(1, latitude: 28.70),
      station(9, latitude: 28.75),
    ];
    final r = (await client.nearest(28.61, 77.21))!;
    expect(r.info.name, 'Station 1');
    expect(r.info.distanceKm, closeTo(10, 0.1));
  });

  test('passes over a station whose hours are old, flagged or bad', () async {
    stations = [station(2), station(1, latitude: 28.7)];
    series[20] = hours(50, last: lastHour.subtract(const Duration(hours: 7)));
    series[21] = [
      {'value': -999, 'period': <String, Object?>{}},
      'junk',
    ];
    expect((await client.nearest(28.61, 77.21))!.info.name, 'Station 1');
  });

  test('caches, retries a failure, and drops data that is too old', () async {
    await client.nearest(28.61, 77.21);
    final count = requests.length;
    await client.nearest(28.61, 77.21);
    expect(requests, hasLength(count));

    status = 500;
    clock = now.add(const Duration(minutes: 11));
    expect(await client.nearest(28.61, 77.21), isNotNull);
    clock = now.add(const Duration(hours: 7));
    expect(await client.nearest(28.61, 77.21), isNull);
    expect(await client.nearest(10, 10), isNull);
  });

  group('combined with models', () {
    final models = FakeEnvironmentClient();
    Future<EnvironmentalSnapshot?> combined() => StationFirstEnvironmentClient(
      models: models,
      stations: client,
    ).fetch(28.61, 77.21);

    test('the station replaces only what it measures', () async {
      models.snapshot = EnvironmentalSnapshot(
        fetchedAt: now,
        airQuality: 150,
        localAirQuality: 107,
        localScale: AirQualityScale.india,
        pm25: 62,
        temperatureC: 12,
      );
      final s = (await combined())!;
      expect(s.localAirQuality, closeTo(250, 1e-9));
      // 105 lies between 55.4 (150) and 125.4 (200) on the US scale.
      expect(s.airQuality, closeTo(150 + 49.6 / 70 * 50, 1e-9));
      expect(s.pm25, 105);
      expect(s.temperatureC, 12);
      expect(s.stationKinds, {
        QuantityKind.airQuality,
        QuantityKind.localAirQuality,
        QuantityKind.pm25,
        QuantityKind.pm10,
      });
    });

    test('the model fills in a pollutant that the station lacks', () async {
      stations = [
        station(1, parameters: const {'pm25': 'µg/m³'}),
      ];
      models.snapshot = EnvironmentalSnapshot(
        fetchedAt: now,
        modelMean: (p, hours) => p == Pollutant.pm25 ? 1 : 10,
      );
      final s = (await combined())!;
      expect(s.localAirQuality, closeTo(250, 1e-9));
    });

    test('without a station the model stands', () async {
      models.snapshot = EnvironmentalSnapshot(
        fetchedAt: now,
        airQuality: 150,
        localAirQuality: 107,
        localScale: AirQualityScale.india,
      );
      stations = [];
      final s = (await combined())!;
      expect(s.airQuality, 150);
      expect(s.localAirQuality, 107);
      expect(s.station, isNull);
    });

    test('a station alone is enough', () async {
      models.snapshot = null;
      final s = (await combined())!;
      expect(s.pm25, 105);
      expect(s.localScale, AirQualityScale.india);
    });
  });
}
