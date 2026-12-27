import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: Data
    public let errorText: String

    public init(status: Int32, output: Data, errorText: String) {
        self.status = status
        self.output = output
        self.errorText = errorText
    }
}

public protocol CommandRunner: Sendable {
    func run(_ arguments: [String]) throws -> CommandResult
}

/// Runs `xcrun` and waits for it. Blocks the calling thread.
public struct XcrunRunner: CommandRunner {
    public init() {}

    public func run(_ arguments: [String]) throws -> CommandResult {
        // Files instead of pipes: a full pipe buffer would block the child process.
        let folder = FileManager.default.temporaryDirectory.appending(path: "woanders-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let outputURL = folder.appending(path: "out"), errorURL = folder.appending(path: "err")
        try Data().write(to: outputURL)
        try Data().write(to: errorURL)

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/xcrun")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: outputURL)
        process.standardError = try FileHandle(forWritingTo: errorURL)
        try process.run()
        process.waitUntilExit()
        return CommandResult(
            status: process.terminationStatus,
            output: try Data(contentsOf: outputURL),
            errorText: String(decoding: try Data(contentsOf: errorURL), as: UTF8.self)
        )
    }
}
