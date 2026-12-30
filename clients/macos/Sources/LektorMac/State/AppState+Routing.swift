import AppKit
import Foundation
import LektorCore

extension AppState {
    func routeForTab(_ tab: PrimaryTab) -> ActionRoute {
        switch tab {
        case .fix: return fixRoute
        case .rewrite: return rewriteRoute
        case .translate: return translateRoute
        }
    }

    func effectiveRoute(for tab: PrimaryTab) -> ActionRoute {
        if let ov = sessionEngineOverrides[tab] {
            return ov.route
        }
        let r = routeForTab(tab)
        if r != .inherit { return r }
        switch connectionMode {
        case .offline: return .offline
        case .gateway: return .gateway
        case .direct: return ActionRoute(rawValue: directPreset.rawValue) ?? .ollama
        }
    }

    func effectiveGatewayProvider(for tab: PrimaryTab) -> String {
        if let ov = sessionEngineOverrides[tab], ov.route == .gateway, let pid = ov.gatewayProviderId {
            return pid
        }
        return selectedProvider
    }

    func effectiveModel(for tab: PrimaryTab, route: ActionRoute) -> String {
        if let ov = sessionEngineOverrides[tab], ov.route == route, let mid = ov.modelId, !mid.isEmpty {
            return mid
        }
        return model(for: route)
    }

