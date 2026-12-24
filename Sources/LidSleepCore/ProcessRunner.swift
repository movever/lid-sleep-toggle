import Foundation

public struct ProcessOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public protocol ProcessRunning: Sendable {
    func run(executableURL: URL, arguments: [String]) async throws -> ProcessOutput
}

public protocol FileChecking: Sendable {
    func fileExists(atPath path: String) -> Bool
}

public struct LiveFileChecker: FileChecking, Sendable {
    public init() {}

    public func fileExists(atPath path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

/// Runs subprocesses off the main thread on a dedicated GCD worker queue so blocking I/O
/// neither stalls UI rendering nor occupies Swift's cooperative thread pool.
public struct LiveProcessRunner: ProcessRunning, Sendable {
    public init() {}

    public func run(executableURL: URL, arguments: [String]) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: LidSleepError.processLaunchFailed(error.localizedDescription))
                    return
                }

                // Drain stdout and stderr concurrently to prevent pipe buffer deadlocks.
                let group = DispatchGroup()
                final class Box: @unchecked Sendable {
                    var stdoutData = Data()
                    var stderrData = Data()
                }
                let box = Box()

                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    box.stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    box.stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()

                let stdout = String(data: box.stdoutData, encoding: .utf8) ?? ""
                let stderr = String(data: box.stderrData, encoding: .utf8) ?? ""
                continuation.resume(
                    returning: ProcessOutput(
                        exitCode: process.terminationStatus,
                        stdout: stdout,
                        stderr: stderr
                    )
                )
            }
        }
    }
}
