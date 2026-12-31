import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/main.dart' as app;

/// Walks through the real app, with its native code, on an iPhone Simulator.
/// The simulator has no motion sensors, barometer or camera, so this checks
/// that the app starts, reaches the native side and copes without them.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  // The app redraws all the time, so it never settles.
  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds * 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
  }

  testWidgets('every screen works on an iPhone', (tester) async {
    app.main();
    await waitFor(tester, find.text('I understand'));
    await binding.takeScreenshot('1_notice');
    await tester.tap(find.text('I understand'));

    // The simulator has only the steps that need no motion sensor.
    await waitFor(tester, find.text('What this device can measure'));
    await wait(tester, 1);
    await binding.takeScreenshot('1a_setup_sensors');
    await tester.tap(find.text('Next'));
    await waitFor(tester, find.text('Altitude and outdoor data'));
    await wait(tester, 1);
    await binding.takeScreenshot('1b_setup_location');
    await tester.tap(find.text('Next'));
    await waitFor(tester, find.text('Sound level'));
    await wait(tester, 1);
    await binding.takeScreenshot('1c_setup_sound');
    await tester.tap(find.text('Start measuring'));

    await waitFor(tester, find.text('Outdoor temperature'));
    await wait(tester, 5);
    await binding.takeScreenshot('2_dashboard');
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -600),
    );
    await wait(tester, 1);
    await binding.takeScreenshot('3_dashboard_outdoor');

    await tester.tap(find.text('Sound'));
    await waitFor(tester, find.text('Start microphone'));
    await tester.tap(find.text('Start microphone'));
    await wait(tester, 4);
    await binding.takeScreenshot('4_sound');

    await tester.tap(find.text('Sensors'));
    await waitFor(tester, find.text('Barometer'));
    // The native side answered: without it, sources are "Not reported".
    expect(find.text('Not reported by this phone'), findsNothing);
    await wait(tester, 1);
    await binding.takeScreenshot('5_sensors');

    await tester.tap(find.text('Settings'));
    await waitFor(tester, find.text('Microphone trim'));
    await wait(tester, 1);
    await binding.takeScreenshot('6_settings');
  });
}
