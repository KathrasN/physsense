import XCTest

@testable import Runner

class RunnerTests: XCTestCase {
  func testFlatFaceUpReadsPositiveGravity() {
    XCTAssertEqual(SensorConversions.acceleration(fromG: -1), 9.80665, accuracy: 1e-9)
  }

  func testStandardAtmosphere() {
    XCTAssertEqual(
      SensorConversions.hectopascals(fromKilopascals: 101.325), 1013.25, accuracy: 1e-9)
  }

  func testCadencePerMinute() {
    XCTAssertEqual(SensorConversions.stepsPerMinute(fromStepsPerSecond: 2), 120)
  }

  func testThermalSeverities() {
    let states: [ProcessInfo.ThermalState] = [.nominal, .fair, .serious, .critical]
    XCTAssertEqual(
      states.map(SensorConversions.severity), ["nominal", "light", "severe", "critical"])
  }

  func testReblockerKeepsEverySampleInOrder() {
    var reblocker = Reblocker(blockSize: 4)
    let input = (0..<14).map(Float.init)
    var blocks: [[Float]] = []
    for range in [0..<3, 3..<3, 3..<13, 13..<14] {
      input[range].withUnsafeBufferPointer { reblocker.append($0) { blocks.append($0) } }
    }
    XCTAssertEqual(blocks, [[0, 1, 2, 3], [4, 5, 6, 7], [8, 9, 10, 11]])
  }
}
