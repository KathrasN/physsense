/// Sensors, permissions, location and sharing for the platform in use.
library;

export 'platform_services_native.dart'
    if (dart.library.js_interop) 'platform_services_web.dart';
