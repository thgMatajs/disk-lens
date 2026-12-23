import Foundation

public struct ShellResult: Sendable {
    public let status: Int32
    public let output: String
    public let error: String
    public var succeeded: Bool { status == 0 }
}

/// Runs fixed executables with an argument list. No shell is involved, so a file name is never interpreted.
///
/// Nothing here waits on the global dispatch queues: many calls run at once, and with every shared thread blocked in one
/// of them the error reader and the time limit would never get to run.
public enum Shell {
    private static let watchdogs = DispatchQueue(label: "io.gentalha.disklens.shell.watchdogs")
    /// The UTF-8 locale matters: under "C", lsof escapes accented names and an open file looks unused.
    private static let baseEnvironment = [
        "HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(), "TMPDIR": NSTemporaryDirectory(),
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", "LC_ALL": "en_US.UTF-8",
    ]

    /// The caller's environment is not passed on: variables such as DEVELOPER_DIR can make a trusted tool run another program.
    public static func run(_ executable: String, _ arguments: [String], environment: [String: String] = [:], timeout: TimeInterval = 60) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = baseEnvironment.merging(environment) { $1 }
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            return ShellResult(status: -1, output: "", error: error.localizedDescription)
        }

        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        watchdogs.asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let errorBox = DataBox()
        let group = DispatchGroup()
        group.enter()
        Thread.detachNewThread {
            errorBox.data = error.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        watchdog.cancel()
        return ShellResult(
            status: process.terminationReason == .exit ? process.terminationStatus : -2,
            output: String(decoding: data, as: UTF8.self),
            error: String(decoding: errorBox.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    public static func firstExisting(_ candidates: [String]) -> String? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}

extension Array where Element: Sendable {
    /// Order-preserving parallel map for blocking work such as git calls.
    func parallelMap<T: Sendable>(_ transform: @escaping @Sendable (Element) -> T) -> [T] {
        let lock = NSLock()
        nonisolated(unsafe) var results = [T?](repeating: nil, count: count)
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let value = transform(self[index])
            lock.withLock { results[index] = value }
        }
        return results.compactMap { $0 }
    }
}
