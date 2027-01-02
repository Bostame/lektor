package dev.lektor.android.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.Call
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext

data class AiRewriteRequest(
    val text: String,
    val pillar: Pillar,
    val rewriteStyle: RewriteStyle,
    val languageSelection: String,
    val formality: FormalityPreference,
    val customInstruction: String,
    val explain: Boolean,
    val settings: LektorSettings,
    val secrets: LektorSecrets,
    val routeOverride: RouteTarget? = null,
)

data class AiRewriteResult(
    val text: String,
    val explanation: List<String>,
    val providerLabel: String,
    val latencyMs: Long,
)

data class ConnectionTestResult(
    val ok: Boolean,
    val message: String,
)

class AiClient(
    private val core: CoreEngine,
) {
    private val json = Json { ignoreUnknownKeys = true }
    private val jsonMediaType = "application/json; charset=utf-8".toMediaType()

    private val httpClient: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(90, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .followRedirects(false)
        .followSslRedirects(false)
        .build()

    suspend fun rewrite(
        req: AiRewriteRequest,
        onStreamChunk: (String) -> Unit,
    ): AiRewriteResult = withContext(Dispatchers.IO) {
        val startedAt = System.currentTimeMillis()
        if (req.text.length > core.maxAiInputChars) {
            throw IOException("Input exceeds the ${core.maxAiInputChars}-character AI limit.")
        }

        val instructionCheck = core.validateInstruction(req.customInstruction)
        if (!instructionCheck.allowed) {
            throw IOException(instructionCheck.error ?: "Custom instruction rejected.")
        }

        val route = req.routeOverride ?: req.settings.effectiveRouteFor(req.pillar)
        if (route == RouteTarget.OFFLINE_ONLY) {
            throw IOException("AI is disabled for this action (Local-Only mode).")
        }

        val modeId = PromptBuilder.modeIdFor(req.pillar, req.rewriteStyle)
        val normalizedPair = core.normalizeLanguagePair(
            req.settings.primaryLanguage,
            req.settings.secondaryLanguage,
        )
        val resolvedLang = if (req.pillar == Pillar.TRANSLATE) {
            core.resolveTranslationTarget(
                req.text,
                req.languageSelection,
                normalizedPair.first,
                normalizedPair.second,
            )
        } else {
            req.languageSelection
        }
        val langMeta = core.supportedLanguages().find { it.code == resolvedLang }
        val safeTerms = core.sanitizeProtectedTerms(req.settings.protectedTerms)

        val (rawOutput, providerLabel) = when (route) {
            RouteTarget.GATEWAY -> callGatewayStream(
                req = req,
                modeId = modeId,
                resolvedLang = resolvedLang,
                pair = normalizedPair,
                safeTerms = safeTerms,
                instruction = instructionCheck.value,
                onStreamChunk = onStreamChunk,
            )
            RouteTarget.DEEPL -> {
                if (req.pillar == Pillar.TRANSLATE && langMeta?.deeplTarget != null) {
                    callDeepL(
                        text = req.text,
                        targetMeta = langMeta,
                        formality = req.formality,
                        protectedTerms = safeTerms,
                        baseUrl = req.settings.deeplBaseUrl,
                        apiKey = req.secrets.deeplKey,
                    )
                } else {
                    throw IOException("DeepL supports Translate mode for DeepL-supported languages.")
                }
            }
            RouteTarget.LOCAL_AI -> {
                val systemPrompt = PromptBuilder.buildSystemPrompt(
                    modeId = modeId,
                    targetLanguageCode = resolvedLang,
                    targetLanguageName = langMeta?.name ?: resolvedLang,
                    formality = req.formality,
                    formalLabel = langMeta?.formalLabel,
                    informalLabel = langMeta?.informalLabel,
                    protectedTerms = safeTerms,
                    explain = req.explain,
                )
                val userPrompt = core.wrapUserText(req.text, instructionCheck.value)
                callOpenAiCompatibleStream(
                    baseUrl = req.settings.localBaseUrl,
                    apiKey = req.secrets.localKey,
                    model = req.settings.localModel.ifBlank { "qwen2.5:7b-instruct" },
                    systemPrompt = systemPrompt,
                    userPrompt = userPrompt,
                    temperature = PromptBuilder.temperatureFor(modeId),
                    providerTag = "Local AI (${req.settings.localModel.ifBlank { "local" }})",
                    includeOllamaKeepAlive = true,
                    onStreamChunk = onStreamChunk,
                )
            }
            RouteTarget.GEMINI -> {
                val systemPrompt = PromptBuilder.buildSystemPrompt(
                    modeId = modeId,
                    targetLanguageCode = resolvedLang,
                    targetLanguageName = langMeta?.name ?: resolvedLang,
                    formality = req.formality,
                    formalLabel = langMeta?.formalLabel,
                    informalLabel = langMeta?.informalLabel,
                    protectedTerms = safeTerms,
                    explain = req.explain,
                )
                val userPrompt = core.wrapUserText(req.text, instructionCheck.value)
                val model = modelForCloud(CloudProvider.GEMINI, req.settings)
                callGeminiStream(
                    apiKey = req.secrets.geminiKey,
                    model = model,
                    systemPrompt = systemPrompt,
                    userPrompt = userPrompt,
                    temperature = PromptBuilder.temperatureFor(modeId),
                    onStreamChunk = onStreamChunk,
                )
            }
            RouteTarget.CLAUDE -> {
                val systemPrompt = PromptBuilder.buildSystemPrompt(
                    modeId = modeId,
                    targetLanguageCode = resolvedLang,
                    targetLanguageName = langMeta?.name ?: resolvedLang,
                    formality = req.formality,
                    formalLabel = langMeta?.formalLabel,
                    informalLabel = langMeta?.informalLabel,
                    protectedTerms = safeTerms,
                    explain = req.explain,
                )
                val userPrompt = core.wrapUserText(req.text, instructionCheck.value)
                val model = modelForCloud(CloudProvider.CLAUDE, req.settings)
                callClaudeStream(
                    apiKey = req.secrets.claudeKey,
                    model = model,
                    systemPrompt = systemPrompt,
                    userPrompt = userPrompt,
                    temperature = PromptBuilder.temperatureFor(modeId),
                    onStreamChunk = onStreamChunk,
                )
            }
            RouteTarget.OPENAI -> {
                val systemPrompt = PromptBuilder.buildSystemPrompt(
                    modeId = modeId,
                    targetLanguageCode = resolvedLang,
                    targetLanguageName = langMeta?.name ?: resolvedLang,
                    formality = req.formality,
                    formalLabel = langMeta?.formalLabel,
                    informalLabel = langMeta?.informalLabel,
                    protectedTerms = safeTerms,
                    explain = req.explain,
                )
                val userPrompt = core.wrapUserText(req.text, instructionCheck.value)
                val model = modelForCloud(CloudProvider.OPENAI, req.settings)
                callOpenAiCompatibleStream(
                    baseUrl = CloudProvider.OPENAI.defaultBaseUrl,
                    apiKey = req.secrets.openaiKey,
                    model = model,
                    systemPrompt = systemPrompt,
                    userPrompt = userPrompt,
                    temperature = PromptBuilder.temperatureFor(modeId),
                    providerTag = "OpenAI ($model)",
                    includeOllamaKeepAlive = false,
                    onStreamChunk = onStreamChunk,
                )
            }
            RouteTarget.MISTRAL -> {
                val systemPrompt = PromptBuilder.buildSystemPrompt(
                    modeId = modeId,
                    targetLanguageCode = resolvedLang,
                    targetLanguageName = langMeta?.name ?: resolvedLang,
                    formality = req.formality,
                    formalLabel = langMeta?.formalLabel,
                    informalLabel = langMeta?.informalLabel,
                    protectedTerms = safeTerms,
                    explain = req.explain,
                )
                val userPrompt = core.wrapUserText(req.text, instructionCheck.value)
                val model = modelForCloud(CloudProvider.MISTRAL, req.settings)
                callOpenAiCompatibleStream(
                    baseUrl = CloudProvider.MISTRAL.defaultBaseUrl,
                    apiKey = req.secrets.mistralKey,
                    model = model,
                    systemPrompt = systemPrompt,
                    userPrompt = userPrompt,
                    temperature = PromptBuilder.temperatureFor(modeId),
                    providerTag = "Mistral ($model)",
                    includeOllamaKeepAlive = false,
                    onStreamChunk = onStreamChunk,
                )
            }
            RouteTarget.DEFAULT, RouteTarget.OFFLINE_ONLY ->
                throw IOException("No AI engine configured.")
        }

        val parsed = PromptBuilder.parseOutput(rawOutput, core)
        if (core.isHijackedOutput(req.text, parsed.text)) {
            throw IOException("Response rejected by safety filter. Please try again.")
        }

        AiRewriteResult(
            text = parsed.text,
            explanation = parsed.explanation,
            providerLabel = providerLabel,
            latencyMs = (System.currentTimeMillis() - startedAt).coerceAtLeast(1L),
        )
    }

    suspend fun testConnection(
        settings: LektorSettings,
        secrets: LektorSecrets,
    ): ConnectionTestResult = withContext(Dispatchers.IO) {
        try {
            when (settings.defaultEngine) {
                DefaultEngine.LOCAL_ONLY -> ConnectionTestResult(true, "Offline engine ready (0 ms)")
                DefaultEngine.GATEWAY -> {
                    val base = validateUrlOrThrow(settings.gatewayUrl).trimEnd('/')
                    val reqBuilder = Request.Builder().url("$base/v1/health").get()
                    if (secrets.gatewayKey.isNotBlank()) {
                        reqBuilder.header("Authorization", "Bearer ${secrets.gatewayKey}")
                    }
                    httpClient.newCall(reqBuilder.build()).execute().use { resp ->
                        if (resp.isSuccessful) {
                            ConnectionTestResult(true, "Connected to Gateway")
                        } else {
                            ConnectionTestResult(false, "Gateway returned HTTP ${resp.code}")
                        }
                    }
                }
                DefaultEngine.LOCAL_AI -> {
                    val base = validateUrlOrThrow(settings.localBaseUrl).trimEnd('/')
                    val reqBuilder = Request.Builder().url("$base/models").get()
                    if (secrets.localKey.isNotBlank()) {
                        reqBuilder.header("Authorization", "Bearer ${secrets.localKey}")
                    }
                    httpClient.newCall(reqBuilder.build()).execute().use { resp ->
                        if (resp.isSuccessful) {
                            ConnectionTestResult(true, "Connected to Local AI")
                        } else {
                            ConnectionTestResult(false, "Local AI returned HTTP ${resp.code}")
                        }
                    }
                }
                DefaultEngine.CLOUD_API -> {
                    val key = secrets.keyForCloud(settings.cloudProvider)
                    if (key.isBlank()) {
                        return@withContext ConnectionTestResult(
                            false,
                            "Enter your ${settings.cloudProvider.displayName} API key first.",
                        )
                    }
                    val req = when (settings.cloudProvider) {
                        CloudProvider.GEMINI -> Request.Builder()
                            .url("${CloudProvider.GEMINI.defaultBaseUrl}/models")
                            .header("x-goog-api-key", key)
                            .get()
                            .build()
                        CloudProvider.CLAUDE -> Request.Builder()
                            .url("${CloudProvider.CLAUDE.defaultBaseUrl}/models")
                            .header("x-api-key", key)
                            .header("anthropic-version", "2023-06-01")
                            .get()
                            .build()
                        CloudProvider.OPENAI -> Request.Builder()
                            .url("${CloudProvider.OPENAI.defaultBaseUrl}/models")
                            .header("Authorization", "Bearer $key")
                            .get()
                            .build()
                        CloudProvider.MISTRAL -> Request.Builder()
                            .url("${CloudProvider.MISTRAL.defaultBaseUrl}/models")
                            .header("Authorization", "Bearer $key")
                            .get()
                            .build()
                    }
                    httpClient.newCall(req).execute().use { resp ->
                        if (resp.isSuccessful) {
                            ConnectionTestResult(true, "Connected to ${settings.cloudProvider.displayName}")
                        } else {
                            ConnectionTestResult(false, "Provider returned HTTP ${resp.code}")
                        }
                    }
                }
            }
        } catch (e: Exception) {
            ConnectionTestResult(false, e.message ?: "Connection failed")
        }
    }

    private fun modelForCloud(provider: CloudProvider, settings: LektorSettings): String =
        if (settings.cloudProvider == provider && settings.cloudModel.isNotBlank()) {
            settings.cloudModel.trim()
        } else {
            provider.defaultModel
        }

    private suspend fun <T> executeCancellable(
        request: Request,
        block: suspend (Response) -> T,
    ): T {
        val call: Call = httpClient.newCall(request)
        val handle = coroutineContext[Job]?.invokeOnCompletion { cause ->
            if (cause != null) call.cancel()
        }
        return try {
            call.execute().use { resp -> block(resp) }
        } finally {
            handle?.dispose()
        }
    }

    private fun validateModelSegment(model: String): String {
        val trimmed = model.trim()
        if (!trimmed.matches(MODEL_SEGMENT_RE)) {
            throw IOException("Invalid model identifier.")
        }
        return trimmed
    }

    private fun validateUrlOrThrow(raw: String): String {
        val check = core.validateEndpointUrl(raw, requireHttpsForPublicHost = true)
        if (!check.valid || check.normalizedUrl.isNullOrBlank()) {
            throw IOException(check.error ?: "Invalid endpoint URL.")
        }
        return check.normalizedUrl
    }

    private suspend fun callGatewayStream(
        req: AiRewriteRequest,
        modeId: String,
        resolvedLang: String,
        pair: Pair<String, String>,
        safeTerms: List<String>,
        instruction: String,
        onStreamChunk: (String) -> Unit,
    ): Pair<String, String> {
        val base = validateUrlOrThrow(req.settings.gatewayUrl).trimEnd('/')
        val payload = buildJsonObject {
            put("text", req.text)
            put("mode", modeId)
            put("language", resolvedLang)
            put("language_pair", buildJsonArray {
                add(JsonPrimitive(pair.first))
                add(JsonPrimitive(pair.second))
            })
            put("formality", req.formality.wireValue)
            put("explain", req.explain)
            if (instruction.isNotBlank()) put("instruction", instruction)
            if (safeTerms.isNotEmpty()) {
                put("protected_terms", buildJsonArray {
                    safeTerms.forEach { add(JsonPrimitive(it)) }
                })
            }
            if (req.settings.gatewayModel.isNotBlank()) {
                put("model", req.settings.gatewayModel.trim())
            }
        }

        val httpReq = Request.Builder()
            .url("$base/v1/rewrite/stream")
            .post(payload.toString().toRequestBody(jsonMediaType))
            .header("Accept", "text/event-stream")
            .apply {
                if (req.secrets.gatewayKey.isNotBlank()) {
                    header("Authorization", "Bearer ${req.secrets.gatewayKey}")
                }
            }
            .build()

        var label = "Self-Hosted"
        val accumulated = StringBuilder()
        return executeCancellable(httpReq) { resp ->
            if (!resp.isSuccessful) {
                throw IOException("Gateway error (HTTP ${resp.code}).")
            }
            val source = resp.body?.source() ?: throw IOException("Empty Gateway response.")
            while (!source.exhausted()) {
                coroutineContext.ensureActive()
                val line = source.readUtf8Line() ?: break
                if (!line.startsWith("data:")) continue
                val data = line.removePrefix("data:").trim()
                if (data.isEmpty() || data == "[DONE]") continue
                val obj = runCatching { json.parseToJsonElement(data).jsonObject }.getOrNull() ?: continue
                (obj["error"] as? JsonPrimitive)?.contentOrNull?.let { throw IOException(it) }
                val delta = (obj["delta"] as? JsonPrimitive)?.contentOrNull
                    ?: (obj["token"] as? JsonPrimitive)?.contentOrNull
                if (!delta.isNullOrEmpty()) {
                    appendBounded(accumulated, delta)
                    onStreamChunk(PromptBuilder.visibleStreamingBody(accumulated.toString()))
                }
                val doneText = (obj["rewritten_text"] as? JsonPrimitive)?.contentOrNull
                if (doneText != null) {
                    val prov = (obj["provider"] as? JsonPrimitive)?.contentOrNull
                    val model = (obj["model"] as? JsonPrimitive)?.contentOrNull
                    if (!model.isNullOrBlank()) {
                        label = "Self-Hosted ($model)"
                    } else if (!prov.isNullOrBlank()) {
                        label = "Self-Hosted ($prov)"
                    }
                    val explanations = obj["explanation"]?.jsonArray?.mapNotNull {
                        (it as? JsonPrimitive)?.contentOrNull
                    }.orEmpty()
                    val combined = if (explanations.isNotEmpty()) {
                        "$doneText\n${PromptBuilder.EXPLAIN_MARKER}\n" +
                            explanations.joinToString("\n") { "- $it" }
                    } else {
                        doneText
                    }
                    return@executeCancellable combined to label
                }
            }
            accumulated.toString() to label
        }
    }

    private suspend fun callOpenAiCompatibleStream(
        baseUrl: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userPrompt: String,
        temperature: Double,
        providerTag: String,
        includeOllamaKeepAlive: Boolean,
        onStreamChunk: (String) -> Unit,
    ): Pair<String, String> {
        val base = validateUrlOrThrow(baseUrl).trimEnd('/')
        val payload = buildJsonObject {
            put("model", model)
            put("temperature", temperature)
            put("stream", true)
            if (includeOllamaKeepAlive) put("keep_alive", "15m")
            put("messages", buildJsonArray {
                add(buildJsonObject {
                    put("role", "system")
                    put("content", systemPrompt)
                })
                add(buildJsonObject {
                    put("role", "user")
                    put("content", userPrompt)
                })
            })
        }

        val httpReq = Request.Builder()
            .url("$base/chat/completions")
            .post(payload.toString().toRequestBody(jsonMediaType))
            .header("Accept", "text/event-stream")
            .apply {
                if (apiKey.isNotBlank()) header("Authorization", "Bearer $apiKey")
            }
            .build()

        val accumulated = StringBuilder()
        executeCancellable(httpReq) { resp ->
            if (!resp.isSuccessful) {
                throw IOException("$providerTag returned HTTP ${resp.code}.")
            }
            val source = resp.body?.source() ?: throw IOException("Empty response from $providerTag.")
            while (!source.exhausted()) {
                coroutineContext.ensureActive()
                val line = source.readUtf8Line() ?: break
                if (!line.startsWith("data:")) continue
                val data = line.removePrefix("data:").trim()
                if (data.isEmpty() || data == "[DONE]") continue
                val obj = runCatching { json.parseToJsonElement(data).jsonObject }.getOrNull() ?: continue
                val delta = obj["choices"]?.jsonArray?.firstOrNull()?.jsonObject
                    ?.get("delta")?.jsonObject
                    ?.get("content")?.let { (it as? JsonPrimitive)?.contentOrNull }
                if (!delta.isNullOrEmpty()) {
                    appendBounded(accumulated, delta)
                    onStreamChunk(PromptBuilder.visibleStreamingBody(accumulated.toString()))
                }
            }
        }
        return accumulated.toString() to providerTag
    }

    private suspend fun callGeminiStream(
        apiKey: String,
        model: String,
        systemPrompt: String,
        userPrompt: String,
        temperature: Double,
        onStreamChunk: (String) -> Unit,
    ): Pair<String, String> {
        if (apiKey.isBlank()) throw IOException("Add your Google Gemini API key in Settings.")
        val safeModel = validateModelSegment(model)
        val url = "${CloudProvider.GEMINI.defaultBaseUrl}/models/$safeModel:streamGenerateContent?alt=sse"
        val payload = buildJsonObject {
            put("systemInstruction", buildJsonObject {
                put("parts", buildJsonArray {
                    add(buildJsonObject { put("text", systemPrompt) })
                })
            })
            put("contents", buildJsonArray {
                add(buildJsonObject {
                    put("role", "user")
                    put("parts", buildJsonArray {
                        add(buildJsonObject { put("text", userPrompt) })
                    })
                })
            })
            put("generationConfig", buildJsonObject {
                put("temperature", temperature)
            })
        }

        val httpReq = Request.Builder()
            .url(url)
            .header("x-goog-api-key", apiKey)
            .header("Accept", "text/event-stream")
            .post(payload.toString().toRequestBody(jsonMediaType))
            .build()

        val accumulated = StringBuilder()
        executeCancellable(httpReq) { resp ->
            if (!resp.isSuccessful) {
                throw IOException("Gemini returned HTTP ${resp.code}.")
            }
            val source = resp.body?.source() ?: throw IOException("Empty Gemini response.")
            while (!source.exhausted()) {
                coroutineContext.ensureActive()
                val line = source.readUtf8Line() ?: break
                if (!line.startsWith("data:")) continue
                val data = line.removePrefix("data:").trim()
                if (data.isEmpty()) continue
                val obj = runCatching { json.parseToJsonElement(data).jsonObject }.getOrNull() ?: continue
                val parts = obj["candidates"]?.jsonArray?.firstOrNull()?.jsonObject
                    ?.get("content")?.jsonObject
                    ?.get("parts")?.jsonArray
                parts?.forEach { part ->
                    val chunk = (part.jsonObject["text"] as? JsonPrimitive)?.contentOrNull
                    if (!chunk.isNullOrEmpty()) {
                        appendBounded(accumulated, chunk)
                        onStreamChunk(PromptBuilder.visibleStreamingBody(accumulated.toString()))
                    }
                }
            }
        }
        return accumulated.toString() to "Gemini ($safeModel)"
    }

    private suspend fun callClaudeStream(
        apiKey: String,
        model: String,
        systemPrompt: String,
        userPrompt: String,
        temperature: Double,
        onStreamChunk: (String) -> Unit,
    ): Pair<String, String> {
        if (apiKey.isBlank()) throw IOException("Add your Anthropic Claude API key in Settings.")
        val payload = buildJsonObject {
            put("model", model)
            put("max_tokens", 4096)
            put("temperature", temperature)
            put("stream", true)
            put("system", systemPrompt)
            put("messages", buildJsonArray {
                add(buildJsonObject {
                    put("role", "user")
                    put("content", userPrompt)
                })
            })
        }

        val httpReq = Request.Builder()
            .url("${CloudProvider.CLAUDE.defaultBaseUrl}/messages")
            .header("x-api-key", apiKey)
            .header("anthropic-version", "2023-06-01")
            .header("Accept", "text/event-stream")
            .post(payload.toString().toRequestBody(jsonMediaType))
            .build()

        val accumulated = StringBuilder()
        executeCancellable(httpReq) { resp ->
            if (!resp.isSuccessful) {
                throw IOException("Claude returned HTTP ${resp.code}.")
            }
            val source = resp.body?.source() ?: throw IOException("Empty Claude response.")
            while (!source.exhausted()) {
                coroutineContext.ensureActive()
                val line = source.readUtf8Line() ?: break
                if (!line.startsWith("data:")) continue
                val data = line.removePrefix("data:").trim()
                if (data.isEmpty()) continue
                val obj = runCatching { json.parseToJsonElement(data).jsonObject }.getOrNull() ?: continue
                val delta = (obj["delta"]?.jsonObject?.get("text") as? JsonPrimitive)?.contentOrNull
                if (!delta.isNullOrEmpty()) {
                    appendBounded(accumulated, delta)
                    onStreamChunk(PromptBuilder.visibleStreamingBody(accumulated.toString()))
                }
            }
        }
        return accumulated.toString() to "Claude ($model)"
    }

    private suspend fun callDeepL(
        text: String,
        targetMeta: SupportedLanguage,
        formality: FormalityPreference,
        protectedTerms: List<String>,
        baseUrl: String,
        apiKey: String,
    ): Pair<String, String> {
        if (apiKey.isBlank()) throw IOException("Add your DeepL API key in Settings.")
        val base = validateUrlOrThrow(baseUrl).trimEnd('/')
        val deeplTarget = targetMeta.deeplTarget ?: throw IOException("Language not supported by DeepL.")

        val (preparedText, useXml) = wrapDeepLProtectedTerms(text, protectedTerms)

        val payload = buildJsonObject {
            put("text", buildJsonArray { add(JsonPrimitive(preparedText)) })
            put("target_lang", deeplTarget)
            if (targetMeta.deeplSupportsFormality && formality != FormalityPreference.AUTO) {
                put(
                    "formality",
                    if (formality == FormalityPreference.FORMAL) "prefer_more" else "prefer_less",
                )
            }
            if (useXml) {
                put("tag_handling", "xml")
                put("ignore_tags", buildJsonArray { add(JsonPrimitive("keep")) })
            }
        }

        val httpReq = Request.Builder()
            .url("$base/translate")
            .header("Authorization", "DeepL-Auth-Key $apiKey")
            .post(payload.toString().toRequestBody(jsonMediaType))
            .build()

        return executeCancellable(httpReq) { resp ->
            if (!resp.isSuccessful) {
                throw IOException("DeepL returned HTTP ${resp.code}.")
            }
            val body = resp.body?.string().orEmpty()
            val obj = json.parseToJsonElement(body).jsonObject
            var translated = (
                obj["translations"]?.jsonArray?.firstOrNull()?.jsonObject
                    ?.get("text") as? JsonPrimitive
                )?.contentOrNull
                ?: throw IOException("Empty DeepL translation.")
            if (useXml) {
                translated = unwrapDeepLProtectedTerms(translated)
            }
            translated to "DeepL API"
        }
    }

    private fun appendBounded(sb: StringBuilder, chunk: String) {
        if (sb.length >= MAX_STREAM_CHARS) {
            throw IOException("AI response exceeded maximum stream size.")
        }
        val remaining = MAX_STREAM_CHARS - sb.length
        sb.append(if (chunk.length <= remaining) chunk else chunk.substring(0, remaining))
    }

    companion object {
        private const val MAX_STREAM_CHARS = 262_144
        private val MODEL_SEGMENT_RE = Regex("^[A-Za-z0-9._-]{1,128}$")

        /**
         * Single-pass longest-first XML `<keep>` wrapper for DeepL Protected Terms.
         * Never nests tags, never mutates `"keep"` inside tags, and skips XML mode when zero terms match.
         */
        internal fun wrapDeepLProtectedTerms(text: String, terms: List<String>): Pair<String, Boolean> {
            val cleaned = terms.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
            if (cleaned.isEmpty()) return text to false
            val pattern = cleaned
                .sortedByDescending { it.length }
                .joinToString("|") { term ->
                    val esc = Regex.escape(term)
                    val startsWord = term.first().isLetterOrDigit()
                    val endsWord = term.last().isLetterOrDigit()
                    buildString {
                        if (startsWord) append("\\b")
                        append(esc)
                        if (endsWord) append("\\b")
                    }
                }
            val regex = Regex(pattern)
            if (!regex.containsMatchIn(text)) return text to false

            val out = StringBuilder(text.length + 32)
            var last = 0
            for (m in regex.findAll(text)) {
                if (m.range.first > last) {
                    out.append(escapeXml(text.substring(last, m.range.first)))
                }
                out.append("<keep>").append(escapeXml(m.value)).append("</keep>")
                last = m.range.last + 1
            }
            if (last < text.length) {
                out.append(escapeXml(text.substring(last)))
            }
            return out.toString() to true
        }

        internal fun unwrapDeepLProtectedTerms(text: String): String = text
            .replace("<keep>", "")
            .replace("</keep>", "")
            .replace("&quot;", "\"")
            .replace("&apos;", "'")
            .replace("&gt;", ">")
            .replace("&lt;", "<")
            .replace("&amp;", "&")

        private fun escapeXml(s: String): String = s
            .replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
    }
}
