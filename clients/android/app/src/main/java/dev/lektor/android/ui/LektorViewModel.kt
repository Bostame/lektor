package dev.lektor.android.ui

import android.app.Application
import androidx.appcompat.app.AppCompatDelegate
import androidx.core.os.LocaleListCompat
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import dev.lektor.android.data.AiClient
import dev.lektor.android.data.AiRewriteRequest
import dev.lektor.android.data.ConnectionTestResult
import dev.lektor.android.data.CoreEngine
import dev.lektor.android.data.DefaultEngine
import dev.lektor.android.data.FormalityPreference
import dev.lektor.android.data.LektorSecrets
import dev.lektor.android.data.LektorSettings
import dev.lektor.android.data.LocalHintItem
import dev.lektor.android.data.NativeCoreEngine
import dev.lektor.android.data.Pillar
import dev.lektor.android.data.RewriteStyle
import dev.lektor.android.data.RouteTarget
import dev.lektor.android.data.SettingsRepository
import dev.lektor.android.data.SupportedLanguage
import dev.lektor.android.data.UiLanguagePreference
import dev.lektor.android.data.WordDiffSegment
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class HudUiState(
    val inputText: String = "",
    val pillar: Pillar = Pillar.FIX,
    val rewriteStyle: RewriteStyle = RewriteStyle.REPHRASE,
    val languageSelection: String = "auto",
    val formality: FormalityPreference = FormalityPreference.AUTO,
    val customInstruction: String = "",
    val explain: Boolean = false,
    val hints: List<LocalHintItem> = emptyList(),
    val resultText: String = "",
    val diffSegments: List<WordDiffSegment> = emptyList(),
    val showDiff: Boolean = true,
    val explanation: List<String> = emptyList(),
    val providerBadge: String = "",
    val isStreaming: Boolean = false,
    val errorMessage: String? = null,
    val undoStack: List<String> = emptyList(),
    val showSettings: Boolean = false,
    val settings: LektorSettings = LektorSettings(),
    val secrets: LektorSecrets = LektorSecrets(),
    val supportedLanguages: List<SupportedLanguage> = emptyList(),
    val testResult: ConnectionTestResult? = null,
    val isTestingConnection: Boolean = false,
)

class LektorViewModel(application: Application) : AndroidViewModel(application) {
    private val core: CoreEngine = NativeCoreEngine
    private val repo = SettingsRepository(application)
    private val aiClient = AiClient(core)

    private val _state = MutableStateFlow(HudUiState())
    val state: StateFlow<HudUiState> = _state.asStateFlow()

    private var scanJob: Job? = null
    private var aiJob: Job? = null

    init {
        val loadedSettings = repo.loadSettings()
        val loadedSecrets = repo.loadSecrets()
        val langs = runCatching { core.supportedLanguages() }.getOrDefault(emptyList())
        _state.update {
            it.copy(
                settings = loadedSettings,
                secrets = loadedSecrets,
                supportedLanguages = langs,
                languageSelection = if (loadedSettings.rememberToneAndLanguage) {
                    loadedSettings.lastLanguageSelection
                } else {
                    "auto"
                },
                formality = if (loadedSettings.rememberToneAndLanguage) {
                    loadedSettings.lastFormality
                } else {
                    FormalityPreference.AUTO
                },
                rewriteStyle = if (loadedSettings.rememberToneAndLanguage) {
                    loadedSettings.lastRewriteStyle
                } else {
                    RewriteStyle.REPHRASE
                },
            )
        }
    }

    fun setInitialText(text: String) {
        if (text.isBlank()) return
        onInputChanged(text)
    }

    fun onInputChanged(newText: String) {
        _state.update { it.copy(inputText = newText, errorMessage = null) }
        scheduleLocalScan()
    }

    fun onPillarSelected(pillar: Pillar) {
        _state.update { it.copy(pillar = pillar, errorMessage = null) }
        if (pillar == Pillar.FIX) scheduleLocalScan()
    }

    fun onRewriteStyleSelected(style: RewriteStyle) {
        _state.update { it.copy(rewriteStyle = style, errorMessage = null) }
        persistWritingMemory()
    }

    fun onLanguageSelected(code: String) {
        _state.update { it.copy(languageSelection = code, errorMessage = null) }
        persistWritingMemory()
        scheduleLocalScan()
    }

    fun onFormalitySelected(formality: FormalityPreference) {
        _state.update { it.copy(formality = formality, errorMessage = null) }
        persistWritingMemory()
    }

