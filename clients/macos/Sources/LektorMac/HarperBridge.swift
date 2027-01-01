import Foundation
import LektorCore

/// Optional local Tier-B offline grammar & English spell-check bridge for Harper (https://writewithharper.com/).
/// Zero overhead when not installed; automatically activates if `harper-cli` is present.
/// Streams text strictly over in-memory stdin (never writes user drafts to `/tmp`).
enum HarperBridge {
    private static let candidatePaths = [
        "/opt/homebrew/bin/harper-cli",
        "/usr/local/bin/harper-cli",
        "\(NSHomeDirectory())/.cargo/bin/harper-cli",
    ]

    /// Cached once per app launch to avoid per-keystroke `isExecutableFile` syscalls.
    private static let cachedBinaryPath: String? = candidatePaths.first {
        FileManager.default.isExecutableFile(atPath: $0)
    }

    static var binaryPath: String? {
        cachedBinaryPath
    }

    static var isAvailable: Bool {
        binaryPath != nil
    }

    /// Runs `harper-cli lint --format json --quiet` over stdin (100% offline, zero disk writes)
    /// and returns exact-span auto-fixable grammar & spelling hints. Never blocks the main thread.
    static func lintAsync(
        text: String,
        language: LanguageCode,
        ignoredWords: Set<String> = []
    ) async -> [LocalHint] {
        guard let bin = binaryPath, text.count >= 6 else { return [] }
        // Harper is an English grammar & spell engine — skip explicit non-English, German, and non-Latin scripts.
        if language != .auto && language != .en { return [] }
        if language == .auto {
            if HarperOutputParser.looksLikelyGerman(text) { return [] }
            let hasNonLatin = text.unicodeScalars.contains { s in
                (0x0980...0x09FF).contains(s.value)
                    || (0x0400...0x04FF).contains(s.value)
                    || (0x0600...0x06FF).contains(s.value)
                    || (0x4E00...0x9FFF).contains(s.value)
            }
            if hasNonLatin { return [] }
        }

        return await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: bin)
            proc.arguments = ["lint", "--format", "json", "--quiet"]

            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            proc.standardInput = stdinPipe
            proc.standardOutput = stdoutPipe
            proc.standardError = FileHandle.nullDevice

            let killer = DispatchWorkItem {
                if proc.isRunning { proc.terminate() }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3.0, execute: killer)
            defer { killer.cancel() }

            do {
                try proc.run()
                if let inputData = text.data(using: .utf8) {
                    stdinPipe.fileHandleForWriting.write(inputData)
                }
                try? stdinPipe.fileHandleForWriting.close()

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
                try? stdinPipe.fileHandleForWriting.close()
                return []
            }
        }.value
    }
}
