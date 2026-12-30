import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/controller/live_telemetry_controller.dart';
import 'core/controller/telemetry_controller.dart';
import 'core/services/calibration_store.dart';
import 'core/services/export_service.dart';
import 'core/services/location_service.dart';
import 'core/services/open_aq_client.dart';
import 'core/services/open_meteo_client.dart';
import 'core/services/permission_service.dart';
import 'core/services/platform_sensor_bridge.dart';
import 'core/services/service_interfaces.dart';
import 'core/station_server.dart';
import 'ui/app_shell.dart';
import 'ui/theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Roboto Condensed',
    ], await rootBundle.loadString('assets/fonts/LICENSE.txt'));
  });
  runApp(const PhysSenseApp());
}

class PhysSenseApp extends StatefulWidget {
  const PhysSenseApp({
    super.key,
    this.controller,
    this.themeMode = ThemeMode.system,
  });

  /// Injected in tests. When null the app creates and owns a live controller.
  final TelemetryController? controller;
  final ThemeMode themeMode;

  @override
  State<PhysSenseApp> createState() => _PhysSenseAppState();
}

class _PhysSenseAppState extends State<PhysSenseApp>
    with WidgetsBindingObserver {
  late final TelemetryController _controller =
      widget.controller ?? _createLiveController();
  bool _inBackground = false;

  static TelemetryController _createLiveController() => LiveTelemetryController(
    bridge: PlatformSensorBridge(),
    permissionService: HandlerPermissionService(),
    locationService: PlatformLocationService(),
    environmentClient: _createEnvironmentClient(),
    calibrationStore: PrefsCalibrationStore(),
    exportService: ShareExportService(),
  );

  static EnvironmentClient _createEnvironmentClient() {
    final models = OpenMeteoClient();
    return switch (stationServer) {
      null => models,
      final server => StationFirstEnvironmentClient(
        models: models,
        stations: OpenAqClient(server: server),
      ),
    };
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  Future<void> _start() async {
    await _controller.initialize();
    // The app may have been backgrounded while it was still starting.
    if (mounted && _inBackground) await _controller.onBackground();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (_inBackground) return;
        _inBackground = true;
        unawaited(_controller.onBackground());
      case AppLifecycleState.resumed:
        if (!_inBackground) return;
        _inBackground = false;
        unawaited(_controller.onForeground());
      // Permission dialogs and the iOS control centre cause this; the app is
      // still on screen.
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PhysSense',
    debugShowCheckedModeBanner: false,
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    themeMode: widget.themeMode,
    home: AppShell(controller: _controller),
  );
}
