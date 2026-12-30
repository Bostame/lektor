import Foundation
import LektorCore

/// Network, filesystem, and `/usr/bin/ditto` extraction service for on-demand GitHub Releases updates.
/// Uses pure parsing and CryptoKit SHA-256 verification from `LektorCore.UpdateChecker`.
enum UpdateService {
    private static func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }

    static func checkLatest(currentVersion: String) async -> UpdateCheckResult {
        var req = URLRequest(url: UpdateChecker.latestReleaseAPI)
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
            guard let release = UpdateChecker.parseGitHubReleaseJSON(data) else {
                return .failed("Invalid release metadata")
            }
            if UpdateChecker.isNewerVersion(release.version, than: currentVersion) {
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
    static func downloadAndVerifyAppBundle(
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
              sumsData.count <= UpdateChecker.maxChecksumsBytes,
              let sumsText = String(data: sumsData, encoding: .utf8),
              let expectedSHA = UpdateChecker.parseExpectedSHA256(from: sumsText, assetName: zipAssetName) else {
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
              zipData.count <= UpdateChecker.maxArchiveBytes else {
            throw UpdateInstallError.downloadFailed("Could not download release archive.")
        }

        guard UpdateChecker.sha256Hex(of: zipData) == expectedSHA else {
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
