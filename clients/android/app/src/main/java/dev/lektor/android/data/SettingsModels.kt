package dev.lektor.android.data

import kotlinx.serialization.Serializable

enum class Pillar { FIX, REWRITE, TRANSLATE }

enum class RewriteStyle(val modeId: String) {
    REPHRASE("rephrase"),
    CLARITY("improve_clarity"),
    CONCISE("concise"),
    FORMAL("professional"),
    CASUAL("casual"),
    ACADEMIC("academic"),
}

enum class FormalityPreference(val wireValue: String) {
    AUTO("auto"),
    FORMAL("formal"),
    INFORMAL("informal"),
}

enum class DefaultEngine {
    LOCAL_ONLY,
    LOCAL_AI,
    CLOUD_API,
    GATEWAY,
}

enum class CloudProvider(
    val id: String,
    val displayName: String,
    val defaultModel: String,
    val defaultBaseUrl: String,
) {
    GEMINI(
        id = "gemini",
        displayName = "Google Gemini",
        defaultModel = "gemini-2.5-flash",
        defaultBaseUrl = "https://generativelanguage.googleapis.com/v1beta",
    ),
    CLAUDE(
        id = "claude",
        displayName = "Anthropic Claude",
        defaultModel = "claude-3-5-haiku-latest",
        defaultBaseUrl = "https://api.anthropic.com/v1",
    ),
    OPENAI(
        id = "openai",
        displayName = "OpenAI",
        defaultModel = "gpt-4o-mini",
        defaultBaseUrl = "https://api.openai.com/v1",
    ),
    MISTRAL(
        id = "mistral",
        displayName = "Mistral AI",
        defaultModel = "mistral-small-latest",
        defaultBaseUrl = "https://api.mistral.ai/v1",
    ),
}

enum class RouteTarget {
    DEFAULT,
    OFFLINE_ONLY,
    LOCAL_AI,
    GEMINI,
    CLAUDE,
    OPENAI,
    MISTRAL,
    DEEPL,
    GATEWAY,
}

enum class ThemePreference { AUTO, DARK, LIGHT }

enum class UiLanguagePreference(val tag: String) {
    AUTO(""),
    ENGLISH("en"),
    GERMAN("de"),
}

@Serializable
data class LektorSettings(
    val defaultEngine: DefaultEngine = DefaultEngine.LOCAL_ONLY,
    val gatewayUrl: String = "",
    val gatewayModel: String = "",
    val localBaseUrl: String = "http://127.0.0.1:11434/v1",
    val localModel: String = "qwen2.5:7b-instruct",
    val cloudProvider: CloudProvider = CloudProvider.GEMINI,
    val cloudModel: String = CloudProvider.GEMINI.defaultModel,
    val deeplBaseUrl: String = "https://api-free.deepl.com/v2",
    val routeFix: RouteTarget = RouteTarget.DEFAULT,
    val routeRewrite: RouteTarget = RouteTarget.DEFAULT,
    val routeTranslate: RouteTarget = RouteTarget.DEFAULT,
    val primaryLanguage: String = "en",
    val secondaryLanguage: String = "de",
    val protectedTerms: List<String> = emptyList(),
    val rememberToneAndLanguage: Boolean = true,
    val lastLanguageSelection: String = "auto",
    val lastFormality: FormalityPreference = FormalityPreference.AUTO,
    val lastRewriteStyle: RewriteStyle = RewriteStyle.REPHRASE,
    val theme: ThemePreference = ThemePreference.AUTO,
    val uiLanguage: UiLanguagePreference = UiLanguagePreference.AUTO,
) {
    fun hasCustomRouting(): Boolean =
        routeFix != RouteTarget.DEFAULT ||
            routeRewrite != RouteTarget.DEFAULT ||
            routeTranslate != RouteTarget.DEFAULT

    fun effectiveRouteFor(pillar: Pillar): RouteTarget {
        val override = when (pillar) {
            Pillar.FIX -> routeFix
            Pillar.REWRITE -> routeRewrite
            Pillar.TRANSLATE -> routeTranslate
        }
        if (override != RouteTarget.DEFAULT) return override
        return when (defaultEngine) {
            DefaultEngine.LOCAL_ONLY -> RouteTarget.OFFLINE_ONLY
            DefaultEngine.LOCAL_AI -> RouteTarget.LOCAL_AI
            DefaultEngine.GATEWAY -> RouteTarget.GATEWAY
            DefaultEngine.CLOUD_API -> when (cloudProvider) {
                CloudProvider.GEMINI -> RouteTarget.GEMINI
                CloudProvider.CLAUDE -> RouteTarget.CLAUDE
                CloudProvider.OPENAI -> RouteTarget.OPENAI
                CloudProvider.MISTRAL -> RouteTarget.MISTRAL
            }
        }
    }
}

data class LektorSecrets(
    val gatewayKey: String = "",
    val localKey: String = "",
    val geminiKey: String = "",
    val claudeKey: String = "",
    val openaiKey: String = "",
    val mistralKey: String = "",
    val deeplKey: String = "",
) {
    fun keyForCloud(provider: CloudProvider): String = when (provider) {
        CloudProvider.GEMINI -> geminiKey
        CloudProvider.CLAUDE -> claudeKey
        CloudProvider.OPENAI -> openaiKey
        CloudProvider.MISTRAL -> mistralKey
    }
}
