import Foundation
import WoandersCore

protocol DeviceService: Sendable {
    func devices() async throws -> [Device]
    func set(_ coordinate: Coordinate, on deviceID: String) async throws
    func clear(on deviceID: String) async throws
}

/// Runs the blocking `devicectl` calls off the main thread. Status checks have their own queue,
/// so a slow command never freezes the connection display.
struct DevicectlService: DeviceService {
    private let commands = DispatchQueue(label: "com.iamginsley.woanders.commands", qos: .userInitiated)
    private let checks = DispatchQueue(label: "com.iamginsley.woanders.checks", qos: .utility)

    func devices() async throws -> [Device] {
        try await perform(on: checks, timeout: 10) { try $0.devices() }
    }

    func set(_ coordinate: Coordinate, on deviceID: String) async throws {
        try await perform(on: commands, timeout: 30) { try $0.set(coordinate, on: deviceID) }
    }

    func clear(on deviceID: String) async throws {
        try await perform(on: commands, timeout: 30) { try $0.clear(on: deviceID) }
    }

    private func perform<T: Sendable>(
        on queue: DispatchQueue, timeout: Int, _ work: @escaping @Sendable (LocationSimulator) throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work(LocationSimulator(timeout: timeout)) })
            }
        }
    }
}