    fun onCustomInstructionChanged(instruction: String) {
        _state.update { it.copy(customInstruction = instruction, errorMessage = null) }
    }

    fun onToggleExplain() {
        _state.update { it.copy(explain = !it.explain) }
    }

    fun onToggleShowDiff(showDiff: Boolean) {
        _state.update { it.copy(showDiff = showDiff) }
    }

    fun dismissResult() {
        aiJob?.cancel()
        _state.update {
            it.copy(
                resultText = "",
                diffSegments = emptyList(),
                explanation = emptyList(),
                providerBadge = "",
                isStreaming = false,
                errorMessage = null,
            )
        }
    }

    fun clearInput() {
        aiJob?.cancel()
        _state.update {
            it.copy(
                inputText = "",
                hints = emptyList(),
                resultText = "",
                diffSegments = emptyList(),
                explanation = emptyList(),
                providerBadge = "",
                isStreaming = false,
                errorMessage = null,
            )
        }
    }

    fun applySingleHint(hint: LocalHintItem) {
        val current = _state.value.inputText
        val updated = core.applyHint(current, hint.startUtf8, hint.endUtf8, hint.suggestion)
        if (updated != current) {
            pushUndo(current)
            onInputChanged(updated)
        }
    }

    fun applyAllLocalFixes() {
        val s = _state.value
        val updated = core.applyAllAutoFixes(
            s.inputText,
            s.languageSelection,
            s.settings.protectedTerms,
        )
        if (updated != s.inputText) {
            pushUndo(s.inputText)
            onInputChanged(updated)
        }
    }

    fun useResultAsInput() {
        val s = _state.value
        if (s.resultText.isBlank()) return
        pushUndo(s.inputText)
        _state.update {
            it.copy(
                inputText = s.resultText,
                resultText = "",
                diffSegments = emptyList(),
                explanation = emptyList(),
                providerBadge = "",
            )
        }
        scheduleLocalScan()
    }

    fun undo() {
        val stack = _state.value.undoStack
        if (stack.isEmpty()) return
        val prev = stack.last()
        _state.update { it.copy(undoStack = stack.dropLast(1)) }
        onInputChanged(prev)
    }

    fun runAi() {
        val s = _state.value
        if (s.isStreaming) {
            aiJob?.cancel()
            _state.update { it.copy(isStreaming = false) }
            return
        }
        val text = s.inputText.trim()
        if (text.isEmpty()) return

        if (s.settings.effectiveRouteFor(s.pillar) == RouteTarget.OFFLINE_ONLY) {
            _state.update {
                it.copy(errorMessage = "AI is not configured yet. Open Settings → Engines to choose Local AI, a Cloud API key, or a Self-Hosted Gateway.")
            }
            return
        }

        aiJob?.cancel()
        aiJob = viewModelScope.launch {
            _state.update {
                it.copy(
                    isStreaming = true,
                    resultText = "",
                    diffSegments = emptyList(),
                    explanation = emptyList(),
                    providerBadge = "",
                    errorMessage = null,
                )
            }
            try {
                val res = aiClient.rewrite(
                    req = AiRewriteRequest(
                        text = text,
                        pillar = s.pillar,
                        rewriteStyle = s.rewriteStyle,
                        languageSelection = s.languageSelection,
                        formality = s.formality,
                        customInstruction = s.customInstruction,
                        explain = s.explain,
                        settings = s.settings,
                        secrets = s.secrets,
                    ),
                    onStreamChunk = { partial ->
                        _state.update { it.copy(resultText = partial) }
                    },
                )
                val diff = withContext(Dispatchers.Default) {
                    core.diffWords(text, res.text)
                }
                val sec = String.format(java.util.Locale.US, "%.1f s", res.latencyMs / 1000.0)
                _state.update {
                    it.copy(
                        isStreaming = false,
                        resultText = res.text,
                        diffSegments = diff,
                        explanation = res.explanation,
                        providerBadge = "${res.providerLabel} · $sec",
                        errorMessage = null,
                    )
                }
            } catch (_: CancellationException) {
                _state.update { it.copy(isStreaming = false) }
            } catch (e: Exception) {
                _state.update {
                    it.copy(
                        isStreaming = false,
                        errorMessage = e.message ?: "Request failed.",
                    )
                }
            }
        }
    }

    fun openSettings() {
        _state.update { it.copy(showSettings = true, testResult = null) }
    }

