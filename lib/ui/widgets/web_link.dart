import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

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

/// Opens the privacy policy, which both stores want within the app. Nothing
/// in builds without a server, because the policy is hosted there.
class PrivacyPolicyLink extends StatelessWidget {
  PrivacyPolicyLink({super.key, Uri? server})
    : _server = server ?? stationServer;
  final Uri? _server;

  @override
  Widget build(BuildContext context) => switch (_server) {
    null => const SizedBox.shrink(),
    final server => ListTile(
      leading: const Icon(Icons.policy_outlined),
      title: const Text('Privacy policy'),
      trailing: const Icon(Icons.open_in_new),
      onTap: () =>
          unawaited(openWebPage(context, server.replace(path: '/privacy'))),
    ),
  };
}
