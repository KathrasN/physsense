import Flutter
import Foundation

/// Wire values of `CapabilityStatus` in lib/core/models/quantity.dart.
enum Capability: String {
  case available
  case unavailableHardware
  case permissionRequired
  case restrictedByOs
  case offlineOrUnavailable

  /// Pass this to the event sink; do not return it from `onListen`. Dart's
  /// EventChannel only logs an error returned there, so the stream would never
  /// see it.
  func error(_ message: String) -> FlutterError {
    FlutterError(code: rawValue, message: message, details: nil)
  }
}

/// Registers every native channel. Nothing here starts hardware or prompts.
enum SensorChannels {
  private static let prefix = "com.physsense.phys_sense/"

  static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let motion = MotionHub()

    // The engine keeps each handler alive for as long as its channel exists.
    let handlers: [String: FlutterStreamHandler & NSObjectProtocol] = [
      "pressure": PressureStreamHandler(),
      "accelerometer": MotionStreamHandler(hub: motion, sensor: .accelerometer),
      "gyroscope": MotionStreamHandler(hub: motion, sensor: .gyroscope),
      "magnetometer": MotionStreamHandler(hub: motion, sensor: .magnetometer),
      "steps": StepStreamHandler(),
      "thermal": ThermalStreamHandler(),
      "light": RestrictedLightStreamHandler(),
      "cameraExposure": CameraExposureStreamHandler(),
      "radio": RestrictedRadioStreamHandler(),
      "audio": AcousticStreamHandler(),
    ]
    for (name, handler) in handlers {
      FlutterEventChannel(name: prefix + name, binaryMessenger: messenger)
        .setStreamHandler(handler)
    }

    FlutterMethodChannel(name: prefix + "methods", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "getCapabilities":
          result(capabilities(motion: motion).mapValues(\.rawValue))
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private static func capabilities(motion: MotionHub) -> [String: Capability] {
    [
      "pressure": PressureStreamHandler.capability,
      "accelerometer": motion.capability(of: .accelerometer),
      "gyroscope": motion.capability(of: .gyroscope),
      "magnetometer": motion.capability(of: .magnetometer),
      "steps": StepStreamHandler.capability,
      "thermal": .available,
      "cameraExposure": CameraExposureStreamHandler.capability,
      "microphone": AcousticStreamHandler.capability,
      "light": .restrictedByOs,
      "battery": .restrictedByOs,
      "wifi": .restrictedByOs,
      "cellular": .restrictedByOs,
    ]
  }
}
