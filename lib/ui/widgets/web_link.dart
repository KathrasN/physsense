import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_platform.dart';
import '../../core/station_server.dart';

/// Opens [url] in the browser and says so if that fails.
Future<void> openWebPage(BuildContext context, Uri url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var opened = false;
  try {
    opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  } on Object {
    // Reported below, like a false result.
  }
  if (!opened) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Could not open ${url.host}.')),
    );
  }
}

/// Opens Open-Meteo; its data licence asks for a link.
class OpenMeteoLink extends StatelessWidget {
  const OpenMeteoLink({super.key});

  static final Uri url = Uri.https('open-meteo.com', '/');

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      onPressed: () => unawaited(openWebPage(context, url)),
      icon: const Icon(Icons.open_in_new, size: 18),
      label: const Text('Open-Meteo website'),
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
  );
}

/// Shown in the web version, which has fewer readings.
class AndroidAppLink extends StatelessWidget {
  const AndroidAppLink({super.key});

  static final Uri url = Uri.https(
    'github.com',
    '/KathrasN/physsense/releases/latest',
  );

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      onPressed: () => unawaited(openWebPage(context, url)),
      icon: const Icon(Icons.open_in_new, size: 18),
      label: const Text('Android app'),
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
  );
}

/// Opens the privacy policy, which both stores want within the app. Nothing
/// in builds without a server, because the policy is hosted there. The web
/// version has its own copy next to it.
class PrivacyPolicyLink extends StatelessWidget {
  PrivacyPolicyLink({super.key, Uri? server})
    : _server = server ?? stationServer;
  final Uri? _server;

  Uri? get _url => isWebApp
      ? Uri.base.resolve('privacy.html')
      : _server?.replace(path: '/privacy');

  @override
  Widget build(BuildContext context) => switch (_url) {
    null => const SizedBox.shrink(),
    final url => ListTile(
      leading: const Icon(Icons.policy_outlined),
      title: const Text('Privacy policy'),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => unawaited(openWebPage(context, url)),
    ),
  };
}
