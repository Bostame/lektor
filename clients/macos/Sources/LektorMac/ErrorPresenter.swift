import Foundation

/// Translates technical HTTP, Gateway, and network errors into calm,
/// plain-language messages that everyday users can immediately act on.
enum ErrorPresenter {
    static func offlineModeMessage(for mode: RewriteMode) -> String {
        switch mode.primaryTab {
        case .translate:
            return "Translate requires an AI engine. Local Fix still works offline — connect a Local Model or an API key in Settings."
        case .rewrite:
            return "Rewrite requires an AI engine. Local Fix still works offline — connect a Local Model or an API key in Settings."
        case .fix:
            return "You're in Local-Only (0 ms) mode. Connect a Local Model, an API key, or Self-Hosted Gateway in Settings to run AI Fix."
        }
    }

    static func missingKeyMessage(for preset: DirectProviderPreset) -> String {
        "Add your \(preset.label) API key in Settings to use AI Rewrite & Translate (keys stay encrypted in macOS Keychain)."
    }

    static func describe(
        _ error: Error,
        connectionMode: ConnectionMode,
        directPreset: DirectProviderPreset,
        providerOverride: String? = nil
    ) -> String {
        let providerName: String = {
            if let override = providerOverride, !override.isEmpty { return override }
            switch connectionMode {
            case .direct: return directPreset.label
            case .gateway: return "Lektor Gateway"
            case .offline: return "Local-Only mode"
            }
        }()

        if let gwErr = error as? GatewayError {
            switch gwErr {
            case .invalidURL:
                return "The \(providerName) URL looks invalid. Check the address in Settings."
            case .emptyInput:
                return "Select or type some text first."
            case .httpError(let code, let detail):
                return describeHTTP(code: code, detail: detail, providerName: providerName, directPreset: directPreset, connectionMode: connectionMode)
            }
        }

        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain {
            switch nsErr.code {
            case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
                if connectionMode == .direct && directPreset == .ollama {
                    return "Can't reach your Local Model server. Start Ollama, LM Studio, or MLX, or check the Base URL in Settings."
                }
                return "Can't reach \(providerName). Make sure it's running, or switch provider in Settings."
            case NSURLErrorNotConnectedToInternet:
                return "You appear to be offline. Local 0 ms Fix still works — connect to the internet or use a Local Model for AI."
            case NSURLErrorTimedOut:
                return "\(providerName) took too long to respond. Retry or switch to a faster model in Settings."
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                return "Could not find the \(providerName) server address. Check your URL or VPN connection in Settings."
            default:
                break
            }
        }

        return error.localizedDescription
    }

    private static func describeHTTP(
        code: Int,
        detail: String,
        providerName: String,
        directPreset: DirectProviderPreset,
        connectionMode: ConnectionMode
    ) -> String {
        switch code {
        case 400:
            let clean = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty && !clean.hasPrefix("{") && !clean.hasPrefix("[") && clean != "Direct AI request failed" {
                return "\(providerName) rejected the request (HTTP 400): \(clean)"
            }
            return "\(providerName) rejected the request (HTTP 400). Check the selected model in Settings."
        case 401:
            return "\(providerName) rejected your API key. Check or update your key in Settings."
        case 403:
            if connectionMode == .direct && directPreset == .ollama {
                return "Your Local Model server blocked the request (HTTP 403). Check CORS/origin settings or your Base URL in Settings."
            }
            return "Access denied by \(providerName) (HTTP 403). Verify your API key and permissions in Settings."
        case 404:
            if connectionMode == .direct && directPreset == .ollama {
                return "Local model not found on the server. Click Test in Settings to pick an installed model, or verify the model name."
            }
            return "Endpoint or model not found on \(providerName) (HTTP 404). Check your URL and model name in Settings."
        case 413:
            return "Text is over the 8,000-character AI limit. Select a shorter section and try again."
        case 429:
            return "Rate limit reached on \(providerName). Wait a moment or switch to another provider."
        case 500...599:
            return "\(providerName) is temporarily unavailable (HTTP \(code)). Retry in a moment or switch provider."
        default:
            let clean = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty || clean.hasPrefix("{") || clean.hasPrefix("[") {
                return "\(providerName) returned an error (HTTP \(code)). Check Settings and try again."
            }
            return clean
        }
    }
}
