import Foundation

/// Unit conversions and buffering that need no device framework.
enum SensorConversions {
  static let standardGravity = 9.80665

  /// CoreMotion reports gravity as pointing down (flat, face up is z = -1 g);
  /// the contract uses the Android sign, where the same pose is z = +9.81.
  static func acceleration(fromG g: Double) -> Double { g * -standardGravity }

  static func hectopascals(fromKilopascals kPa: Double) -> Double { kPa * 10 }

  static func stepsPerMinute(fromStepsPerSecond rate: Double) -> Double { rate * 60 }

  static func severity(of state: ProcessInfo.ThermalState) -> String {
    switch state {
    case .nominal: return "nominal"
    case .fair: return "light"
    case .serious: return "severe"
    case .critical: return "critical"
    @unknown default: return "critical"
    }
  }
}

/// Turns input of any length into consecutive blocks of a fixed length.
/// Not thread safe: use from one thread.
struct Reblocker {
  private let blockSize: Int
  private var pending: [Float] = []

  init(blockSize: Int) {
    precondition(blockSize > 0)
    self.blockSize = blockSize
    pending.reserveCapacity(blockSize)
  }

  mutating func append(_ samples: UnsafeBufferPointer<Float>, emit: ([Float]) -> Void) {
    var offset = 0
    while offset < samples.count {
      let count = min(blockSize - pending.count, samples.count - offset)
      pending.append(contentsOf: samples[offset..<(offset + count)])
      offset += count
      if pending.count == blockSize {
        emit(pending)
        pending.removeAll(keepingCapacity: true)
      }
    }
  }
}
