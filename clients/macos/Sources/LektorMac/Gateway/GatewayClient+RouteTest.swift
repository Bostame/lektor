import Foundation
import LektorCore

extension GatewayClient {
    /// Lightweight zero-token connectivity test for any direct or per-action routed provider.
    /// Also parses live model IDs from `GET /models` or `GET /v1/models` to populate the Model picker.
    func testRoute(
        route: ActionRoute,
        apiKey: String,
        baseURL: String = ""
    ) async -> (ok: Bool, message: String, models: [String]) {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let customBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if route == .deepl {
            guard !trimmedKey.isEmpty else { return (false, "Paste a DeepL API key first", []) }
            let isFree = trimmedKey.hasSuffix(":fx")
            let endpoint: String = {
                if !customBase.isEmpty {
                    let root = customBase.hasSuffix("/translate")
                        ? String(customBase.dropLast("/translate".count))
                        : customBase
                    return "\(root)/usage"
                }
                return isFree
                    ? "https://api-free.deepl.com/v2/usage"
                    : "https://api.deepl.com/v2/usage"
            }()
            if let err = Self.validateEndpointURL(endpoint, requireHTTPSForPublicHost: true) {
                return (false, err, [])
            }
            guard let url = URL(string: endpoint) else { return (false, "Invalid DeepL URL", []) }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 10
            req.setValue("DeepL-Auth-Key \(trimmedKey)", forHTTPHeaderField: "Authorization")
            do {
                let (_, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse else { return (false, "No response", []) }
                if (200..<300).contains(http.statusCode) {
                    return (true, isFree ? "Connected (Free :fx)" : "Connected (Pro)", [])
                }
                if http.statusCode == 403 || http.statusCode == 401 {
                    return (false, "Invalid DeepL key (HTTP \(http.statusCode))", [])
                }
                return (false, "DeepL HTTP \(http.statusCode)", [])
            } catch {
                return (false, "Unreachable: \(error.localizedDescription)", [])
            }
        }

        guard let preset = route.directPreset else {
            return (true, "Uses default provider", [])
        }
        if preset.showsAPIKeyInput && preset != .custom && trimmedKey.isEmpty {
            return (false, "Paste a \(preset.label) API key first", [])
        }
        if preset.requiresBaseURLInput && customBase.isEmpty {
            return (false, "Enter a Base URL first", [])
        }
        let resolvedBase = (customBase.isEmpty ? preset.defaultBaseURL : customBase)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let needsHTTPS = (preset != .ollama && preset != .custom) || !trimmedKey.isEmpty
        if let err = Self.validateEndpointURL(resolvedBase, requireHTTPSForPublicHost: needsHTTPS) {
            return (false, err, [])
        }

        if preset == .claude {
            guard let url = URL(string: "\(resolvedBase)/v1/models") else {
                return (false, "Invalid Anthropic URL", [])
            }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 10
            req.setValue(trimmedKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse else { return (false, "No response", []) }
                if (200..<300).contains(http.statusCode) {
                    let models = PromptGuardrails.parseLiveModelIDs(from: data, isClaude: true)
                    let msg = models.isEmpty
                        ? "Connected"
                        : "Connected (\(models.count) \(models.count == 1 ? "model" : "models"))"
                    return (true, msg, models)
                }
                if http.statusCode == 401 || http.statusCode == 403 {
                    return (false, "Invalid Claude key (HTTP \(http.statusCode))", [])
                }
                return (false, "Claude HTTP \(http.statusCode)", [])
            } catch {
                return (false, "Unreachable: \(error.localizedDescription)", [])
            }
        }

        guard let url = URL(string: "\(resolvedBase)/models") else {
            return (false, "Invalid Base URL", [])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        if !trimmedKey.isEmpty {
            req.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return (false, "No response", []) }
            if (200..<300).contains(http.statusCode) {
                let models = PromptGuardrails.parseLiveModelIDs(from: data, isClaude: false, isGemini: preset == .gemini)
                let msg = models.isEmpty
                    ? "Connected"
                    : "Connected (\(models.count) \(models.count == 1 ? "model" : "models"))"
                return (true, msg, models)
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return (false, "Invalid \(preset.label) key (HTTP \(http.statusCode))", [])
            }
            return (false, "\(preset.label) HTTP \(http.statusCode)", [])
        } catch {
            return (false, "Unreachable: \(error.localizedDescription)", [])
        }
    }
}
