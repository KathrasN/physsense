import AVFoundation
import Flutter

final class ThermalStreamHandler: NSObject, FlutterStreamHandler {
  private var observer: NSObjectProtocol?

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    // iOS only posts the notification once thermalState has been read.
    Self.send(to: events)
    observer = NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard self?.observer != nil else { return }
      Self.send(to: events)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    return nil
  }

  private static func send(to events: FlutterEventSink) {
    events([
      "severity": SensorConversions.severity(of: ProcessInfo.processInfo.thermalState),
      "batteryCelsius": NSNull(),
    ])
  }
}

/// iOS has no public ambient light API.
final class RestrictedLightStreamHandler: NSObject, FlutterStreamHandler {
  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    events(Capability.restrictedByOs.error("iOS does not expose the ambient light sensor"))
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? { nil }
}

/// iOS has no public API for Wi-Fi RSSI or cellular signal strength.
final class RestrictedRadioStreamHandler: NSObject, FlutterStreamHandler {
  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    events([
      "wifiRssiDbm": NSNull(),
      "cellularDbm": NSNull(),
      "wifiStatus": Capability.restrictedByOs.rawValue,
      "cellularStatus": Capability.restrictedByOs.rawValue,
    ])
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? { nil }
}

final class CameraExposureStreamHandler: NSObject, FlutterStreamHandler {
  private var meter: ExposureMeter?

  private static var camera: AVCaptureDevice? {
    AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
  }

  static var capability: Capability {
    guard camera != nil else { return .unavailableHardware }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: return .available
    case .restricted: return .restrictedByOs
    default: return .permissionRequired
    }
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    let status = Self.capability
    guard status == .available, let camera = Self.camera else {
      events(status.error("The camera needs hardware support and camera access"))
      return nil
    }
    let meter = ExposureMeter(camera: camera)
    self.meter = meter
    meter.start { [weak self, weak meter] event in
      DispatchQueue.main.async {
        guard let self, let meter, self.meter === meter else { return }
        switch event {
        case .success(let reading):
          events(reading)
        case .failure(let error):
          meter.stop()
          self.meter = nil
          events(Capability.offlineOrUnavailable.error(error.localizedDescription))
        }
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    meter?.stop()
    meter = nil
    return nil
  }
}

/// Runs the camera only so that auto exposure settles, and reads the settings
/// it chose. Frames are dropped as they arrive. One use: start once, stop once.
private final class ExposureMeter: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  typealias Handler = (Result<[String: Double], Error>) -> Void

  // Shared, so a new meter cannot start before the previous one has stopped.
  private static let queue = DispatchQueue(label: "com.physsense.phys_sense.camera")
  private let session = AVCaptureSession()
  private let camera: AVCaptureDevice
  private var timer: DispatchSourceTimer?
  private var observer: NSObjectProtocol?
  private var stopped = false

  init(camera: AVCaptureDevice) {
    self.camera = camera
  }

  func start(handler: @escaping Handler) {
    Self.queue.async { [self] in
      guard !stopped else { return }
      do {
        try configure()
      } catch {
        handler(.failure(error))
        return
      }
      observer = NotificationCenter.default.addObserver(
        forName: .AVCaptureSessionRuntimeError, object: session, queue: nil
      ) { [weak self] note in
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
        Self.queue.async {
          guard let self, !self.stopped else { return }
          if error?.code == .mediaServicesWereReset {
            self.session.startRunning()
          } else {
            handler(.failure(error ?? AVError(.unknown)))
          }
        }
      }
      session.startRunning()

      let timer = DispatchSource.makeTimerSource(queue: Self.queue)
      timer.schedule(deadline: .now() + 0.2, repeating: 0.2, leeway: .milliseconds(20))
      timer.setEventHandler { [weak self] in
        guard let self, let reading = self.read() else { return }
        handler(.success(reading))
      }
      timer.resume()
      self.timer = timer
    }
  }

  func stop() {
    Self.queue.async { [self] in
      guard !stopped else { return }
      stopped = true
      timer?.cancel()
      timer = nil
      if let observer { NotificationCenter.default.removeObserver(observer) }
      observer = nil
      if session.isRunning { session.stopRunning() }
      session.beginConfiguration()
      session.inputs.forEach(session.removeInput)
      session.outputs.forEach(session.removeOutput)
      session.commitConfiguration()
    }
  }

  private func configure() throws {
    let input = try AVCaptureDeviceInput(device: camera)
    // The camera streams only while something consumes its frames.
    let output = AVCaptureVideoDataOutput()
    output.alwaysDiscardsLateVideoFrames = true
    output.setSampleBufferDelegate(self, queue: Self.queue)

    session.beginConfiguration()
    defer { session.commitConfiguration() }
    session.automaticallyConfiguresApplicationAudioSession = false
    if session.canSetSessionPreset(.low) { session.sessionPreset = .low }
    guard session.canAddInput(input), session.canAddOutput(output) else {
      throw AVError(.deviceInUseByAnotherApplication)
    }
    session.addInput(input)
    session.addOutput(output)

    if camera.isExposureModeSupported(.continuousAutoExposure) {
      try camera.lockForConfiguration()
      camera.exposureMode = .continuousAutoExposure
      camera.unlockForConfiguration()
    }
  }

  private func read() -> [String: Double]? {
    guard session.isRunning, !session.isInterrupted else { return nil }
    let iso = Double(camera.iso)
    let exposure = camera.exposureDuration.seconds
    let aperture = Double(camera.lensAperture)
    guard iso > 0, exposure.isFinite, exposure > 0, aperture > 0 else { return nil }
    return ["iso": iso, "exposureSeconds": exposure, "aperture": aperture]
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {}
}
