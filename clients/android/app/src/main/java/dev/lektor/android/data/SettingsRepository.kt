package dev.lektor.android.data

import android.content.Context
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

class SettingsRepository(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val vault = SecretVault(context)
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
    }

    fun loadSettings(): LektorSettings {
        val raw = prefs.getString(KEY_SETTINGS_JSON, null) ?: return LektorSettings()
        return try {
            json.decodeFromString<LektorSettings>(raw)
        } catch (_: Exception) {
            LektorSettings()
        }
    }

    fun saveSettings(settings: LektorSettings) {
        prefs.edit().putString(KEY_SETTINGS_JSON, json.encodeToString(settings)).apply()
    }

    fun loadSecrets(): LektorSecrets = LektorSecrets(
        gatewayKey = vault.getSecret(SecretVault.KEY_GATEWAY),
        localKey = vault.getSecret(SecretVault.KEY_LOCAL),
        geminiKey = vault.getSecret(SecretVault.KEY_GEMINI),
        claudeKey = vault.getSecret(SecretVault.KEY_CLAUDE),
        openaiKey = vault.getSecret(SecretVault.KEY_OPENAI),
        mistralKey = vault.getSecret(SecretVault.KEY_MISTRAL),
        deeplKey = vault.getSecret(SecretVault.KEY_DEEPL),
    )

    fun saveSecrets(secrets: LektorSecrets) {
        vault.setSecret(SecretVault.KEY_GATEWAY, secrets.gatewayKey)
        vault.setSecret(SecretVault.KEY_LOCAL, secrets.localKey)
        vault.setSecret(SecretVault.KEY_GEMINI, secrets.geminiKey)
        vault.setSecret(SecretVault.KEY_CLAUDE, secrets.claudeKey)
        vault.setSecret(SecretVault.KEY_OPENAI, secrets.openaiKey)
        vault.setSecret(SecretVault.KEY_MISTRAL, secrets.mistralKey)
        vault.setSecret(SecretVault.KEY_DEEPL, secrets.deeplKey)
    }

    companion object {
        private const val PREFS_NAME = "lektor_settings"
        private const val KEY_SETTINGS_JSON = "settings_v1"
    }
}
