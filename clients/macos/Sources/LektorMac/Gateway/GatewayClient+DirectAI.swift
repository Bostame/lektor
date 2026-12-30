import Foundation
import LektorCore

extension GatewayClient {
    /// Zero-Terminal Direct Mode with live SSE streaming (Ollama, LM Studio, MLX, Gemini, OpenAI, Mistral).
    /// Falls back cleanly to non-streaming if the upstream endpoint does not emit SSE chunks.
    func rewriteDirectStream(
        preset: DirectProviderPreset,
        baseURL: String,
        apiKey: String,
        model: String,
        text: String,
        mode: RewriteMode,
        language: LanguageCode,
        languagePair: [LanguageCode] = [.en, .de],
        formality: FormalityLevel,
        explain: Bool = false,
        instruction: String? = nil,
        protectedTerms: [String] = [],
        onDelta: @escaping @MainActor (String) -> Void
    ) async throws -> RewriteResponsePayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GatewayError.emptyInput }

        let resolvedBase = (baseURL.isEmpty ? preset.defaultBaseURL : baseURL)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let resolvedModel = model.isEmpty ? preset.defaultModel : model

        if preset == .claude {
            return try await rewriteClaudeDirectStream(
                baseURL: resolvedBase,
                apiKey: apiKey,
                model: resolvedModel,
                text: text,
                mode: mode,
                language: language,
                languagePair: languagePair,
                formality: formality,
                explain: explain,
                instruction: instruction,
                protectedTerms: protectedTerms,
                onDelta: onDelta
            )
        }

        if let err = Self.validateEndpointURL(resolvedBase, requireHTTPSForPublicHost: preset != .ollama || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            throw GatewayError.httpError(400, err)
        }
        guard let url = URL(string: "\(resolvedBase)/chat/completions") else {
            throw GatewayError.invalidURL
        }

        let start = Date()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let token = apiKey.isEmpty ? "ollama" : apiKey
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let systemPrompt = Self.buildDirectPrompt(
            mode: mode,
            language: language,
            languagePair: languagePair,
            formality: formality,
            explain: explain,
            sourceText: text,
            instruction: instruction,
            protectedTerms: protectedTerms
        )
        let wrappedUser = Self.wrapUserText(text, mode: mode, language: language, languagePair: languagePair, instruction: instruction)
        let lowerModel = resolvedModel.lowercased()
        let isOpenAIReasoning = preset == .openai && (
            lowerModel.hasPrefix("o1") || lowerModel.hasPrefix("o3") || lowerModel.hasPrefix("o4")
            || lowerModel.hasPrefix("gpt-5") || lowerModel.hasPrefix("gpt-6")
        )
        var body: [String: Any] = [
            "model": resolvedModel,
            "stream": true,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": wrappedUser]
            ]
        ]
        if !isOpenAIReasoning {
            body["temperature"] = mode == .fixGrammar ? 0.1 : 0.25
        }
        let lowerBase = baseURL.lowercased()
        if preset == .ollama && (lowerBase.contains(":11434") || lowerBase.contains("ollama") || lowerBase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            // Keep local Ollama weights warm in VRAM for 15 minutes to avoid cold-start pauses.
            body["keep_alive"] = "15m"
        }
        let candidates: [String?] = {
            if preset == .gemini {
                return lowerModel.contains("flash-lite") ? ["none", "minimal", nil] : ["none", "minimal", "low", nil]
            }
            if isOpenAIReasoning {
                return ["minimal", "low", nil]
            }
            return [nil]
        }()
        let effortCacheKey = "\(resolvedBase)|\(resolvedModel)"
        let probeList: [String?] = {
            if let cached = Self.cachedReasoningEffort(for: effortCacheKey) {
                return cached == nil ? [nil] : [cached, nil]
            }
            return candidates
        }()

        var bytes: URLSession.AsyncBytes!
        var resp: URLResponse!
        for effort in probeList {
            if let effort {
                body["reasoning_effort"] = effort
            } else {
                body.removeValue(forKey: "reasoning_effort")
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let pairResp = try await session.bytes(for: req)
            bytes = pairResp.0
            resp = pairResp.1
            if let http = resp as? HTTPURLResponse, http.statusCode == 400, effort != nil {
                continue
            }
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                Self.storeReasoningEffort(effort, for: effortCacheKey)
            }
            break
        }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var errBytes = Data()
            for try await byte in bytes {
                errBytes.append(byte)
                if errBytes.count >= 2048 { break }
            }
            let parsed = PromptGuardrails.extractAPIErrorMessage(from: errBytes)
            throw GatewayError.httpError(http.statusCode, parsed.isEmpty ? "Direct AI request failed" : parsed)
        }

        struct StreamDelta: Decodable { let content: String? }
        struct StreamChoice: Decodable { let delta: StreamDelta? }
        struct StreamChunk: Decodable { let choices: [StreamChoice]? }

        var accumulated = ""
        var streamBytes = 0
        let maxSSEBytes = 262_144
        for try await line in bytes.lines {
            streamBytes += line.utf8.count
            if streamBytes > maxSSEBytes {
                throw GatewayError.httpError(413, "Streaming response exceeded safety size limit.")
            }
            guard line.hasPrefix("data:") else { continue }
            let raw = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if raw.isEmpty || raw == "[DONE]" { break }
            guard let jsonData = raw.data(using: .utf8),
                  let chunk = try? JSONDecoder().decode(StreamChunk.self, from: jsonData),
                  let delta = chunk.choices?.first?.delta?.content,
                  !delta.isEmpty else {
                continue
            }
            accumulated += delta
            await onDelta(delta)
        }

        let rawContent = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawContent.isEmpty else {
            return try await rewriteDirect(
                preset: preset,
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                text: text,
                mode: mode,
                language: language,
                languagePair: languagePair,
                formality: formality,
                explain: explain,
                instruction: instruction,
                protectedTerms: protectedTerms
            )
        }

        let (candidate, rawExplanations) = PromptGuardrails.splitExplanations(raw: rawContent, explain: explain)
        let hijacked = PromptGuardrails.isHijackedOutput(original: text, output: candidate)
        let rewritten = hijacked ? text : candidate
        let explanations = hijacked ? nil : rawExplanations
        let latencyMs = Int(Date().timeIntervalSince(start) * 1000)
        let coreDiffs = WordDiff.compute(original: text, rewritten: rewritten)
        let diffs = coreDiffs.map { DiffOp(op: $0.op, text: $0.text) }

        return RewriteResponsePayload(
            requestId: UUID().uuidString,
            mode: mode.rawValue,
            language: language.rawValue,
            provider: preset.rawValue,
            fallbackFrom: nil,
            model: resolvedModel,
            originalText: text,
            rewrittenText: rewritten,
            changed: rewritten != text,
            diffs: diffs,
            explanations: explanations,
            latencyMs: latencyMs
        )
    }

    /// Zero-Terminal Direct Mode (non-streaming fallback).
    func rewriteDirect(
        preset: DirectProviderPreset,
        baseURL: String,
        apiKey: String,
        model: String,
        text: String,
        mode: RewriteMode,
        language: LanguageCode,
        languagePair: [LanguageCode] = [.en, .de],
        formality: FormalityLevel,
        explain: Bool = false,
        instruction: String? = nil,
        protectedTerms: [String] = []
    ) async throws -> RewriteResponsePayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GatewayError.emptyInput }

        let resolvedBase = (baseURL.isEmpty ? preset.defaultBaseURL : baseURL)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let resolvedModel = model.isEmpty ? preset.defaultModel : model

        if preset == .claude {
            return try await rewriteClaudeDirectStream(
                baseURL: resolvedBase,
                apiKey: apiKey,
                model: resolvedModel,
                text: text,
                mode: mode,
                language: language,
                languagePair: languagePair,
                formality: formality,
                explain: explain,
                instruction: instruction,
                protectedTerms: protectedTerms,
                onDelta: { _ in }
            )
        }

        if let err = Self.validateEndpointURL(resolvedBase, requireHTTPSForPublicHost: preset != .ollama || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            throw GatewayError.httpError(400, err)
        }
        guard let url = URL(string: "\(resolvedBase)/chat/completions") else {
            throw GatewayError.invalidURL
        }

        let start = Date()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let token = apiKey.isEmpty ? "ollama" : apiKey
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let systemPrompt = Self.buildDirectPrompt(
            mode: mode,
            language: language,
            languagePair: languagePair,
            formality: formality,
            explain: explain,
            sourceText: text,
            instruction: instruction,
            protectedTerms: protectedTerms
        )
        let wrappedUser = Self.wrapUserText(text, mode: mode, language: language, languagePair: languagePair, instruction: instruction)
        let lowerModel = resolvedModel.lowercased()
        let isOpenAIReasoning = preset == .openai && (
            lowerModel.hasPrefix("o1") || lowerModel.hasPrefix("o3") || lowerModel.hasPrefix("o4")
            || lowerModel.hasPrefix("gpt-5") || lowerModel.hasPrefix("gpt-6")
        )
        var body: [String: Any] = [
            "model": resolvedModel,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": wrappedUser]
            ]
        ]
        if !isOpenAIReasoning {
            body["temperature"] = mode == .fixGrammar ? 0.1 : 0.25
        }
        let candidates: [String?] = {
            if preset == .gemini {
                return lowerModel.contains("flash-lite") ? ["none", "minimal", nil] : ["none", "minimal", "low", nil]
            }
            if isOpenAIReasoning {
                return ["minimal", "low", nil]
            }
            return [nil]
        }()
        let effortCacheKey = "\(resolvedBase)|\(resolvedModel)"
        let probeList: [String?] = {
            if let cached = Self.cachedReasoningEffort(for: effortCacheKey) {
                return cached == nil ? [nil] : [cached, nil]
            }
            return candidates
        }()

        var data = Data()
        var resp: URLResponse!
        for effort in probeList {
            if let effort {
                body["reasoning_effort"] = effort
            } else {
                body.removeValue(forKey: "reasoning_effort")
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let pairResp = try await session.data(for: req)
            data = pairResp.0
            resp = pairResp.1
            if let http = resp as? HTTPURLResponse, http.statusCode == 400, effort != nil {
                continue
            }
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                Self.storeReasoningEffort(effort, for: effortCacheKey)
            }
            break
        }
        try validate(resp: resp, data: data)

        struct OpenAIChoice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        struct OpenAIResponse: Decodable { let choices: [OpenAIChoice] }

        let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: data)
        let rawContent = (decoded.choices.first?.message.content ?? text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let (candidate, rawExplanations) = PromptGuardrails.splitExplanations(raw: rawContent, explain: explain)
        let hijacked = PromptGuardrails.isHijackedOutput(original: text, output: candidate)
        let rewritten = hijacked ? text : candidate
        let explanations = hijacked ? nil : rawExplanations
        let latencyMs = Int(Date().timeIntervalSince(start) * 1000)

        let coreDiffs = WordDiff.compute(original: text, rewritten: rewritten)
        let diffs = coreDiffs.map { DiffOp(op: $0.op, text: $0.text) }

        return RewriteResponsePayload(
            requestId: UUID().uuidString,
            mode: mode.rawValue,
            language: language.rawValue,
            provider: preset.rawValue,
            fallbackFrom: nil,
            model: resolvedModel,
            originalText: text,
            rewrittenText: rewritten,
            changed: rewritten != text,
            diffs: diffs,
            explanations: explanations,
            latencyMs: latencyMs
        )
    }

    /// Native Anthropic Claude Direct Mode (/v1/messages with SSE streaming).
    func rewriteClaudeDirectStream(
        baseURL: String,
        apiKey: String,
        model: String,
        text: String,
        mode: RewriteMode,
        language: LanguageCode,
        languagePair: [LanguageCode] = [.en, .de],
        formality: FormalityLevel,
        explain: Bool,
        instruction: String? = nil,
        protectedTerms: [String] = [],
        onDelta: @escaping @MainActor (String) -> Void
    ) async throws -> RewriteResponsePayload {
        if let err = Self.validateEndpointURL(baseURL, requireHTTPSForPublicHost: true) {
            throw GatewayError.httpError(400, err)
        }
        guard let url = URL(string: "\(baseURL)/v1/messages") else {
            throw GatewayError.invalidURL
        }

        let start = Date()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let systemPrompt = Self.buildDirectPrompt(
            mode: mode,
            language: language,
            languagePair: languagePair,
            formality: formality,
            explain: explain,
            sourceText: text,
            instruction: instruction,
            protectedTerms: protectedTerms
        )
        let wrappedUser = Self.wrapUserText(text, mode: mode, language: language, languagePair: languagePair, instruction: instruction)
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "temperature": mode == .fixGrammar ? 0.1 : 0.25,
            "stream": true,
            "system": systemPrompt,
            "messages": [["role": "user", "content": wrappedUser]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, resp) = try await session.bytes(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GatewayError.httpError(http.statusCode, "Claude API request failed")
        }

        struct ClaudeDelta: Decodable { let text: String? }
        struct ClaudeEvent: Decodable {
            let type: String?
            let delta: ClaudeDelta?
        }

        var accumulated = ""
        var streamBytes = 0
        let maxSSEBytes = 262_144
        for try await line in bytes.lines {
            streamBytes += line.utf8.count
            if streamBytes > maxSSEBytes {
                throw GatewayError.httpError(413, "Streaming response exceeded safety size limit.")
            }
            guard line.hasPrefix("data:") else { continue }
            let raw = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty,
                  let jsonData = raw.data(using: .utf8),
                  let event = try? JSONDecoder().decode(ClaudeEvent.self, from: jsonData),
                  event.type == "content_block_delta",
                  let deltaText = event.delta?.text,
                  !deltaText.isEmpty else {
                continue
            }
            accumulated += deltaText
            await onDelta(deltaText)
        }

        let rawContent = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        let (candidate, rawExplanations) = PromptGuardrails.splitExplanations(raw: rawContent.isEmpty ? text : rawContent, explain: explain)
        let hijacked = PromptGuardrails.isHijackedOutput(original: text, output: candidate)
        let rewritten = hijacked ? text : candidate
        let explanations = hijacked ? nil : rawExplanations
        let latencyMs = Int(Date().timeIntervalSince(start) * 1000)
        let coreDiffs = WordDiff.compute(original: text, rewritten: rewritten)
        let diffs = coreDiffs.map { DiffOp(op: $0.op, text: $0.text) }

        return RewriteResponsePayload(
            requestId: UUID().uuidString,
            mode: mode.rawValue,
            language: language.rawValue,
            provider: DirectProviderPreset.claude.rawValue,
            fallbackFrom: nil,
            model: model,
            originalText: text,
            rewrittenText: rewritten,
            changed: rewritten != text,
            diffs: diffs,
            explanations: explanations,
            latencyMs: latencyMs
        )
    }

    /// Native DeepL API v2 translation supporting Free (`:fx` key) & Pro endpoints,
    /// optional custom endpoint override, German `Sie`/`du` formality, and `<keep>` glossary tags.
    func translateDeepL(
        apiKey: String,
        baseURL: String = "",
        text: String,
        language: LanguageCode,
        languagePair: [LanguageCode] = [.en, .de],
        formality: FormalityLevel,
        protectedTerms: [String] = []
    ) async throws -> RewriteResponsePayload {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GatewayError.invalidURL
        }
        let customBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpoint: String = {
            if !customBase.isEmpty {
                return customBase.hasSuffix("/translate") ? customBase : "\(customBase)/translate"
            }
            return trimmedKey.hasSuffix(":fx")
                ? "https://api-free.deepl.com/v2/translate"
                : "https://api.deepl.com/v2/translate"
        }()
        if let err = Self.validateEndpointURL(endpoint, requireHTTPSForPublicHost: true) {
            throw GatewayError.httpError(400, err)
        }
        guard let url = URL(string: endpoint) else {
            throw GatewayError.invalidURL
        }

        let resolvedTarget = Self.resolveTranslationTarget(text: text, language: language, pair: languagePair)
        guard resolvedTarget.deeplTarget != nil else {
            throw GatewayError.httpError(
                400,
                "DeepL API does not support \(resolvedTarget.displayName) yet. Switch Translate to an AI engine in Settings."
            )
        }

        let cleanTerms = Self.sanitizeProtectedTerms(protectedTerms)
        var payloadText = text
        var useXML = false
        if !cleanTerms.isEmpty {
            payloadText = text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            let ordered = cleanTerms.sorted { $0.count > $1.count }
            let alternation = ordered.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
            if let re = try? NSRegularExpression(pattern: "\\b(?:\(alternation))\\b", options: []) {
                let range = NSRange(payloadText.startIndex..., in: payloadText)
                payloadText = re.stringByReplacingMatches(
                    in: payloadText,
                    options: [],
                    range: range,
                    withTemplate: "<keep>$0</keep>"
                )
                useXML = true
            }
        }

        let started = Date()

        struct DeepLItem: Decodable {
            let text: String
            let detectedSourceLanguage: String?
            enum CodingKeys: String, CodingKey {
                case text
                case detectedSourceLanguage = "detected_source_language"
            }
        }
        struct DeepLResp: Decodable { let translations: [DeepLItem] }

        func performDeepLCall(for targetCode: LanguageCode) async throws -> (text: String, detected: String?) {
            guard let tLang = targetCode.deeplTarget else {
                throw GatewayError.httpError(
                    400,
                    "DeepL API does not support \(targetCode.displayName) yet. Switch Translate to an AI engine in Settings."
                )
            }
            var bodyObj: [String: Any] = [
                "text": [payloadText],
                "target_lang": tLang,
                "preserve_formatting": true,
            ]
            if targetCode.deeplSupportsFormality {
                if formality == .formal {
                    bodyObj["formality"] = "prefer_more"
                } else if formality == .informal {
                    bodyObj["formality"] = "prefer_less"
                }
            }
            if useXML {
                bodyObj["tag_handling"] = "xml"
                bodyObj["ignore_tags"] = ["keep"]
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("DeepL-Auth-Key \(trimmedKey)", forHTTPHeaderField: "Authorization")
            req.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)

            let (data, resp) = try await session.data(for: req)
            try validate(resp: resp, data: data)
            let decoded = try JSONDecoder().decode(DeepLResp.self, from: data)
            let item = decoded.translations.first
            return (
                (item?.text ?? text).trimmingCharacters(in: .whitespacesAndNewlines),
                item?.detectedSourceLanguage?.lowercased()
            )
        }

        var finalTarget = resolvedTarget
        var callRes = try await performDeepLCall(for: finalTarget)

        // Self-correction: if Auto guessed the same language DeepL actually detected, flip to the other language in the pair once.
        if language == .auto,
           let detected = callRes.detected,
           detected.hasPrefix(finalTarget.rawValue.lowercased()) {
            let normalizedPair = languagePair.filter { $0 != .auto }
            if let alt = normalizedPair.first(where: { $0 != finalTarget && $0.deeplTarget != nil }) {
                finalTarget = alt
                callRes = try await performDeepLCall(for: alt)
            }
        }

        var translated = callRes.text
        if useXML {
            translated = translated
                .replacingOccurrences(of: "<keep>", with: "")
                .replacingOccurrences(of: "</keep>", with: "")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
        }
        let latencyMs = Int(Date().timeIntervalSince(started) * 1000)
        let diffs = WordDiff.compute(original: text, rewritten: translated).map {
            DiffOp(op: $0.op, text: $0.text)
        }
        return RewriteResponsePayload(
            requestId: UUID().uuidString,
            mode: RewriteMode.translate.rawValue,
            language: finalTarget.rawValue,
            provider: "deepl",
            fallbackFrom: nil,
            model: trimmedKey.hasSuffix(":fx") ? "deepl-free" : "deepl-pro",
            originalText: text,
            rewrittenText: translated,
            changed: translated != text,
            diffs: diffs,
            explanations: [],
            latencyMs: latencyMs
        )
    }
}
