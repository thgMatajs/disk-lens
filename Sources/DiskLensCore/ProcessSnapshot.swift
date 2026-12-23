import Foundation

/// Which processes had which files open at one instant. Only the current user's processes are visible.
public struct ProcessSnapshot: Sendable {
    struct Entry: Sendable {
        let process: String
        let path: String
    }

    private let entries: [Entry]
    private let commandLines: [(process: String, arguments: String)]
    /// False when the system did not answer; "nobody uses this" then means nothing.
    let isReliable: Bool

    init(entries: [Entry], commandLines: [(process: String, arguments: String)] = [], isReliable: Bool = true) {
        self.entries = entries
        self.commandLines = commandLines
        self.isReliable = isReliable
    }

    public static func capture() -> ProcessSnapshot {
        let own = String(ProcessInfo.processInfo.processIdentifier)
        let lsof = Shell.run("/usr/sbin/lsof", ["-n", "-P", "-w", "-F", "pcn"], timeout: 45)
        let ps = Shell.run("/bin/ps", ["-axo", "pid=,args="], timeout: 10)
        let lines = ps.output.split(separator: "\n").compactMap { line -> (process: String, arguments: String)? in
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, parts[0] != own else { return nil }
            let executable = parts[1].split(separator: " ").first.map(String.init) ?? ""
            return ((executable as NSString).lastPathComponent, String(parts[1]))
        }
        let entries = parse(lsof.output, excluding: own)
        let wasInterrupted = lsof.status < 0
        return ProcessSnapshot(entries: entries, commandLines: lines, isReliable: !wasInterrupted && !entries.isEmpty && ps.succeeded)
    }

    static func parse(_ output: String, excluding own: String) -> [Entry] {
        var entries: [Entry] = []
        var process = ""
        var pid = ""
        for line in output.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p": pid = value
            case "c": process = value
            case "n" where pid != own && value.hasPrefix("/"):
                entries.append(Entry(process: process, path: SafetyPolicy.canonical(value)))
            default: break
            }
        }
        return entries
    }

    public func users(of path: String) -> [String] {
        let prefix = path + "/"
        let open = entries.filter { $0.path == path || $0.path.hasPrefix(prefix) }.map(\.process)
        let running = commandLines.filter { $0.arguments.contains(prefix) }.map(\.process)
        return Array(Set(open + running)).sorted()
    }
}