    fun closeSettings() {
        _state.update { it.copy(showSettings = false, testResult = null) }
    }

    fun testConnection(draftSettings: LektorSettings, draftSecrets: LektorSecrets) {
        viewModelScope.launch {
            _state.update { it.copy(isTestingConnection = true, testResult = null) }
            val result = aiClient.testConnection(draftSettings, draftSecrets)
            _state.update { it.copy(isTestingConnection = false, testResult = result) }
        }
    }

    /**
     * Validates and saves Settings + encrypted Secrets. Returns `null` on success, or a
     * validation error message (so SettingsScreen auto-focuses Tab 0 `Engines`).
     */
    fun saveSettings(draftSettings: LektorSettings, draftSecrets: LektorSecrets): String? {
        when (draftSettings.defaultEngine) {
            DefaultEngine.GATEWAY -> {
                val check = core.validateEndpointUrl(draftSettings.gatewayUrl, true)
                if (!check.valid) return check.error ?: "Invalid Gateway URL."
            }
            DefaultEngine.LOCAL_AI -> {
                val check = core.validateEndpointUrl(draftSettings.localBaseUrl, true)
                if (!check.valid) return check.error ?: "Invalid Local AI URL."
            }
            DefaultEngine.CLOUD_API -> {
                if (draftSecrets.keyForCloud(draftSettings.cloudProvider).isBlank()) {
                    return "Enter your ${draftSettings.cloudProvider.displayName} API key."
                }
            }
            DefaultEngine.LOCAL_ONLY -> Unit
        }

        if (draftSettings.routeTranslate == RouteTarget.DEEPL && draftSecrets.deeplKey.isBlank()) {
            return "Enter your DeepL API key for DeepL translation routing."
        }

        val normalizedPair = core.normalizeLanguagePair(
            draftSettings.primaryLanguage,
            draftSettings.secondaryLanguage,
        )
        val cleanTerms = core.sanitizeProtectedTerms(draftSettings.protectedTerms)
        val validSlots = setOf("auto", normalizedPair.first, normalizedPair.second)
        val reconciledLang = if (_state.value.languageSelection in validSlots) {
            _state.value.languageSelection
        } else {
            "auto"
        }
        val finalSettings = draftSettings.copy(
            primaryLanguage = normalizedPair.first,
            secondaryLanguage = normalizedPair.second,
            protectedTerms = cleanTerms,
            lastLanguageSelection = reconciledLang,
        )

        repo.saveSettings(finalSettings)
        repo.saveSecrets(draftSecrets)
        applyUiLanguage(finalSettings.uiLanguage)

        _state.update {
            it.copy(
                settings = finalSettings,
                secrets = draftSecrets,
                languageSelection = reconciledLang,
                showSettings = false,
                testResult = null,
            )
        }
        scheduleLocalScan()
        return null
    }

    private fun applyUiLanguage(pref: UiLanguagePreference) {
        val locales = if (pref == UiLanguagePreference.AUTO) {
            LocaleListCompat.getEmptyLocaleList()
        } else {
            LocaleListCompat.forLanguageTags(pref.tag)
        }
        AppCompatDelegate.setApplicationLocales(locales)
    }

    private fun pushUndo(snapshot: String) {
        _state.update {
            val next = (it.undoStack + snapshot).takeLast(MAX_UNDO_DEPTH)
            it.copy(undoStack = next)
        }
    }

    private fun persistWritingMemory() {
        val s = _state.value
        if (!s.settings.rememberToneAndLanguage) return
        val updated = s.settings.copy(
            lastLanguageSelection = s.languageSelection,
            lastFormality = s.formality,
            lastRewriteStyle = s.rewriteStyle,
        )
        repo.saveSettings(updated)
        _state.update { it.copy(settings = updated) }
    }

    private fun scheduleLocalScan() {
        scanJob?.cancel()
        scanJob = viewModelScope.launch {
            delay(85L)
            val s = _state.value
            val found = withContext(Dispatchers.Default) {
                runCatching {
                    core.checkLocal(s.inputText, s.languageSelection, s.settings.protectedTerms)
                }.getOrDefault(emptyList())
            }
            _state.update { it.copy(hints = found) }
        }
    }

    fun maxAiInputChars(): Int = runCatching { core.maxAiInputChars }.getOrDefault(8_000)

    companion object {
        private const val MAX_UNDO_DEPTH = 5
    }
}
