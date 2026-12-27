import Foundation

public enum SimulatorError: Error, Equatable {
    case deviceLocked
    case deviceNotFound
    case developerModeOff
    case timedOut
    /// `devicectl` is not installed, it comes with Xcode.
    case toolMissing
    case commandFailed(String)

    init(_ result: CommandResult) {
        let text = result.errorText + String(decoding: result.output, as: UTF8.self)
        func has(_ part: String) -> Bool { text.localizedCaseInsensitiveContains(part) }
        // CoreDevice nests the cause below the actual failure, so look at the whole text.
        self = if has("CoreDeviceError error 10003 ") {
            .deviceLocked
        } else if has("CoreDeviceError error 1000 ") {
            .deviceNotFound
        } else if has("Developer Mode is turned off") || has("Developer Mode is disabled") {
            .developerModeOff
        } else if has("xcrun: error") {
            .toolMissing
        } else if has("timed out") {
            .timedOut
        } else {
            .commandFailed(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

/// Sets and clears the simulated location through Apple's `devicectl` (Xcode 27).
public struct LocationSimulator: Sendable {
    private let runner: any CommandRunner
    private let timeout: Int

    public init(runner: any CommandRunner = XcrunRunner(), timeout: Int = 30) {
        self.runner = runner
        self.timeout = timeout
    }

    public func devices() throws -> [Device] {
        // "-" sends JSON to stdout and everything readable to stderr.
        let result = try run(["list", "devices", "--json-output", "-"])
        return try DeviceListOutput.iPhones(from: result.output)
    }

    public func set(_ coordinate: Coordinate, on deviceID: String) throws {
        // "=" keeps negative values from being read as options.
        try run(["device", "simulate", "location", "coordinate", "--device", deviceID,
                 "--latitude=\(coordinate.latitude)", "--longitude=\(coordinate.longitude)"])
    }

    /// Ends the simulation, the iPhone returns to its actual location.
    public func clear(on deviceID: String) throws {
        try run(["device", "simulate", "location", "clear", "--device", deviceID])
    }

    @discardableResult
    private func run(_ arguments: [String]) throws -> CommandResult {
        let result = try runner.run(["devicectl"] + arguments + ["--timeout", "\(timeout)"])
        guard result.status == 0 else { throw SimulatorError(result) }
        return result
    }
}
