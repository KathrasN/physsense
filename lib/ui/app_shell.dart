import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/controller/telemetry_controller.dart';
import 'screens/acoustic_lab_screen.dart';
import 'screens/calibration_screen.dart' show CalibrationScreen;
import 'screens/compliance_disclaimer_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/first_setup_screen.dart';
import 'screens/hardware_matrix_screen.dart';
import 'widgets/controller_selector.dart';

/// Loading, then the first-run notice and setup, then the tabs.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => ControllerSelector<(bool, bool, bool)>(
    listenable: controller,
    select: () => (
      controller.isReady,
      controller.calibration.acknowledgedDisclaimer,
      controller.calibration.setupDone,
    ),
    builder: (context, s) => switch (s) {
      (false, _, _) => const Scaffold(
        body: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Starting'),
        ),
      ),
      (true, false, _) => ComplianceDisclaimerScreen(
        controller: controller,
        firstRun: true,
      ),
      (true, true, false) => FirstSetupScreen(controller: controller),
      (true, true, true) => _Tabs(controller: controller),
    },
  );
}

class _Tabs extends StatefulWidget {
  const _Tabs({required this.controller});
  final TelemetryController controller;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  // Dashboard is 0 and also shows the sound level.
  static const int _soundTab = 1;
  int _index = 0;

  void _select(int index) {
    if (index == _index) return;
    // The microphone runs only where its level is on screen.
    if ((index > _soundTab || _index > _soundTab) &&
        widget.controller.isMicrophoneActive) {
      unawaited(widget.controller.stopMicrophone());
    }
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      body: switch (_index) {
        0 => DashboardScreen(controller: c),
        1 => AcousticLabScreen(controller: c),
        2 => HardwareMatrixScreen(controller: c),
        _ => CalibrationScreen(controller: c),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.straighten_outlined),
            selectedIcon: Icon(Icons.straighten),
            label: 'Dashboard',
          ),
          NavigationDestination(icon: Icon(Icons.graphic_eq), label: 'Sound'),
          NavigationDestination(icon: Icon(Icons.memory), label: 'Sensors'),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Settings'),
        ],
      ),
    );
  }
}
