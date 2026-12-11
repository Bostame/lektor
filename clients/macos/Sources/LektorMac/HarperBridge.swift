import Foundation
import LektorCore

/// Optional local Tier-B grammar engine bridge for Harper (https://writewithharper.com/).
/// Zero overhead when not installed; automatically activates if `harper-cli` is present.
enum HarperBridge {
    private static let candidatePaths = [
        "/opt/homebrew/bin/harper-cli",
        "/usr/local/bin/harper-cli",
        "\(NSHomeDirectory())/.cargo/bin/harper-cli",
    ]

    static var binaryPath: String? {
        candidatePaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var isAvailable: Bool {
        binaryPath != nil
    }

    /// Runs `harper-cli lint` on a temporary file in /tmp (<15ms, offline) and returns
    /// non-destructive grammar hint messages. Never blocks the main thread.
    static func lintAsync(text: String) async -> [LocalHint] {
        guard let bin = binaryPath, text.count >= 5 else { return [] }
        return await Task.detached(priority: .utility) {
            let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("lektor-harper-\(UUID().uuidString).txt")
            defer { try? FileManager.default.removeItem(at: tmp) }
            do {
                try text.write(to: tmp, atomically: true, encoding: .utf8)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: bin)
                proc.arguments = ["lint", tmp.path]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = Pipe()
                try proc.run()
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                guard let output = String(data: data, encoding: .utf8), !output.isEmpty else {
                    return []
                }
                return parseHarperLines(output)
            } catch {
                return []
            }
        }.value
    }

    private static func parseHarperLines(_ output: String) -> [LocalHint] {
        var hints: [LocalHint] = []
        for (idx, rawLine) in output.components(separatedBy: .newlines).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, line.contains(":"), hints.count < 4 else { continue }
            let parts = line.components(separatedBy: ":")
            let msg = parts.last?.trimmingCharacters(in: .whitespaces) ?? line
            guard !msg.isEmpty else { continue }
            hints.append(
                LocalHint(
                    id: "harper:\(idx):\(msg)",
                    range: NSRange(location: 0, length: 0),
                    original: "Harper",
                    suggestion: msg,
                    kind: .grammar,
                    reason: msg,
                    isAutoFixable: false
                )
            )
        }
        return hints
    }
}
