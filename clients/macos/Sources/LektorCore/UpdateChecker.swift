import Foundation

public struct ReleaseInfo: Sendable, Equatable {
    public let version: String
    public let url: URL

    public init(version: String, url: URL) {
        self.version = version
        self.url = url
    }
}

public enum UpdateCheckResult: Sendable, Equatable {
    case upToDate(current: String)
    case updateAvailable(ReleaseInfo)
    case failed(String)
}

/// Privacy-first, strictly on-demand GitHub Releases update checker (zero background pings,
/// zero cookies, zero telemetry). Enforces trusted `https://github.com/Bostame/lektor/releases/` URLs.
public enum UpdateChecker {
    private static let latestReleaseAPI = URL(
        string: "https://api.github.com/repos/Bostame/lektor/releases/latest"
    )!
    private static let trustedReleasePrefix = "https://github.com/Bostame/lektor/releases/"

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
        struct Payload: Decodable {
            let tag_name: String?
            let html_url: String?
            let draft: Bool?
            let prerelease: Bool?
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
        return ReleaseInfo(version: normalized, url: url)
    }

    public static func checkLatest(currentVersion: String) async -> UpdateCheckResult {
        var req = URLRequest(url: latestReleaseAPI)
        req.httpMethod = "GET"
        req.timeoutInterval = 6.0
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Lektor/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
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
}
