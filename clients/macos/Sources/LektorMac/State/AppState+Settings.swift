import AppKit
import Foundation
import LektorCore
import ServiceManagement

extension AppState {
    func beginEditingSettings() {
        // Re-sync actual macOS Login Items status in case it changed in System Settings
        let osLoginEnabled = SMAppService.mainApp.status == .enabled
        if launchAtLogin != osLoginEnabled {
            isRestoringSettings = true
            launchAtLogin = osLoginEnabled
            isRestoringSettings = false
        }
        if !isEditingSettings {
            settingsSnapshot = SettingsSnapshot(
                connectionMode: connectionMode,
                gatewayURL: gatewayURL,
                apiKey: apiKey,
                selectedProvider: selectedProvider,
                directPreset: directPreset,
                directAPIKey: directAPIKey,
                directBaseURL: directBaseURL,
                directModel: directModel,
                fixRoute: fixRoute,
                rewriteRoute: rewriteRoute,
                translateRoute: translateRoute,
                deeplAPIKey: deeplAPIKey,
                providerKeys: providerKeys,
                routeBaseURLs: routeBaseURLs,
                routeModels: routeModels,
                liveAIEnabled: liveAIEnabled,
                autoCheckUpdates: autoCheckUpdates,
                uiLanguage: uiLanguage,
                themeMode: themeMode,
                rememberPerAppTone: rememberPerAppTone,
                selectionQuickButtonEnabled: selectionQuickButtonEnabled,
                clipboardOCREnabled: clipboardOCREnabled,
                launchAtLogin: launchAtLogin,
                primaryLanguage: primaryLanguage,
                secondaryLanguage: secondaryLanguage,
                verifiedStatuses: verifiedStatuses,
                fetchedModelsByProvider: fetchedModelsByProvider
            )
            isEditingSettings = true
        }
        routeTestStatus = [:]
        gatewayTestStatus = .idle
        settingsSaveFeedback = .none
        showOnboarding = false
        showShortcutGuide = false
        showPerActionRouting = false
        activeSettingsTab = .engines
        hydrateAllVerifiedStatuses()
        showSettings = true
    }

    func cancelSettings() {
        if let snap = settingsSnapshot {
            isRestoringSettings = true
            connectionMode = snap.connectionMode
            gatewayURL = snap.gatewayURL
            apiKey = snap.apiKey
            selectedProvider = snap.selectedProvider
            directPreset = snap.directPreset
            directAPIKey = snap.directAPIKey
            directBaseURL = snap.directBaseURL
            directModel = snap.directModel
            fixRoute = snap.fixRoute
            rewriteRoute = snap.rewriteRoute
            translateRoute = snap.translateRoute
            deeplAPIKey = snap.deeplAPIKey
            providerKeys = snap.providerKeys
            routeBaseURLs = snap.routeBaseURLs
            routeModels = snap.routeModels
            liveAIEnabled = snap.liveAIEnabled
            autoCheckUpdates = snap.autoCheckUpdates
            uiLanguage = snap.uiLanguage
            themeMode = snap.themeMode
            rememberPerAppTone = snap.rememberPerAppTone
            selectionQuickButtonEnabled = snap.selectionQuickButtonEnabled
            clipboardOCREnabled = snap.clipboardOCREnabled
            launchAtLogin = snap.launchAtLogin
            primaryLanguage = snap.primaryLanguage
            secondaryLanguage = snap.secondaryLanguage
            verifiedStatuses = snap.verifiedStatuses
            fetchedModelsByProvider = snap.fetchedModelsByProvider
            isRestoringSettings = false
        }
        settingsSnapshot = nil
        isEditingSettings = false
        routeTestStatus = [:]
        gatewayTestStatus = .idle
        errorMessage = nil
        showSettings = false
        showOnboarding = false
        refreshClipboardImageState()
    }

