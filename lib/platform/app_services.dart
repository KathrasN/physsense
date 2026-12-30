import '../core/services/sensor_bridge.dart';
import '../core/services/service_interfaces.dart';

typedef AppServices = ({
  SensorBridge bridge,
  PermissionService permissions,
  LocationService location,
  ExportService export,
});
