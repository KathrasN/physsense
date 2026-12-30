import 'package:material_ui/material_ui.dart';

import '../../core/controller/telemetry_controller.dart';
import '../widgets/web_link.dart';

/// What the app must not be used for, and what happens to data. With
/// [firstRun] it can only be left by accepting.
class ComplianceDisclaimerScreen extends StatefulWidget {
  const ComplianceDisclaimerScreen({
    super.key,
    required this.controller,
    this.firstRun = false,
  });
  final TelemetryController controller;
  final bool firstRun;

  @override
  State<ComplianceDisclaimerScreen> createState() =>
      _ComplianceDisclaimerScreenState();
}

class _ComplianceDisclaimerScreenState
    extends State<ComplianceDisclaimerScreen> {
  bool _saving = false;

  Future<void> _accept() async {
    setState(() => _saving = true);
    final c = widget.controller;
    try {
      await c.updateCalibration(
        c.calibration.copyWith(acknowledgedDisclaimer: true),
      );
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) navigator.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firstRun = widget.firstRun;
    return PopScope(
      // As the app's first page, back leaves the app; that skips nothing.
      canPop: !firstRun || !Navigator.of(context).canPop(),
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !firstRun,
          title: Text(firstRun ? 'Before you start' : 'Limits and privacy'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const _Heading('What PhysSense is not'),
            const _Point(
              Icons.medical_services_outlined,
              'Not a medical device',
              'Do not use it to diagnose, monitor or treat anything, or to '
                  'judge risk to your hearing, skin or lungs.',
            ),
            const _Point(
              Icons.health_and_safety_outlined,
              'Not safety equipment',
              'Do not rely on it to warn you of danger, at work or anywhere '
                  'else.',
            ),
            const _Point(
              Icons.explore_off_outlined,
              'Not for navigation',
              'Altitude and heading can be wrong by a lot. Do not use them '
                  'for flying, sailing, climbing or finding your way.',
            ),
            const _Point(
              Icons.balance_outlined,
              'Not a legal measuring instrument',
              'Readings are not certified or traceable to a standard. They '
                  'do not count as evidence for noise, trade or compliance.',
            ),
            const SizedBox(height: 16),
            const _Heading('Your privacy'),
            const _Point(
              Icons.mic_none,
              'Sound stays in memory',
              'The microphone runs only when you start it. Sound is analysed '
                  'in memory and never stored or sent.',
            ),
            const _Point(
              Icons.place_outlined,
              'Location is rounded before it is sent',
              'If you allow location, your coordinates are rounded to 2 '
                  'decimals (about 1 km) and sent to Open-Meteo for weather '
                  'and air quality. To find a measuring station, only your '
                  'area (about 11 km) goes to our server, which asks OpenAQ. '
                  'As with any website, Open-Meteo and our server can see '
                  'your IP address.',
            ),
            const _Point(
              Icons.folder_outlined,
              'You control recordings',
              'Recordings hold readings, never sound. They stay on this '
                  'phone until you share them.',
            ),
            const _Point(
              Icons.person_off_outlined,
              'No accounts, ads or analytics',
              'PhysSense does not track you.',
            ),
            PrivacyPolicyLink(),
          ],
        ),
        bottomNavigationBar: firstRun
            ? SafeArea(
                minimum: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _saving ? null : _accept,
                  child: const Text('I understand'),
                ),
              )
            : null,
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

class _Point extends StatelessWidget {
  const _Point(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(body, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
