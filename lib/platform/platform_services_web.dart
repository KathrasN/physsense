import '../core/services/location_service.dart';
import 'app_services.dart';
import 'web/web_export_service.dart';
import 'web/web_location.dart';
import 'web/web_permission_service.dart';
import 'web/web_sensor_bridge.dart';

AppServices createAppServices() {
  final permissions = WebPermissionService();
  return (
    bridge: WebSensorBridge(permissions),
    permissions: permissions,
    location: PlatformLocationService(
      platform: WebGeolocator(permissions),
      browserStream: watchBrowserPosition,
    ),
    export: WebExportService(),
  );
}
