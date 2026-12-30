import AVFoundation
import Flutter
import UIKit

final class AcousticStreamHandler: NSObject, FlutterStreamHandler {
  /// Estimate, not a published figure: Apple documents no sensitivity for the
  /// built-in microphones. About 120 dB SPL at 0 dBFS is typical of phone MEMS
  /// microphones. The user's calibration trim corrects the rest.
  private static let nominalSplAtFullScale = 120.0

  private var capture: MicrophoneCapture?

  static var capability: Capability {
    let granted: Bool
    if #available(iOS 17.0, *) {
      granted = AVAudioApplication.shared.recordPermission == .granted
    } else {
      granted = AVAudioSession.sharedInstance().recordPermission == .granted
    }
    return granted ? .available : .permissionRequired
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    let status = Self.capability
    guard status == .available else {
      events(status.error("Microphone access has not been granted"))
      return nil
    }
    let capture = MicrophoneCapture()
    self.capture = capture
    capture.start { [weak self, weak capture] event in
      DispatchQueue.main.async {
        guard let self, let capture, self.capture === capture else { return }
        switch event {
        case .success(let block):
          let data = block.samples.withUnsafeBufferPointer { Data(buffer: $0) }
          events([
            "samples": FlutterStandardTypedData(float32: data),
            "sampleRate": block.sampleRate,
            "source": "iOS_MEASUREMENT",
            "nominalSplAtFullScale": Self.nominalSplAtFullScale,
          ])
        case .failure(let error):
          // The capture stays armed: the end of an interruption or a return to
          // the foreground can still bring it back.
          events(Capability.offlineOrUnavailable.error(error.localizedDescription))
        }
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    capture?.stop()
    capture = nil
    return nil
  }
}

/// Microphone input in measurement mode, which turns off the system's input
/// processing. One use: start once, stop once. All state lives on `queue`.
private final class MicrophoneCapture {
  struct Block {
    let samples: [Float]
    let sampleRate: Int
  }
  typealias Handler = (Result<Block, Error>) -> Void

  private enum CaptureError: LocalizedError {
    case noInput
    var errorDescription: String? { "No microphone input is available" }
  }

  private static let blockSize = 4096
  // Shared, so a new capture cannot activate the session before the previous
  // one has deactivated it.
  private static let queue = DispatchQueue(label: "com.physsense.phys_sense.audio")

  private var handler: Handler?
  private var engine: AVAudioEngine?
  private var observers: [NSObjectProtocol] = []
  private var isInBackground = false

  func start(handler: @escaping Handler) {
    Self.queue.async { [self] in
      self.handler = handler
      observe()
      startEngine()
    }
  }

  func stop() {
    Self.queue.async { [self] in
      handler = nil
      observers.forEach(NotificationCenter.default.removeObserver)
      observers = []
      stopEngine()
      deactivateSession()
    }
  }

  private func startEngine() {
    stopEngine()
    guard let handler, !isInBackground else { return }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement)
      try session.setActive(true)
      // The nominal level only describes the built-in microphone.
      if let builtIn = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
        try? session.setPreferredInput(builtIn)
      }

      // A new engine each time: an old input node keeps the old route's format.
      let engine = AVAudioEngine()
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      // installTap raises an uncatchable exception for an empty format.
      guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noInput }

      var reblocker = Reblocker(blockSize: Self.blockSize)
      input.installTap(
        onBus: 0, bufferSize: AVAudioFrameCount(Self.blockSize), format: format
      ) { buffer, _ in
        // One channel, because averaging microphones would change the level.
        guard let channel = buffer.floatChannelData?[0] else { return }
        let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        let sampleRate = Int(buffer.format.sampleRate.rounded())
        reblocker.append(samples) { block in
          handler(.success(Block(samples: block, sampleRate: sampleRate)))
        }
      }
      self.engine = engine
      engine.prepare()
      try engine.start()
    } catch {
      stopEngine()
      handler(.failure(error))
    }
  }

  private func stopEngine() {
    guard let engine else { return }
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    self.engine = nil
  }

  private func deactivateSession() {
    try? AVAudioSession.sharedInstance()
      .setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func observe() {
    on(AVAudioSession.interruptionNotification) { capture, note in
      guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
        let type = AVAudioSession.InterruptionType(rawValue: raw)
      else { return }
      switch type {
      case .began: capture.stopEngine()
      case .ended: capture.startEngine()
      @unknown default: break
      }
    }
    on(AVAudioSession.routeChangeNotification) { capture, note in
      guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
        let reason = AVAudioSession.RouteChangeReason(rawValue: raw)
      else { return }
      switch reason {
      // Not categoryChange or override: starting the engine causes those.
      case .newDeviceAvailable, .oldDeviceUnavailable: capture.startEngine()
      default: break
      }
    }
    on(.AVAudioEngineConfigurationChange) { capture, note in
      // The engine stops itself when the hardware format changes.
      guard let engine = capture.engine, note.object as? AVAudioEngine === engine,
        !engine.isRunning
      else { return }
      capture.startEngine()
    }
    on(AVAudioSession.mediaServicesWereResetNotification) { capture, _ in
      capture.startEngine()
    }
    on(UIApplication.didEnterBackgroundNotification) { capture, _ in
      capture.isInBackground = true
      capture.stopEngine()
      capture.deactivateSession()
    }
    on(UIApplication.willEnterForegroundNotification) { capture, _ in
      capture.isInBackground = false
      capture.startEngine()
    }
  }

  private func on(
    _ name: Notification.Name, perform action: @escaping (MicrophoneCapture, Notification) -> Void
  ) {
    observers.append(
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
        [weak self] note in
        Self.queue.async {
          guard let self, self.handler != nil else { return }
          action(self, note)
        }
      })
  }
}
