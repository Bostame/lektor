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

/// Pure GitHub Releases metadata parser, semver comparator, and SHA-256 verifier
/// (zero network, filesystem, or process I/O — see `UpdateService` in `LektorMac/Services/`).
public enum UpdateChecker {
    public static let latestReleaseAPI = URL(
        string: "https://api.github.com/repos/Bostame/lektor/releases/latest"
    )!
    private static let trustedReleasePrefix = "https://github.com/Bostame/lektor/releases/"
    private static let trustedDownloadPrefix = "https://github.com/Bostame/lektor/releases/download/"
    public static let maxChecksumsBytes = 64 * 1024
    public static let maxArchiveBytes = 100 * 1024 * 1024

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

    /// Detects ad-hoc post-update macOS TCC `cdhash` invalidation:
    /// returns `true` when Accessibility was previously trusted on a different app version
    /// and is currently not trusted.
    public static func needsPostUpdatePermissionRefresh(
        lastTrustedVersion: String?,
        currentVersion: String,
        isCurrentlyTrusted: Bool
    ) -> Bool {
        guard !isCurrentlyTrusted else { return false }
        let prev = (lastTrustedVersion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let curr = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        return !prev.isEmpty && !curr.isEmpty && prev != curr
    }
}