    func commitSettings(closeAfter: Bool = true) -> String? {
        let isDE = uiLanguage == .de
            || (uiLanguage == .auto && (Locale.preferredLanguages.first?.lowercased().hasPrefix("de") ?? false))
        let trimmedGatewayKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        func failEngine(_ message: String, openRouting: Bool = false) -> String {
            activeSettingsTab = .engines
            if openRouting { showPerActionRouting = true }
            return message
        }

        if connectionMode == .gateway {
            let trimmedGW = gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if let err = GatewayClient.validateEndpointURL(trimmedGW, requireHTTPSForPublicHost: !trimmedGatewayKey.isEmpty) {
                return failEngine("Self-Hosted AI (Gateway URL): \(err)")
            }
        } else if connectionMode == .direct {
            let rawBase = directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveBase = rawBase.isEmpty ? directPreset.defaultBaseURL : rawBase
            let rawModel = directModel.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveModel = rawModel.isEmpty ? directPreset.defaultModel : rawModel
            let trimmedKey = directAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let needsHTTPS = (directPreset != .ollama && directPreset != .custom) || !trimmedKey.isEmpty
            if let err = GatewayClient.validateEndpointURL(effectiveBase, requireHTTPSForPublicHost: needsHTTPS) {
                return failEngine("\(directPreset.label) Base URL: \(err)")
            }
            if effectiveModel.isEmpty {
                return failEngine(
                    isDE
                        ? "\(directPreset.label): Modellname eingeben oder Standard-Engine wechseln."
                        : "\(directPreset.label): Enter a Model name before saving, or switch Default Engine."
                )
            }
            let requiresCloudKey = directPreset != .ollama && directPreset != .custom
            if requiresCloudKey && trimmedKey.isEmpty {
                return failEngine(
                    isDE
                        ? "\(directPreset.label): API-Schlüssel eingeben oder Standard-Engine wechseln."
                        : "\(directPreset.label): Enter an API key before saving, or switch Default Engine."
                )
            }
        }

        let actionRoutes: [(String, ActionRoute)] = [
            (t("tab.fix"), fixRoute),
            (t("tab.rewrite"), rewriteRoute),
            (t("tab.translate"), translateRoute),
        ]
        for (actionName, route) in actionRoutes {
            guard route != .inherit, route != .offline else { continue }
            if route == .gateway {
                let trimmedGW = gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if let err = GatewayClient.validateEndpointURL(trimmedGW, requireHTTPSForPublicHost: !trimmedGatewayKey.isEmpty) {
                    return failEngine(
                        isDE
                            ? "\(actionName) (\(route.label)): \(err) Oder Route auf Standard zurücksetzen."
                            : "\(actionName) (\(route.label)): \(err) Or switch the route back to Default.",
                        openRouting: true
                    )
                }
                continue
            }
            if route == .deepl {
                let key = apiKey(for: .deepl).trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty {
                    return failEngine(
                        isDE
                            ? "\(actionName) (\(route.label)): API-Schlüssel eingeben oder Route auf Standard zurücksetzen."
                            : "\(actionName) (\(route.label)): Enter an API key, or switch the route back to Default.",
                        openRouting: true
                    )
                }
                let customDeepL = baseURL(for: .deepl).trimmingCharacters(in: .whitespacesAndNewlines)
                if !customDeepL.isEmpty,
                   let err = GatewayClient.validateEndpointURL(customDeepL, requireHTTPSForPublicHost: true) {
                    return failEngine("\(actionName) (\(route.label)): \(err)", openRouting: true)
                }
                continue
            }
            if let preset = route.directPreset {
                let effectiveBase = baseURL(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
                let effectiveModel = model(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
                let key = apiKey(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
                let needsHTTPS = (preset != .ollama && preset != .custom) || !key.isEmpty
                if let err = GatewayClient.validateEndpointURL(effectiveBase, requireHTTPSForPublicHost: needsHTTPS) {
                    return failEngine(
                        isDE
                            ? "\(actionName) (\(route.label)): \(err) Oder Route auf Standard zurücksetzen."
                            : "\(actionName) (\(route.label)): \(err) Or switch the route back to Default.",
                        openRouting: true
                    )
                }
                if effectiveModel.isEmpty {
                    return failEngine(
                        isDE
                            ? "\(actionName) (\(route.label)): Modellname eingeben oder Route auf Standard zurücksetzen."
                            : "\(actionName) (\(route.label)): Enter a Model name, or switch the route back to Default.",
                        openRouting: true
                    )
                }
                let requiresCloudKey = preset != .ollama && preset != .custom
                if requiresCloudKey && key.isEmpty {
                    return failEngine(
                        isDE
                            ? "\(actionName) (\(route.label)): API-Schlüssel eingeben oder Route auf Standard zurücksetzen."
                            : "\(actionName) (\(route.label)): Enter an API key, or switch the route back to Default.",
                        openRouting: true
                    )
                }
            }
        }

        // Persist all Settings values atomically to UserDefaults + single Keychain bundle
        sessionEngineOverrides.removeAll()
        UserDefaults.standard.set(connectionMode.rawValue, forKey: "lektor.connectionMode")
        UserDefaults.standard.set(gatewayURL, forKey: "lektor.gatewayURL")
        UserDefaults.standard.set(selectedProvider, forKey: "lektor.selectedProvider")
        UserDefaults.standard.set(directPreset.rawValue, forKey: "lektor.directPreset")
        UserDefaults.standard.set(directBaseURL, forKey: "lektor.directBaseURL")
        UserDefaults.standard.set(directModel, forKey: "lektor.directModel")
        UserDefaults.standard.set(fixRoute.rawValue, forKey: "lektor.route.fix")
        UserDefaults.standard.set(rewriteRoute.rawValue, forKey: "lektor.route.rewrite")
        UserDefaults.standard.set(translateRoute.rawValue, forKey: "lektor.route.translate")
        UserDefaults.standard.set(liveAIEnabled, forKey: "lektor.liveAIEnabled")
        UserDefaults.standard.set(autoCheckUpdates, forKey: "lektor.autoCheckUpdates")
        UserDefaults.standard.set(uiLanguage.rawValue, forKey: "lektor.uiLanguage")
        UserDefaults.standard.set(themeMode.rawValue, forKey: "lektor.themeMode")
        UserDefaults.standard.set(rememberPerAppTone, forKey: "lektor.rememberPerAppTone")
        UserDefaults.standard.set(selectionQuickButtonEnabled, forKey: "lektor.selectionQuickButtonEnabled")
        UserDefaults.standard.set(clipboardOCREnabled, forKey: "lektor.clipboardOCREnabled")
        refreshClipboardImageState()
        if let snap = settingsSnapshot, snap.launchAtLogin != launchAtLogin {
            applyLaunchAtLogin(launchAtLogin)
        }
        UserDefaults.standard.set(primaryLanguage.rawValue, forKey: "lektor.primaryLanguage")
        UserDefaults.standard.set(secondaryLanguage.rawValue, forKey: "lektor.secondaryLanguage")
        if let data = try? JSONEncoder().encode(routeBaseURLs) {
            UserDefaults.standard.set(data, forKey: "lektor.routeBaseURLs")
        }
        if let data = try? JSONEncoder().encode(routeModels) {
            UserDefaults.standard.set(data, forKey: "lektor.routeModels")
        }
        if let data = try? JSONEncoder().encode(verifiedStatuses) {
            UserDefaults.standard.set(data, forKey: "lektor.verifiedStatuses")
        }
        if let data = try? JSONEncoder().encode(fetchedModelsByProvider) {
            UserDefaults.standard.set(data, forKey: "lektor.fetchedModels")
        }

        flushSecretsNow()
        if closeAfter {
            settingsSnapshot = nil
            isEditingSettings = false
            showSettings = false
            showOnboarding = false
        } else {
            // Refresh draft snapshot so subsequent Cancel reverts only edits after this Save
            settingsSnapshot = SettingsSnapshot(
                connectionMode: connectionMode,
                gatewayURL: gatewayURL,
                apiKey: apiKey,
                selectedProvider: selectedProvider,
                directPreset: directPreset,
                directAPIKey: directAPIKey,
                directBaseURL: directBaseURL,
                directModel: directModel,
                fixRoute: fixRoute,
                rewriteRoute: rewriteRoute,
                translateRoute: translateRoute,
                deeplAPIKey: deeplAPIKey,
                providerKeys: providerKeys,
                routeBaseURLs: routeBaseURLs,
                routeModels: routeModels,
                liveAIEnabled: liveAIEnabled,
                autoCheckUpdates: autoCheckUpdates,
                uiLanguage: uiLanguage,
                themeMode: themeMode,
                rememberPerAppTone: rememberPerAppTone,
                selectionQuickButtonEnabled: selectionQuickButtonEnabled,
                clipboardOCREnabled: clipboardOCREnabled,
                launchAtLogin: launchAtLogin,
                primaryLanguage: primaryLanguage,
                secondaryLanguage: secondaryLanguage,
                verifiedStatuses: verifiedStatuses,
                fetchedModelsByProvider: fetchedModelsByProvider
            )
        }
        return nil
    }

    /// Unique non-default, non-offline routes selected in Per-Action Routing (Fix -> Rewrite -> Translate).
    var activeRoutedProviders: [ActionRoute] {
        var result: [ActionRoute] = []
        for route in [fixRoute, rewriteRoute, translateRoute] {
            guard route != .inherit, route != .offline else { continue }
            if !result.contains(route) {
                result.append(route)
            }
        }
        return result
    }

    func apiKey(for route: ActionRoute) -> String {
        if route == .deepl {
            return deeplAPIKey
        }
        if let preset = route.directPreset {
            if let mapped = providerKeys[preset.rawValue], !mapped.isEmpty {
                return mapped
            }
            if preset == directPreset {
                return directAPIKey
            }
        }
        return providerKeys[route.rawValue] ?? ""
    }

    func pruneInactiveRouteTestStatuses() {
        let activeKeys = Set(activeRoutedProviders.map(\.rawValue))
        let defaultStoreKey: String = {
            switch connectionMode {
            case .gateway: return "gateway"
            case .direct: return directPreset.rawValue
            case .offline: return ""
            }
        }()
        for key in Array(routeTestStatus.keys) where key != "direct" {
            if !activeKeys.contains(key) {
                routeTestStatus.removeValue(forKey: key)
                if key != defaultStoreKey {
                    verifiedStatuses.removeValue(forKey: key)
                }
            }
        }
        for route in activeRoutedProviders {
            if routeTestStatus[route.rawValue] == nil {
                hydrateVerifiedStatus(for: route.rawValue)
            }
        }
        saveVerifiedStatuses()
    }

    func setAPIKey(_ value: String, for route: ActionRoute) {
        guard value != apiKey(for: route) else { return }
        clearVerified(for: route.rawValue)
        if route == .deepl {
            deeplAPIKey = value
            return
        }
        let keyId = route.directPreset?.rawValue ?? route.rawValue
        providerKeys[keyId] = value
        if route.directPreset == directPreset {
            isRestoringSettings = true
            directAPIKey = value
            isRestoringSettings = false
        }
    }

    func baseURL(for route: ActionRoute) -> String {
        if route == .gateway {
            return gatewayURL
        }
        if let custom = routeBaseURLs[route.rawValue] {
            return custom
        }
        if route == .deepl {
            return ""
        }
        if route.directPreset == directPreset && !directBaseURL.isEmpty {
            return directBaseURL
        }
        return route.directPreset?.defaultBaseURL ?? ""
    }

    func setBaseURL(_ value: String, for route: ActionRoute) {
        guard value != baseURL(for: route) else { return }
        clearVerified(for: route.rawValue)
        if route == .gateway {
            gatewayURL = value
            return
        }
        routeBaseURLs[route.rawValue] = value
        if route.directPreset == directPreset {
            isRestoringSettings = true
            directBaseURL = value
            isRestoringSettings = false
        }
    }

    /// Display value for Model input fields: never pre-fills a hardcoded model when empty.
    func displayModel(for route: ActionRoute) -> String {
        if let custom = routeModels[route.rawValue], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return custom
        }
        if route.directPreset == directPreset && !directModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return directModel
        }
        return ""
    }

    func model(for route: ActionRoute) -> String {
        if let custom = routeModels[route.rawValue], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return custom
        }
        if route.directPreset == directPreset && !directModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return directModel
        }
        if route == .ollama, let firstLocal = discoveredLocalServers.first, !firstLocal.recommendedModel.isEmpty {
            return firstLocal.recommendedModel
        }
        return route.directPreset?.defaultModel ?? ""
    }

    func setModel(_ value: String, for route: ActionRoute) {
        routeModels[route.rawValue] = value
        if route.directPreset == directPreset {
            isRestoringSettings = true
            directModel = value
            isRestoringSettings = false
        }
    }

    func availableModels(for providerId: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for m in fetchedModelsByProvider[providerId] ?? [] {
            if seen.insert(m).inserted { out.append(m) }
        }
        if providerId == "ollama" || providerId == "custom" {
            for m in detectedLocalModels {
                if seen.insert(m).inserted { out.append(m) }
            }
        }
        return out
    }

    func resetGatewaySettings() {
        gatewayURL = "http://127.0.0.1:8090"
        apiKey = ""
        selectedProvider = ""
        providers = []
        clearVerified(for: "gateway")
        errorMessage = nil
    }

    func resetDirectProviderSettings() {
        let pid = directPreset.rawValue
        isRestoringSettings = true
        directBaseURL = directPreset == .ollama ? "" : directPreset.defaultBaseURL
        directModel = ""
        directAPIKey = ""
        routeBaseURLs.removeValue(forKey: pid)
        routeModels.removeValue(forKey: pid)
        providerKeys.removeValue(forKey: pid)
        isRestoringSettings = false
        clearVerified(for: "direct")
        fetchedModelsByProvider.removeValue(forKey: pid)
    }

    func resetRouteSettings(_ route: ActionRoute) {
        if route == .gateway {
            resetGatewaySettings()
            return
        }
        let rid = route.rawValue
        routeBaseURLs.removeValue(forKey: rid)
        routeModels.removeValue(forKey: rid)
        providerKeys.removeValue(forKey: rid)
        if route == .deepl {
            isRestoringSettings = true
            deeplAPIKey = ""
            isRestoringSettings = false
        } else if route.directPreset == directPreset {
            isRestoringSettings = true
            directAPIKey = ""
            directBaseURL = directPreset == .ollama ? "" : directPreset.defaultBaseURL
            directModel = ""
            isRestoringSettings = false
        }
        clearVerified(for: rid)
        fetchedModelsByProvider.removeValue(forKey: rid)
    }

    func resetAllActionRoutes() {
        fixRoute = .inherit
        rewriteRoute = .inherit
        translateRoute = .inherit
        pruneInactiveRouteTestStatuses()
    }

    func testProviderRoute(_ route: ActionRoute) {
        if route == .gateway {
            Task { await refreshProviders(userInitiated: true) }
            return
        }
        let keyId = route.rawValue
        routeTestStatus[keyId] = .testing
        let keyVal = apiKey(for: route)
        let urlVal = baseURL(for: route)
        Task {
            let res = await client.testRoute(route: route, apiKey: keyVal, baseURL: urlVal)
            if !res.models.isEmpty {
                fetchedModelsByProvider[keyId] = res.models
                let curModel = (routeModels[keyId] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if curModel.isEmpty || LocalAIDiscovery.isNonChatModel(curModel) {
                    let preferred = LocalAIDiscovery.pickPreferredChatModel(
                        from: res.models,
                        preferredDefault: route.directPreset?.defaultModel ?? ""
                    )
                    if !preferred.isEmpty {
                        setModel(preferred, for: route)
                    }
                }
            }
            if res.ok {
                recordVerified(for: keyId, message: res.message)
            } else {
                clearVerified(for: keyId)
                routeTestStatus[keyId] = .failed(res.message)
            }
        }
    }

    func testDirectProvider() {
        routeTestStatus["direct"] = .testing
        let pid = directPreset.rawValue
        let route = ActionRoute(rawValue: pid) ?? .custom
        let keyVal = directAPIKey
        let urlVal = directBaseURL
        Task {
            let res = await client.testRoute(route: route, apiKey: keyVal, baseURL: urlVal)
            if !res.models.isEmpty {
                fetchedModelsByProvider[pid] = res.models
                let curDirect = directModel.trimmingCharacters(in: .whitespacesAndNewlines)
                if curDirect.isEmpty || LocalAIDiscovery.isNonChatModel(curDirect) {
                    let preferred = LocalAIDiscovery.pickPreferredChatModel(
                        from: res.models,
                        preferredDefault: directPreset.defaultModel
                    )
                    if !preferred.isEmpty {
                        directModel = preferred
                    }
                }
            }
            if res.ok {
                recordVerified(for: "direct", message: res.message)
            } else {
                clearVerified(for: "direct")
                routeTestStatus["direct"] = .failed(res.message)
            }
        }
    }

}
