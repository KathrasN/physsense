/// Address of the project's own server, such as
/// `https://physsense.example.workers.dev`, from
/// `--dart-define-from-file=release.json`. It passes on station data from
/// OpenAQ, whose key must not be in the app, and hosts the privacy policy.
/// Null when not set: air quality is then modelled only.
final Uri? stationServer = parseStationServer(
  const String.fromEnvironment('STATION_SERVER'),
);

Uri? parseStationServer(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri == null || !uri.isScheme('https') || uri.host.isEmpty ? null : uri;
}
