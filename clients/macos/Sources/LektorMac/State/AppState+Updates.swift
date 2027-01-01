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
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.0"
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
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.0"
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

                    let bundleId = Bundle.main.bundleIdentifier ?? "dev.lektor.mac"
                    let relaunch = Process()
                    relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
                    relaunch.arguments = [
                        "-c",
                        "sleep 0.6; /usr/bin/tccutil reset Accessibility \"$2\" >/dev/null 2>&1 || true; open -n \"$1\"",
                        "_",
                        targetApp.path,
                        bundleId,
                    ]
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

    var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.0"
    }

    /// Records the currently trusted app version, or flags a post-update TCC `cdhash`
    /// invalidation banner when Accessibility was previously granted on an older version.
    func evaluatePostUpdateAccessibilityStatus() {
        let trusted = GlobalHotkeyManager.hasAccessibilityPermission(prompt: false)
        onboardingAccessibilityGranted = trusted
        if trusted {
            UserDefaults.standard.set(currentAppVersion, forKey: Self.lastTrustedVersionKey)
            permissionPollTask?.cancel()
            permissionPollTask = nil
            needsPermissionRefresh = false
            isRefreshingPermission = false
            permissionRefreshNeedsManualFallback = false
            return
        }
        let lastTrusted = UserDefaults.standard.string(forKey: Self.lastTrustedVersionKey)
        needsPermissionRefresh = !dismissedPermissionRefreshThisSession
            && UpdateChecker.needsPostUpdatePermissionRefresh(
                lastTrustedVersion: lastTrusted,
                currentVersion: currentAppVersion,
                isCurrentlyTrusted: false
            )
    }

    /// Best-effort 1-click Accessibility refresh for manual `.dmg` / Homebrew updates.
    func refreshPostUpdateAccessibilityPermission() {
        guard !isRefreshingPermission else { return }
        isRefreshingPermission = true
        permissionRefreshNeedsManualFallback = false

        Task { [weak self] in
            let bundleId = Bundle.main.bundleIdentifier ?? "dev.lektor.mac"
            let exitCode = await GlobalHotkeyManager.resetAccessibilityTCC(bundleIdentifier: bundleId)
            guard let self else { return }
            self.isRefreshingPermission = false
            if exitCode == 0 {
                GlobalHotkeyManager.resetAccessibilityPromptState()
                _ = GlobalHotkeyManager.hasAccessibilityPermission(prompt: true)
                GlobalHotkeyManager.openAccessibilitySettings()
            } else {
                self.permissionRefreshNeedsManualFallback = true
                GlobalHotkeyManager.openAccessibilitySettings()
            }
            self.startAccessibilityPermissionPolling()
        }
    }

    func startAccessibilityPermissionPolling() {
        permissionPollTask?.cancel()
        permissionPollTask = Task { @MainActor [weak self] in
            for _ in 0..<90 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                if GlobalHotkeyManager.hasAccessibilityPermission(prompt: false) {
                    self.evaluatePostUpdateAccessibilityStatus()
                    return
                }
            }
        }
    }

    func copyManualTCCResetCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(GlobalHotkeyManager.manualTCCResetCommand, forType: .string)
        GlobalHotkeyManager.markOwnPasteboardWrite()
        permissionCommandCopied = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            self?.permissionCommandCopied = false
        }
    }

    func dismissPermissionRefreshBanner() {
        permissionPollTask?.cancel()
        permissionPollTask = nil
        dismissedPermissionRefreshThisSession = true
        needsPermissionRefresh = false
        permissionRefreshNeedsManualFallback = false
    }

}
