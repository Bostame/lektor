import AppKit
import Foundation
import LektorCore

extension AppState {
    var availableUpdate: ReleaseInfo? {
        if case let .available(info) = updateStatus { return info }
        return nil
    }

    func checkForUpdatesIfDue() {
        guard autoCheckUpdates, !showOnboarding else { return }
        if case .idle = updateStatus {
            let lastCheck = UserDefaults.standard.double(forKey: Self.lastUpdateCheckKey)
            let now = Date().timeIntervalSince1970
            guard lastCheck <= 0 || (now - lastCheck) >= Self.updateCheckIntervalSeconds else { return }
            checkForUpdates(silent: true)
        }
    }

    func checkForUpdates(silent: Bool = false) {
        switch updateStatus {
        case .checking, .installing:
            return
        default:
            break
        }
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.8.3"
        if !silent {
            updateStatus = .checking
        }
        Task {
            let result = await UpdateService.checkLatest(currentVersion: current)
            switch result {
            case .upToDate:
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastUpdateCheckKey)
                if !silent {
                    updateStatus = .upToDate
                }
            case let .updateAvailable(info):
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastUpdateCheckKey)
                updateStatus = .available(info)
            case let .failed(reason):
                if !silent {
                    updateStatus = .failed(reason)
                }
            }
        }
    }

    func installUpdate(_ release: ReleaseInfo) {
        if release.zipURL == nil || release.checksumsURL == nil {
            NSWorkspace.shared.open(release.url)
            return
        }
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.8.3"
        updateStatus = .installing(version: release.version)
        Task {
            do {
                let stagedApp = try await UpdateService.downloadAndVerifyAppBundle(
                    release: release,
                    currentVersion: current
                )
                let targetApp = Bundle.main.bundleURL
                let parentDir = targetApp.deletingLastPathComponent()
                let isAppBundle = targetApp.pathExtension == "app"
                if isAppBundle && FileManager.default.isWritableFile(atPath: parentDir.path) {
                    _ = try FileManager.default.replaceItemAt(
                        targetApp,
                        withItemAt: stagedApp,
                        backupItemName: nil,
                        options: []
                    )
                    // Clean up temporary staging folder (parent of extracted/)
                    let stagingRoot = stagedApp.deletingLastPathComponent().deletingLastPathComponent()
                    try? FileManager.default.removeItem(at: stagingRoot)

                    let relaunch = Process()
                    relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
                    relaunch.arguments = ["-c", "sleep 0.4; open -n \"$1\"", "_", targetApp.path]
                    relaunch.standardOutput = FileHandle.nullDevice
                    relaunch.standardError = FileHandle.nullDevice
                    try? relaunch.run()
                    NSApp.terminate(nil)
                } else {
                    NSWorkspace.shared.activateFileViewerSelecting([stagedApp])
                    updateStatus = .installReady(version: release.version, url: stagedApp)
                }
            } catch {
                updateStatus = .failed(error.localizedDescription)
            }
        }
    }

}
