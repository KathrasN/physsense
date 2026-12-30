import '../core/services/export_service.dart';
import '../core/services/location_service.dart';
import '../core/services/permission_service.dart';
import '../core/services/platform_sensor_bridge.dart';
import 'app_services.dart';

AppServices createAppServices() => (
  bridge: PlatformSensorBridge(),
  permissions: HandlerPermissionService(),
  location: PlatformLocationService(),
  export: ShareExportService(),
);
