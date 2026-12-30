import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/station_server.dart';

void main() {
  test('takes only complete https addresses', () {
    expect(parseStationServer(''), isNull);
    expect(parseStationServer('physsense.example.workers.dev'), isNull);
    expect(parseStationServer('http://physsense.example.workers.dev'), isNull);
    expect(
      parseStationServer(' https://physsense.example.workers.dev '),
      Uri.https('physsense.example.workers.dev'),
    );
  });
}
