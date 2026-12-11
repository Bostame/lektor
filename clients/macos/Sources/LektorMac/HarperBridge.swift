import Foundation
import LektorCore

/// Optional local Tier-B offline grammar engine bridge for Harper (https://writewithharper.com/).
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

    /// Runs `harper-cli lint --format json` on a temporary file in `/tmp` (100% offline, ~20–100 ms)
    /// and returns exact-span auto-fixable grammar hints. Never blocks the main thread.
    static func lintAsync(
        text: String,
        language: LanguageCode,
        ignoredWords: Set<String> = []
    ) async -> [LocalHint] {
        guard let bin = binaryPath, text.count >= 6 else { return [] }
        // Harper is an English grammar engine — skip when German is selected or clearly detected.
        if language == .de { return [] }
        if language == .auto && HarperOutputParser.looksLikelyGerman(text) { return [] }

        return await Task.detached(priority: .utility) {
            let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("lektor-harper-\(UUID().uuidString).txt")
            defer { try? FileManager.default.removeItem(at: tmp) }
            do {
                try text.write(to: tmp, atomically: true, encoding: .utf8)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: bin)
                proc.arguments = ["lint", "--format", "json", tmp.path]
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                proc.standardOutput = stdoutPipe
                proc.standardError = stderrPipe
                try proc.run()

                // Read stdout before waitUntilExit to avoid pipe buffer deadlocks on large outputs.
                let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()

                guard !data.isEmpty else { return [] }
                return HarperOutputParser.parse(
                    jsonData: data,
                    sourceText: text,
                    ignoredWords: ignoredWords
                )
            } catch {
                return []
            }
        }.value
    }
}
