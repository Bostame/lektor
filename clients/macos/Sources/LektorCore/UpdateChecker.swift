import CryptoKit
import Foundation

public struct ReleaseInfo: Sendable, Equatable {
    public let version: String
    public let url: URL
    public let zipURL: URL?
    public let zipAssetName: String?
    public let checksumsURL: URL?

    public init(
        version: String,
        url: URL,
        zipURL: URL? = nil,
        zipAssetName: String? = nil,
        checksumsURL: URL? = nil
    ) {
        self.version = version
        self.url = url
        self.zipURL = zipURL
        self.zipAssetName = zipAssetName
        self.checksumsURL = checksumsURL
    }
}

public enum UpdateCheckResult: Sendable, Equatable {
    case upToDate(current: String)
    case updateAvailable(ReleaseInfo)
    case failed(String)
}

public enum UpdateInstallError: LocalizedError, Sendable, Equatable {
    case missingReleaseAssets
    case downloadFailed(String)
    case checksumMismatch
    case extractFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingReleaseAssets:
            return "Release archive or SHA256SUMS.txt not found."
        case let .downloadFailed(msg):
            return msg
        case .checksumMismatch:
            return "SHA-256 verification failed — update aborted."
        case let .extractFailed(msg):
            return msg
        }
    }
}

/// Privacy-first, strictly on-demand GitHub Releases update checker & SHA-256-verified
/// installer (zero background pings, zero cookies, zero telemetry).
public enum UpdateChecker {
    private static let latestReleaseAPI = URL(
        string: "https://api.github.com/repos/Bostame/lektor/releases/latest"
    )!
    private static let trustedReleasePrefix = "https://github.com/Bostame/lektor/releases/"
    private static let trustedDownloadPrefix = "https://github.com/Bostame/lektor/releases/download/"
    private static let maxChecksumsBytes = 64 * 1024
    private static let maxArchiveBytes = 100 * 1024 * 1024

