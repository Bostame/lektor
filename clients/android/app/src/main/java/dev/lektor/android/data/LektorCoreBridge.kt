package dev.lektor.android.data

import dev.lektor.core.FfiDiffOp
import dev.lektor.core.FfiHintKind
import dev.lektor.core.applyLocalAutoFixes
import dev.lektor.core.applySingleHint
import dev.lektor.core.checkCustomInstruction
import dev.lektor.core.checkEndpointUrl
import dev.lektor.core.checkLocalText
import dev.lektor.core.cleanAiOutput
import dev.lektor.core.cleanProtectedTerms
import dev.lektor.core.computeTextDiff
import dev.lektor.core.coreLimits
import dev.lektor.core.detectHijackedOutput
import dev.lektor.core.frameUserText
import dev.lektor.core.getSupportedLanguages
import dev.lektor.core.isLikelyGerman
import dev.lektor.core.normalizePair
import dev.lektor.core.resolveTargetLanguage

enum class LocalHintKind { SPELLING, GRAMMAR, FORMATTING }

data class LocalHintItem(
    val id: String,
    val startUtf8: Int,
    val endUtf8: Int,
    val startUtf16: Int,
    val endUtf16: Int,
    val original: String,
    val suggestion: String,
    val kind: LocalHintKind,
    val reason: String,
    val isAutoFixable: Boolean,
)

enum class WordDiffOp { EQUAL, DELETE, INSERT }

data class WordDiffSegment(
    val op: WordDiffOp,
    val text: String,
)

data class SupportedLanguage(
    val code: String,
    val name: String,
    val nativeName: String,
    val deeplTarget: String?,
    val deeplSupportsFormality: Boolean,
    val supportsLanguageTool: Boolean,
    val supportsHarper: Boolean,
    val formalLabel: String?,
    val informalLabel: String?,
)

data class InstructionCheck(
    val allowed: Boolean,
    val value: String,
    val error: String?,
)

data class EndpointValidation(
    val valid: Boolean,
    val normalizedUrl: String?,
    val error: String?,
)

interface CoreEngine {
    val maxAiInputChars: Int
    val maxLiveScanChars: Int
    val maxProtectedTerms: Int

    fun checkLocal(text: String, languageCode: String, protectedTerms: List<String>): List<LocalHintItem>
    fun applyAllAutoFixes(text: String, languageCode: String, protectedTerms: List<String>): String
    fun applyHint(text: String, startUtf8: Int, endUtf8: Int, suggestion: String): String
    fun diffWords(original: String, rewritten: String): List<WordDiffSegment>
    fun supportedLanguages(): List<SupportedLanguage>
    fun normalizeLanguagePair(primary: String, secondary: String): Pair<String, String>
    fun resolveTranslationTarget(text: String, requested: String, primary: String, secondary: String): String
    fun looksLikelyGerman(text: String): Boolean
    fun validateInstruction(raw: String): InstructionCheck
    fun sanitizeProtectedTerms(terms: List<String>): List<String>
    fun wrapUserText(text: String, instruction: String): String
    fun stripChatPreamble(raw: String): String
    fun isHijackedOutput(original: String, output: String): Boolean
    fun validateEndpointUrl(raw: String, requireHttpsForPublicHost: Boolean = true): EndpointValidation
}

/**
 * Production UniFFI-backed [CoreEngine] delegating directly to the Rust `lektor-core` library
 * (`0 ms` EN/DE rules + embedded `harper-core` + bounded 250k-cell WordDiff + OWASP LLM01 guards).
 */
object NativeCoreEngine : CoreEngine {
    private val limits by lazy { coreLimits() }
    private val cachedLanguages by lazy {
        getSupportedLanguages().map {
            SupportedLanguage(
                code = it.code,
                name = it.name,
                nativeName = it.nativeName,
                deeplTarget = it.deeplTarget,
                deeplSupportsFormality = it.deeplSupportsFormality,
                supportsLanguageTool = it.supportsLanguagetool,
                supportsHarper = it.supportsHarper,
                formalLabel = it.formalLabel,
                informalLabel = it.informalLabel,
            )
        }
    }

    override val maxAiInputChars: Int get() = limits.maxAiInputChars.toInt()
    override val maxLiveScanChars: Int get() = limits.maxLiveScanChars.toInt()
    override val maxProtectedTerms: Int get() = limits.maxProtectedTerms.toInt()

    override fun checkLocal(
        text: String,
        languageCode: String,
        protectedTerms: List<String>,
    ): List<LocalHintItem> = checkLocalText(text, languageCode, protectedTerms).map {
        LocalHintItem(
            id = it.id,
            startUtf8 = it.startUtf8.toInt(),
            endUtf8 = it.endUtf8.toInt(),
            startUtf16 = it.startUtf16.toInt(),
            endUtf16 = it.endUtf16.toInt(),
            original = it.original,
            suggestion = it.suggestion,
            kind = when (it.kind) {
                FfiHintKind.SPELLING -> LocalHintKind.SPELLING
                FfiHintKind.GRAMMAR -> LocalHintKind.GRAMMAR
                FfiHintKind.FORMATTING -> LocalHintKind.FORMATTING
            },
            reason = it.reason,
            isAutoFixable = it.isAutoFixable,
        )
    }

    override fun applyAllAutoFixes(
        text: String,
        languageCode: String,
        protectedTerms: List<String>,
    ): String = applyLocalAutoFixes(text, languageCode, protectedTerms)

    override fun applyHint(
        text: String,
        startUtf8: Int,
        endUtf8: Int,
        suggestion: String,
    ): String = applySingleHint(text, startUtf8.toUInt(), endUtf8.toUInt(), suggestion)

    override fun diffWords(original: String, rewritten: String): List<WordDiffSegment> =
        computeTextDiff(original, rewritten).map {
            WordDiffSegment(
                op = when (it.op) {
                    FfiDiffOp.EQUAL -> WordDiffOp.EQUAL
                    FfiDiffOp.DELETE -> WordDiffOp.DELETE
                    FfiDiffOp.INSERT -> WordDiffOp.INSERT
                },
                text = it.text,
            )
        }

    override fun supportedLanguages(): List<SupportedLanguage> = cachedLanguages

    override fun normalizeLanguagePair(primary: String, secondary: String): Pair<String, String> {
        val pair = normalizePair(primary, secondary)
        return if (pair.size >= 2) pair[0] to pair[1] else "en" to "de"
    }

    override fun resolveTranslationTarget(
        text: String,
        requested: String,
        primary: String,
        secondary: String,
    ): String = resolveTargetLanguage(text, requested, primary, secondary)

    override fun looksLikelyGerman(text: String): Boolean = isLikelyGerman(text)

    override fun validateInstruction(raw: String): InstructionCheck {
        val res = checkCustomInstruction(raw)
        return InstructionCheck(res.allowed, res.value, res.error)
    }

    override fun sanitizeProtectedTerms(terms: List<String>): List<String> =
        cleanProtectedTerms(terms)

    override fun wrapUserText(text: String, instruction: String): String =
        frameUserText(text, instruction)

    override fun stripChatPreamble(raw: String): String = cleanAiOutput(raw)

    override fun isHijackedOutput(original: String, output: String): Boolean =
        detectHijackedOutput(original, output)

    override fun validateEndpointUrl(
        raw: String,
        requireHttpsForPublicHost: Boolean,
    ): EndpointValidation {
        val res = checkEndpointUrl(raw, requireHttpsForPublicHost)
        return EndpointValidation(res.valid, res.normalizedUrl, res.error)
    }
}
