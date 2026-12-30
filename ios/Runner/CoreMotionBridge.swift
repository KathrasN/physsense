import CoreMotion
import Flutter

private func motionCapability(for error: Error) -> Capability {
  let error = error as NSError
  guard error.domain == CMErrorDomain else { return .offlineOrUnavailable }
  switch UInt32(truncatingIfNeeded: error.code) {
  case CMErrorMotionActivityNotAuthorized.rawValue, CMErrorNotAuthorized.rawValue:
    return .permissionRequired
  case CMErrorMotionActivityNotAvailable.rawValue, CMErrorNotAvailable.rawValue:
    return .unavailableHardware
  default:
    return .offlineOrUnavailable
  }
}

enum MotionSensor {
  case accelerometer
  case gyroscope
  case magnetometer
}

/// Owns the app's only CMMotionManager. Each sensor starts and stops alone.
/// Main thread only.
final class MotionHub {
  typealias Handler = (Result<(x: Double, y: Double, z: Double), Error>) -> Void

  private static let interval = 1.0 / 100.0
  private static let magneticFrame = CMAttitudeReferenceFrame.xMagneticNorthZVertical
  private let manager = CMMotionManager()

  func capability(of sensor: MotionSensor) -> Capability {
    let exists: Bool
    switch sensor {
    case .accelerometer: exists = manager.isAccelerometerAvailable
    case .gyroscope: exists = manager.isGyroAvailable
    case .magnetometer:
      exists =
        manager.isDeviceMotionAvailable && manager.isMagnetometerAvailable
        && CMMotionManager.availableAttitudeReferenceFrames().contains(Self.magneticFrame)
    }
    guard exists else { return .unavailableHardware }

    // Raw motion never needed a grant, but iOS 27.2 lets the user block it per
    // app. The compiler check keeps older Xcode SDKs building.
    #if compiler(>=6.4.2)
      if #available(iOS 27.2, *) {
        switch CMMotionManager.authorizationStatus {
        case .denied, .restricted: return .permissionRequired
        default: break
        }
      }
    #endif
    return .available
  }

  func start(_ sensor: MotionSensor, handler: @escaping Handler) {
    switch sensor {
    case .accelerometer:
      manager.accelerometerUpdateInterval = Self.interval
      manager.startAccelerometerUpdates(to: .main) { data, error in
        if let a = data?.acceleration {
          handler(
            .success(
              (
                SensorConversions.acceleration(fromG: a.x),
                SensorConversions.acceleration(fromG: a.y),
                SensorConversions.acceleration(fromG: a.z)
              )))
        } else if let error {
          handler(.failure(error))
        }
      }
    case .gyroscope:
      manager.gyroUpdateInterval = Self.interval
      manager.startGyroUpdates(to: .main) { data, error in
        if let r = data?.rotationRate {
          handler(.success((r.x, r.y, r.z)))
        } else if let error {
          handler(.failure(error))
        }
      }
    case .magnetometer:
      manager.deviceMotionUpdateInterval = Self.interval
      // Lets iOS show its own calibration display when the compass needs it;
      // without calibration this stream has nothing valid to send.
      manager.showsDeviceMovementDisplay = true
      manager.startDeviceMotionUpdates(using: Self.magneticFrame, to: .main) { data, error in
        if let magnetic = data?.magneticField {
          guard magnetic.accuracy != .uncalibrated else { return }
          handler(.success((magnetic.field.x, magnetic.field.y, magnetic.field.z)))
        } else if let error {
          // Temporary: iOS is asking the user to move the phone.
          let code = UInt32(truncatingIfNeeded: (error as NSError).code)
          guard code != CMErrorDeviceRequiresMovement.rawValue else { return }
          handler(.failure(error))
        }
      }
    }
  }

  func stop(_ sensor: MotionSensor) {
    switch sensor {
    case .accelerometer: manager.stopAccelerometerUpdates()
    case .gyroscope: manager.stopGyroUpdates()
    case .magnetometer: manager.stopDeviceMotionUpdates()
    }
  }
}

final class MotionStreamHandler: NSObject, FlutterStreamHandler {
  private let hub: MotionHub
  private let sensor: MotionSensor
  private var sink: FlutterEventSink?

  init(hub: MotionHub, sensor: MotionSensor) {
    self.hub = hub
    self.sensor = sensor
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    let status = hub.capability(of: sensor)
    guard status == .available else {
      events(status.error("\(sensor) cannot run"))
      return nil
    }
    sink = events
    hub.start(sensor) { [weak self] result in
      // A block already queued on main can still run after stop.
      guard let self, let sink = self.sink else { return }
      switch result {
      case .success(let v):
        sink(["x": v.x, "y": v.y, "z": v.z])
      case .failure(let error):
        self.stop()
        sink(motionCapability(for: error).error(error.localizedDescription))
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    guard sink != nil else { return }
    sink = nil
    hub.stop(sensor)
  }
}

final class PressureStreamHandler: NSObject, FlutterStreamHandler {
  private var altimeter: CMAltimeter?

  /// Starting the altimeter shows the motion prompt when the status is not yet
  /// determined, so anything but an existing grant is `permissionRequired`.
  static var capability: Capability {
    guard CMAltimeter.isRelativeAltitudeAvailable() else { return .unavailableHardware }
    return CMAltimeter.authorizationStatus() == .authorized ? .available : .permissionRequired
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    let status = Self.capability
    guard status == .available else {
      events(status.error("The barometer needs hardware support and motion access"))
      return nil
    }
    let altimeter = CMAltimeter()
    self.altimeter = altimeter
    altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self, weak altimeter] data, error in
      guard let self, let altimeter, self.altimeter === altimeter else { return }
      if let data {
        events([
          "hPa": SensorConversions.hectopascals(fromKilopascals: data.pressure.doubleValue)
        ])
      } else if let error {
        self.stop()
        events(motionCapability(for: error).error(error.localizedDescription))
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    altimeter?.stopRelativeAltitudeUpdates()
    altimeter = nil
  }
}

/// `totalSteps` counts from the moment the stream was opened.
final class StepStreamHandler: NSObject, FlutterStreamHandler {
  private var pedometer: CMPedometer?

  static var capability: Capability {
    guard CMPedometer.isStepCountingAvailable() else { return .unavailableHardware }
    return CMPedometer.authorizationStatus() == .authorized ? .available : .permissionRequired
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    let status = Self.capability
    guard status == .available else {
      events(status.error("Step counting needs hardware support and motion access"))
      return nil
    }
    let pedometer = CMPedometer()
    self.pedometer = pedometer
    // CMPedometer calls back on its own queue.
    pedometer.startUpdates(from: Date()) { [weak self, weak pedometer] data, error in
      DispatchQueue.main.async {
        guard let self, let pedometer, self.pedometer === pedometer else { return }
        if let data {
          let cadence = data.currentCadence.map {
            SensorConversions.stepsPerMinute(fromStepsPerSecond: $0.doubleValue)
          }
          events([
            "totalSteps": data.numberOfSteps.intValue,
            "cadence": cadence.map { $0 as Any } ?? NSNull(),
          ])
        } else if let error {
          self.stop()
          events(motionCapability(for: error).error(error.localizedDescription))
        }
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    pedometer?.stopUpdates()
    pedometer = nil
  }
}
