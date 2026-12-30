import 'package:material_ui/material_ui.dart';

import '../core/app_platform.dart';
import '../core/controller/telemetry_controller.dart';
import '../core/services/service_interfaces.dart';

class _Disclosure {
  const _Disclosure({
    required this.title,
    required this.icon,
    required this.what,
    required this.why,
    required this.where,
  });
  final String title;
  final IconData icon;
  final String what;
  final String why;
  final String where;

  static _Disclosure of(AppPermission p) => switch (p) {
    AppPermission.location => const _Disclosure(
      title: 'Use your location?',
      icon: Icons.place_outlined,
      what: 'Your location and satellite altitude.',
      why:
          'To look up outdoor weather and air quality for your area, and to '
          'improve the altitude estimate.',
      where:
          'Coordinates rounded to about 1 km are sent to Open-Meteo, and your '
          'area (about 11 km) to our server, which asks OpenAQ for a measuring '
          'station. Connections are encrypted, and no location history is '
          'kept.',
    ),
    AppPermission.microphone => const _Disclosure(
      title: 'Use the microphone?',
      icon: Icons.mic_none,
      what: 'Live sound from the microphone.',
      why: 'To estimate the sound level and show its frequencies.',
      where:
          'Sound is analysed in memory on this phone. It is never recorded, '
          'saved or sent anywhere.',
    ),
    AppPermission.activityRecognition when isWebApp => const _Disclosure(
      title: 'Use motion sensors?',
      icon: Icons.screen_rotation_outlined,
      what: 'Movement, rotation and compass direction.',
      why: 'To show acceleration, vibration, tilt, rotation and heading.',
      where:
          'Readings are processed on this device and never sent anywhere. They '
          'are included in a recording only if you make one and share it.',
    ),
    AppPermission.activityRecognition => const _Disclosure(
      title: 'Use motion activity?',
      icon: Icons.directions_walk,
      what: "Step counts, and on iPhone also the barometer's air pressure.",
      why: 'To show your step cadence, and on iPhone pressure and altitude.',
      where:
          'Readings are processed on this phone and never sent anywhere. They '
          'are included in a recording only if you make one and share it.',
    ),
    AppPermission.camera => const _Disclosure(
      title: 'Use the camera?',
      icon: Icons.photo_camera_outlined,
      what: 'Camera exposure settings: ISO, shutter time and aperture.',
      why: 'To estimate how bright the scene is.',
      where:
          'No photo or video is taken or saved, and nothing is sent anywhere.',
    ),
  };
}

/// The only route to a system permission prompt. Call it from a user tap.
/// Returns whether the permission is granted at the end.
Future<bool> ensurePermission(
  BuildContext context,
  TelemetryController controller,
  AppPermission permission,
) async {
  final state = controller.permissionState(permission);
  if (state == PermissionOutcome.granted) return true;
  if (state == PermissionOutcome.permanentlyDenied) {
    await _offerSettings(context, controller, permission);
    return false;
  }

  final proceed = await showDialog<bool>(
    context: context,
    barrierDismissible: !_mustLeadToPrompt(context),
    builder: (context) => _DisclosureDialog(_Disclosure.of(permission)),
  );
  if (proceed != true) return false;

  final PermissionOutcome outcome;
  try {
    outcome = await controller.requestPermission(permission);
  } on Object {
    // The platform could not show its prompt; the user can tap again.
    return false;
  }
  if (outcome == PermissionOutcome.permanentlyDenied && context.mounted) {
    await _offerSettings(context, controller, permission);
  }
  return outcome == PermissionOutcome.granted;
}

/// App Store guideline 5.1.1(iv): a message before the system prompt must lead
/// on to it, so iOS gets no way to decline here; the prompt itself has one.
/// Google Play expects the opposite.
bool _mustLeadToPrompt(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.iOS;

Future<void> _offerSettings(
  BuildContext context,
  TelemetryController controller,
  AppPermission permission,
) async {
  final name = switch (permission) {
    AppPermission.location => 'Location',
    AppPermission.microphone => 'Microphone',
    AppPermission.activityRecognition =>
      isWebApp ? 'Motion sensor' : 'Motion activity',
    AppPermission.camera => 'Camera',
  };
  if (isWebApp) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('$name access is off'),
        content: const Text(
          'Reload the page to be asked again. If nothing appears, allow it in '
          "your browser's settings for this website. The rest works without "
          'it.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }
  final open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text('$name access is off'),
      content: const Text(
        'The system will not ask again. You can turn access on in Settings. '
        'The rest of the app works without it.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Open settings'),
        ),
      ],
    ),
  );
  if (open == true) await controller.openPermissionSettings();
}

class _DisclosureDialog extends StatelessWidget {
  const _DisclosureDialog(this.info);
  final _Disclosure info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(String heading, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(body, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
    return AlertDialog(
      scrollable: true,
      icon: Icon(info.icon),
      title: Text(info.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row('What is used', info.what),
          row('Why', info.why),
          row('When', 'Only while PhysSense is open on your screen.'),
          row('Where it goes', info.where),
        ],
      ),
      actions: [
        if (!_mustLeadToPrompt(context))
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}