    private func shortModelTag(_ raw: String) -> String {
        let base = raw.split(separator: "/").last.map(String.init) ?? raw
        let cleaned = base.replacingOccurrences(
            of: "(:latest|-(instruct|chat|latest|preview|it|q[0-9][a-z0-9_]*|fp16|bf16))+$",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Returns all ready/configured engines the user can switch to directly from the HUD header pill.
    func availableEngineOptions(for tab: PrimaryTab) -> [SwitchableEngineOption] {
        var opts: [SwitchableEngineOption] = []

        if tab == .fix {
            opts.append(SwitchableEngineOption(
                id: "offline",
                label: "Offline (0 ms)",
                route: .offline,
                gatewayProviderId: nil,
                modelId: nil
            ))
        }

        // Self-Hosted Gateway (included whenever Gateway is configured or verified)
        let hasGateway = !gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (
            connectionMode == .gateway
            || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !providers.isEmpty
            || verifiedStatuses["gateway"] != nil
            || activeRoutedProviders.contains(.gateway)
        )
        if hasGateway {
            let tabProviders = providers.filter { p in
                let isTranslateOnly = (p.translateOnly ?? false) || p.id.lowercased() == "deepl"
                return !isTranslateOnly || tab == .translate
            }
            if tabProviders.count > 1 {
                for p in tabProviders {
                    let key = p.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let isSelfHosted = key == "homelab" || key == "self-hosted" || key == "self_hosted" || key.hasPrefix("self-hosted:")
                    let name = isSelfHosted ? "Self-Hosted" : p.label
                    let shortMod = key == "deepl" ? "" : shortModelTag(p.model)
                    opts.append(SwitchableEngineOption(
                        id: "gateway:\(p.id)",
                        label: shortMod.isEmpty ? name : "\(name) (\(shortMod))",
                        route: .gateway,
                        gatewayProviderId: p.id,
                        modelId: nil
                    ))
                }
            } else {
                let first = tabProviders.first ?? providers.first
                let shortMod = shortModelTag(first?.model ?? "")
                opts.append(SwitchableEngineOption(
                    id: "gateway",
                    label: shortMod.isEmpty ? "Self-Hosted Gateway" : "Self-Hosted (\(shortMod))",
                    route: .gateway,
                    gatewayProviderId: first?.id,
                    modelId: nil
                ))
            }
        }

        // Local Model (Ollama / LM Studio / MLX / vLLM / Local)
        let ollamaURL = baseURL(for: .ollama).trimmingCharacters(in: .whitespacesAndNewlines)
        let localModels = availableModels(for: "ollama")
        let hasLocal = !ollamaURL.isEmpty && (
            (connectionMode == .direct && directPreset == .ollama)
            || verifiedStatuses["ollama"] != nil
            || !localModels.isEmpty
            || activeRoutedProviders.contains(.ollama)
            || !(routeBaseURLs["ollama"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        if hasLocal {
            let runtime = DirectProviderPreset.localRuntimeLabel(for: ollamaURL)
            if localModels.count > 1 {
                for m in localModels.prefix(8) {
                    let shortMod = shortModelTag(m)
                    opts.append(SwitchableEngineOption(
                        id: "ollama:\(m)",
                        label: shortMod.isEmpty ? runtime : "\(runtime) (\(shortMod))",
                        route: .ollama,
                        gatewayProviderId: nil,
                        modelId: m
                    ))
                }
            } else {
                let shortMod = shortModelTag(model(for: .ollama))
                opts.append(SwitchableEngineOption(
                    id: "ollama",
                    label: shortMod.isEmpty ? runtime : "\(runtime) (\(shortMod))",
                    route: .ollama,
                    gatewayProviderId: nil,
                    modelId: nil
                ))
            }
        }

        // Configured Cloud & Custom APIs (only those with an API key or explicitly configured)
        for route in [ActionRoute.gemini, .claude, .openai, .mistral, .custom] {
            let key = apiKey(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
            let isConfigured: Bool = {
                if route == .custom {
                    return (connectionMode == .direct && directPreset == .custom)
                        || verifiedStatuses["custom"] != nil
                        || !key.isEmpty
                        || activeRoutedProviders.contains(.custom)
                        || !(routeBaseURLs["custom"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                return !key.isEmpty
            }()
            guard isConfigured else { continue }
            let name = route.directPreset?.shortLabel ?? route.label
            let shortMod = shortModelTag(model(for: route))
            opts.append(SwitchableEngineOption(
                id: route.rawValue,
                label: shortMod.isEmpty ? name : "\(name) (\(shortMod))",
                route: route,
                gatewayProviderId: nil,
                modelId: nil
            ))
        }

        // DeepL API (strictly on Translate tab when configured)
        if tab == .translate && !deeplAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            opts.append(SwitchableEngineOption(
                id: "deepl",
                label: "DeepL API",
                route: .deepl,
                gatewayProviderId: nil,
                modelId: nil
            ))
        }

        return opts
    }

    func isEngineOptionSelected(_ opt: SwitchableEngineOption, for tab: PrimaryTab) -> Bool {
        guard let ov = sessionEngineOverrides[tab] else { return false }
        return ov.id == opt.id
    }

    /// Session-only HUD engine switch for the active tab (never mutates saved Settings/UserDefaults).
    /// Pass `nil` to return to `Auto (Default)`.
    func selectEngineOption(_ opt: SwitchableEngineOption?, for tab: PrimaryTab) {
        if let opt {
            sessionEngineOverrides[tab] = opt
        } else {
            sessionEngineOverrides.removeValue(forKey: tab)
        }
        let eff = effectiveRoute(for: tab)
        if eff == .offline {
            cancelInFlightAI()
            return
        }
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && (tab != .fix || lastResult != nil || liveAIEnabled) {
            triggerImmediateAI()
        }
    }

    var hasCustomActionRoutes: Bool {
        fixRoute != .inherit || rewriteRoute != .inherit || translateRoute != .inherit
    }

    var detectedLocalModels: [String] {
        discoveredLocalServers.flatMap(\.models)
    }

    func detectLocalAI(autoApply: Bool = true) {
        guard !isDetectingLocalAI else { return }
        isDetectingLocalAI = true
        localAIStatusText = "Scanning 127.0.0.1…"
        Task {
            let found = await LocalAIDiscoveryService.discoverLocalServers()
            discoveredLocalServers = found
            isDetectingLocalAI = false
            guard let first = found.first else {
                localAIStatusText = "No local Ollama / LM Studio / MLX detected"
                return
            }
            if autoApply {
                connectionMode = .direct
                directPreset = .ollama
                directBaseURL = first.baseURL
                if !first.recommendedModel.isEmpty {
                    directModel = first.recommendedModel
                }
            }
            var allLocalModels: [String] = []
            var seen = Set<String>()
            for srv in found {
                for m in srv.models where seen.insert(m).inserted {
                    allLocalModels.append(m)
                }
            }
            if !allLocalModels.isEmpty {
                fetchedModelsByProvider["ollama"] = allLocalModels
            }
            let count = first.models.count
            localAIStatusText = "Found \(first.label) (\(count) model\(count == 1 ? "" : "s"))"
            recordVerified(for: "ollama", message: "Connected · \(first.label) (\(count) model\(count == 1 ? "" : "s"))")
        }
    }

}
