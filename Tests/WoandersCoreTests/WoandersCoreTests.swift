import Foundation
import Testing
@testable import WoandersCore

private final class FakeRunner: CommandRunner, @unchecked Sendable {
    var calls: [[String]] = []
    let result: CommandResult
    init(status: Int32 = 0, output: String = "", errorText: String = "") {
        result = CommandResult(status: status, output: Data(output.utf8), errorText: errorText)
    }
    func run(_ arguments: [String]) throws -> CommandResult {
        calls.append(arguments)
        return result
    }
}

@Test func parsesCoordinates() {
    let expected = Coordinate(latitude: 47.4461, longitude: 12.3918)
    #expect(expected != nil)
    #expect(Coordinate(parsing: "47.4461,12.3918") == expected)
    #expect(Coordinate(parsing: "47.4461, 12.3918") == expected)
    #expect(Coordinate(parsing: "47.4461 12.3918") == expected)
}

@Test(arguments: ["", "47.4", "91,0", "0,181", "nan,0", "a,b", "47,4461,12,3918"])
func rejectsInvalidCoordinates(_ text: String) {
    #expect(Coordinate(parsing: text) == nil)
}

@Test func setPassesNegativeValuesSafely() throws {
    let runner = FakeRunner()
    let target = try #require(Coordinate(latitude: -33.8568, longitude: -70.5))
    try LocationSimulator(runner: runner).set(target, on: "ID")
    #expect(runner.calls == [["devicectl", "device", "simulate", "location", "coordinate", "--device", "ID",
                              "--latitude=-33.8568", "--longitude=-70.5", "--timeout", "30"]])
}

@Test func clearCallsDevicectl() throws {
    let runner = FakeRunner()
    try LocationSimulator(runner: runner).clear(on: "ID")
    #expect(runner.calls == [["devicectl", "device", "simulate", "location", "clear", "--device", "ID",
                              "--timeout", "30"]])
}

@Test func recognizesLockedDevice() {
    let runner = FakeRunner(status: 1, errorText: "locked. (com.apple.dt.CoreDeviceError error 10003 (0x2713))")
    #expect(throws: SimulatorError.deviceLocked) { try LocationSimulator(runner: runner).clear(on: "ID") }
}

@Test(arguments: [
    ("not found. (com.apple.dt.CoreDeviceError error 1000 (0x3E8))", SimulatorError.deviceNotFound),
    ("The operation failed since Developer Mode is turned off on the device.", .developerModeOff),
    ("The operation failed since the network timed out.", .timedOut),
    ("xcrun: error: unable to find utility \"devicectl\", not a developer tool or in PATH", .toolMissing),
])
func recognizesCommonFailures(_ text: String, _ expected: SimulatorError) {
    let runner = FakeRunner(status: 1, errorText: text)
    #expect(throws: expected) { try LocationSimulator(runner: runner).clear(on: "ID") }
}

@Test func reportsOtherFailures() {
    let runner = FakeRunner(status: 1, errorText: "boom\n")
    #expect(throws: SimulatorError.commandFailed("boom")) { try LocationSimulator(runner: runner).clear(on: "ID") }
}

@Test func listsOnlyPhysicalIPhones() throws {
    let json = """
    {"result":{"devices":[
     {"identifier":"A","properties":{"connection":{"pairingState":"paired","transportType":"wired"},
      "hardware":{"fidelity":"physical","marketingName":"iPhone 17 Pro","productFamily":"iPhone"},
      "software":{"osVersionNumber":{"stringValue":"27.2.1"}},
      "state":{"name":"Test","developerModeStatus":{"enabled":{"mode":1}}}}},
     {"identifier":"B","properties":{"hardware":{"fidelity":"simulated","productFamily":"iPhone"}}},
     {"identifier":"C","properties":{"hardware":{"fidelity":"physical","productFamily":"Apple Watch"}}},
     {"identifier":"D","properties":{"hardware":{"fidelity":"physical","productFamily":"iPhone"},
      "state":{"developerModeStatus":{"disabled":{}}}}}
    ]}}
    """
    let devices = try LocationSimulator(runner: FakeRunner(output: json)).devices()
    #expect(devices.map(\.id) == ["A", "D"])
    #expect(devices[0] == Device(id: "A", name: "Test", model: "iPhone 17 Pro", osVersion: "27.2.1",
                                 transport: .usb, isPaired: true, isDeveloperModeEnabled: true))
    #expect(devices[1].transport == nil)
    #expect(!devices[1].isDeveloperModeEnabled)
}
