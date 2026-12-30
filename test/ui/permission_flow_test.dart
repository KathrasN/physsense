import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phys_sense/core/services/service_interfaces.dart';
import 'package:phys_sense/ui/permission_flow.dart';
import 'package:phys_sense/ui/theme/app_theme.dart';

import '../support/fake_telemetry_controller.dart';

void main() {
  late FakeTelemetryController controller;
  bool? result;

  setUp(() {
    controller = FakeTelemetryController();
    result = null;
  });

  Future<void> start(
    WidgetTester tester, [
    AppPermission permission = AppPermission.microphone,
    TargetPlatform platform = TargetPlatform.android,
  ]) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme().copyWith(platform: platform),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await ensurePermission(
              context,
              controller,
              permission,
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('already granted needs no dialog or request', (tester) async {
    controller.permissions[AppPermission.microphone] =
        PermissionOutcome.granted;
    await start(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(result, isTrue);
    expect(controller.calls, isEmpty);
  });

  testWidgets('requests only after Continue', (tester) async {
    await start(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(controller.calls, isEmpty);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(controller.calls, ['requestPermission:microphone']);
    expect(result, isTrue);
  });

  testWidgets('Not now and tapping outside make no request', (tester) async {
    await start(tester);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    result = null;
    await start(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(controller.calls, isEmpty);
  });

  testWidgets('on iOS the disclosure can only lead to the system prompt', (
    tester,
  ) async {
    await start(tester, AppPermission.microphone, TargetPlatform.iOS);
    expect(find.text('Not now'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(controller.calls, ['requestPermission:microphone']);
  });

  testWidgets('a denial returns false without offering settings', (
    tester,
  ) async {
    controller.nextPermissionOutcome = PermissionOutcome.denied;
    await start(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(find.text('Open settings'), findsNothing);
  });

  testWidgets('known permanent denial goes straight to settings', (
    tester,
  ) async {
    controller.permissions[AppPermission.microphone] =
        PermissionOutcome.permanentlyDenied;
    await start(tester);
    expect(find.text('Continue'), findsNothing);
    expect(controller.calls, isEmpty);
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(controller.calls, ['openPermissionSettings']);
    expect(result, isFalse);
  });

  testWidgets('permanent denial from the prompt offers settings', (
    tester,
  ) async {
    controller.nextPermissionOutcome = PermissionOutcome.permanentlyDenied;
    await start(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Open settings'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(controller.calls, ['requestPermission:microphone']);
    expect(result, isFalse);
  });

  for (final permission in AppPermission.values) {
    testWidgets('disclosure for ${permission.name} covers every point', (
      tester,
    ) async {
      await start(tester, permission);
      for (final heading in [
        'What is used',
        'Why',
        'When',
        'Where it goes',
        'Only while PhysSense is open on your screen.',
      ]) {
        expect(find.text(heading), findsOneWidget);
      }
      expect(
        find.textContaining('Open-Meteo'),
        permission == AppPermission.location ? findsOneWidget : findsNothing,
      );
    });
  }
}