    /// Parse numeric semver components (strips leading "v" and any pre-release/build suffix).
    public static func semverComponents(_ raw: String) -> [Int] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let dash = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dash])
        }
        if let plus = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plus])
        }
        let parts = cleaned.split(separator: ".").compactMap { Int($0) }
        return parts.isEmpty ? [0, 0, 0] : parts
    }

    public static func isNewerVersion(_ latest: String, than current: String) -> Bool {
        let a = semverComponents(latest)
        let b = semverComponents(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv {
                return av > bv
            }
        }
        return false
    }

    public static func parseGitHubReleaseJSON(_ data: Data) -> ReleaseInfo? {
        struct AssetPayload: Decodable {
            let name: String?
            let browser_download_url: String?
        }
        struct Payload: Decodable {
            let tag_name: String?
            let html_url: String?
            let draft: Bool?
            let prerelease: Bool?
            let assets: [AssetPayload]?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.draft != true,
              payload.prerelease != true,
              let tag = payload.tag_name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tag.isEmpty,
              let urlStr = payload.html_url?.trimmingCharacters(in: .whitespacesAndNewlines),
              urlStr.hasPrefix(trustedReleasePrefix),
              let url = URL(string: urlStr) else {
            return nil
        }
        let normalized = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag

        var zipURL: URL?
        var zipAssetName: String?
        var checksumsURL: URL?
        for asset in payload.assets ?? [] {
            guard let name = asset.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.contains("/"), !name.contains(".."),
                  let dlStr = asset.browser_download_url?.trimmingCharacters(in: .whitespacesAndNewlines),
                  dlStr.hasPrefix(trustedDownloadPrefix),
                  let dlURL = URL(string: dlStr) else {
                continue
            }
            if name == "SHA256SUMS.txt" {
                checksumsURL = dlURL
            } else if name.hasPrefix("Lektor-macOS-Universal-") && name.hasSuffix(".zip") {
                zipURL = dlURL
                zipAssetName = name
            }
        }

        return ReleaseInfo(
            version: normalized,
            url: url,
            zipURL: zipURL,
            zipAssetName: zipAssetName,
            checksumsURL: checksumsURL
        )
    }

    /// Parses standard `shasum -a 256` output (`<64-hex>  <filename>`) for a specific asset name.
    public static func parseExpectedSHA256(from sumsText: String, assetName: String) -> String? {
        for rawLine in sumsText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            var filename = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if filename.hasPrefix("*") {
                filename.removeFirst()
            }
            guard filename == assetName,
                  hash.count == 64,
                  hash.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else {
                continue
            }
            return hash
        }
        return nil
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }

    public static func checkLatest(currentVersion: String) async -> UpdateCheckResult {
        var req = URLRequest(url: latestReleaseAPI)
        req.httpMethod = "GET"
        req.timeoutInterval = 6.0
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Lektor/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let session = makeEphemeralSession()
        defer { session.invalidateAndCancel() }

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return .failed("Unable to reach GitHub Releases")
            }
            guard let release = parseGitHubReleaseJSON(data) else {
                return .failed("Invalid release metadata")
            }
            if isNewerVersion(release.version, than: currentVersion) {
                return .updateAvailable(release)
            }
            return .upToDate(current: currentVersion)
        } catch {
            return .failed("Offline")
        }
    }

    /// Downloads `SHA256SUMS.txt` and `Lektor-macOS-Universal-v*.zip`, verifies the exact
    /// SHA-256 digest using CryptoKit (fail-closed), and extracts `Lektor.app` into a fresh
    /// temporary staging directory via `/usr/bin/ditto`.
    public static func downloadAndVerifyAppBundle(
        release: ReleaseInfo,
        currentVersion: String
    ) async throws -> URL {
        guard let zipURL = release.zipURL,
              let zipAssetName = release.zipAssetName,
              let checksumsURL = release.checksumsURL else {
            throw UpdateInstallError.missingReleaseAssets
        }

        let session = makeEphemeralSession()
        defer { session.invalidateAndCancel() }

        var sumsReq = URLRequest(url: checksumsURL)
        sumsReq.timeoutInterval = 15.0
        sumsReq.cachePolicy = .reloadIgnoringLocalCacheData
        sumsReq.setValue("Lektor/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (sumsData, sumsResp) = try await session.data(for: sumsReq)
        guard let sumsHTTP = sumsResp as? HTTPURLResponse,
              (200..<300).contains(sumsHTTP.statusCode),
              sumsData.count <= maxChecksumsBytes,
              let sumsText = String(data: sumsData, encoding: .utf8),
              let expectedSHA = parseExpectedSHA256(from: sumsText, assetName: zipAssetName) else {
            throw UpdateInstallError.missingReleaseAssets
        }

        var zipReq = URLRequest(url: zipURL)
        zipReq.timeoutInterval = 90.0
        zipReq.cachePolicy = .reloadIgnoringLocalCacheData
        zipReq.setValue("Lektor/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (zipData, zipResp) = try await session.data(for: zipReq)
        guard let zipHTTP = zipResp as? HTTPURLResponse,
              (200..<300).contains(zipHTTP.statusCode),
              !zipData.isEmpty,
              zipData.count <= maxArchiveBytes else {
            throw UpdateInstallError.downloadFailed("Could not download release archive.")
        }

        guard sha256Hex(of: zipData) == expectedSHA else {
            throw UpdateInstallError.checksumMismatch
        }

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent(
            "lektor-update-\(UUID().uuidString)",
            isDirectory: true
        )
        let zipFile = stagingDir.appendingPathComponent(zipAssetName)
        let extractDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)

        do {
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            try zipData.write(to: zipFile, options: .atomic)
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw UpdateInstallError.extractFailed("Could not stage verified archive.")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-xk", zipFile.path, extractDir.path]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        let exitCode: Int32
        do {
            exitCode = try await withCheckedThrowingContinuation { continuation in
                proc.terminationHandler = { finished in
                    continuation.resume(returning: finished.terminationStatus)
                }
                do {
                    try proc.run()
                } catch {
                    proc.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw UpdateInstallError.extractFailed("Could not extract archive.")
        }

        try? fm.removeItem(at: zipFile)
        let stagedApp = extractDir.appendingPathComponent("Lektor.app", isDirectory: true)
        let infoPlist = stagedApp.appendingPathComponent("Contents/Info.plist")
        let attrs = try? fm.attributesOfItem(atPath: stagedApp.path)
        let isSymlink = (attrs?[.type] as? FileAttributeType) == .typeSymbolicLink
        let bundleId = (NSDictionary(contentsOf: infoPlist)?["CFBundleIdentifier"] as? String) ?? ""
        guard exitCode == 0, !isSymlink, fm.fileExists(atPath: infoPlist.path), bundleId == "dev.lektor.mac" else {
            try? fm.removeItem(at: stagingDir)
            throw UpdateInstallError.extractFailed("Verified archive did not contain a valid Lektor.app bundle.")
        }
        return stagedApp
    }
}
