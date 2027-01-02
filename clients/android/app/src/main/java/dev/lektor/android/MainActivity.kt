package dev.lektor.android

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import dev.lektor.android.ui.HudScreen
import dev.lektor.android.ui.LektorViewModel
import dev.lektor.android.ui.SettingsScreen
import dev.lektor.android.ui.theme.LektorTheme
import dev.lektor.android.ui.theme.LocalLektorPalette

class MainActivity : AppCompatActivity() {
    private val viewModel: LektorViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) {
            handleIncomingIntent(intent)
        }

        setContent {
            val state by viewModel.state.collectAsState()
            LektorTheme(preference = state.settings.theme) {
                val palette = LocalLektorPalette.current
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(palette.surface)
                        .systemBarsPadding()
                        .imePadding(),
                ) {
                    if (state.showSettings) {
                        SettingsScreen(
                            initialSettings = state.settings,
                            initialSecrets = state.secrets,
                            supportedLanguages = state.supportedLanguages,
                            testResult = state.testResult,
                            isTestingConnection = state.isTestingConnection,
                            onTestConnection = viewModel::testConnection,
                            onSave = viewModel::saveSettings,
                            onCancel = viewModel::closeSettings,
                            modifier = Modifier.fillMaxSize(),
                        )
                    } else {
                        HudScreen(
                            state = state,
                            maxAiChars = viewModel.maxAiInputChars(),
                            isOverlayMode = false,
                            canReplaceInPlace = false,
                            onInputChanged = viewModel::onInputChanged,
                            onPillarSelected = viewModel::onPillarSelected,
                            onRewriteStyleSelected = viewModel::onRewriteStyleSelected,
                            onLanguageSelected = viewModel::onLanguageSelected,
                            onFormalitySelected = viewModel::onFormalitySelected,
                            onCustomInstructionChanged = viewModel::onCustomInstructionChanged,
                            onToggleExplain = viewModel::onToggleExplain,
                            onToggleShowDiff = viewModel::onToggleShowDiff,
                            onApplySingleHint = viewModel::applySingleHint,
                            onApplyAllLocalFixes = viewModel::applyAllLocalFixes,
                            onRunAi = viewModel::runAi,
                            onDismissResult = viewModel::dismissResult,
                            onUseResultAsInput = viewModel::useResultAsInput,
                            onClearInput = viewModel::clearInput,
                            onUndo = viewModel::undo,
                            onCopyText = ::copyToClipboard,
                            onReplaceText = {},
                            onOpenSettings = viewModel::openSettings,
                            modifier = Modifier.fillMaxSize(),
                        )
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type?.startsWith("text/plain") == true) {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
            if (shared.isNotBlank()) {
                viewModel.setInitialText(shared)
            }
        }
    }

    private fun copyToClipboard(text: String) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        clipboard.setPrimaryClip(ClipData.newPlainText("Lektor", text))
    }
}
