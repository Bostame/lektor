import AppKit
import Foundation

@MainActor
final class AppState: ObservableObject {
    @Published var gatewayURL: String {
        didSet { UserDefaults.standard.set(gatewayURL, forKey: "lektor.gatewayURL") }
    }
    @Published var apiKey: String {
        didSet { UserDefaults.standard.set(apiKey, forKey: "lektor.apiKey") }
    }
    @Published var selectedMode: RewriteMode = .fixGrammar
    @Published var selectedLanguage: LanguageCode = .auto
    @Published var selectedFormality: FormalityLevel = .auto
    @Published var selectedProvider: String = ""

    @Published var providers: [ProviderInfo] = []
    @Published var inputText: String = ""
    @Published var lastResult: RewriteResponsePayload?
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var showSettings: Bool = false
    @Published var copiedFeedback: Bool = false
    @Published var showCleanResult: Bool = false

    private let client = GatewayClient()

    init() {
        self.gatewayURL = UserDefaults.standard.string(forKey: "lektor.gatewayURL") ?? "http://127.0.0.1:8090"
        self.apiKey = UserDefaults.standard.string(forKey: "lektor.apiKey") ?? ""
    }

    func refreshProviders() async {
        do {
            let fetched = try await client.fetchProviders(baseURL: gatewayURL, apiKey: apiKey)
            providers = fetched
            if selectedProvider.isEmpty, let def = fetched.first(where: { $0.isDefault }) {
                selectedProvider = def.id
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadFromClipboardAndRewrite() async {
        guard let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty else {
            errorMessage = "Clipboard is empty. Copy text first (⌘C) and try again."
            return
        }
        if !apiKey.isEmpty && clip.trimmingCharacters(in: .whitespacesAndNewlines) == apiKey {
            errorMessage = "Your clipboard still holds your Lektor API key. Copy some text you want to rewrite first (⌘C)!"
            return
        }
        inputText = clip
        await runRewrite()
    }

    func runRewrite() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let res = try await client.rewrite(
                baseURL: gatewayURL,
                apiKey: apiKey,
                text: inputText,
                mode: selectedMode,
                language: selectedLanguage,
                formality: selectedFormality,
                provider: selectedProvider.isEmpty ? nil : selectedProvider
            )
            lastResult = res
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func copyRewrittenToClipboard() {
        guard let text = lastResult?.rewrittenText else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
