package dev.lektor.android

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.lektor.android.ui.HudScreen
import dev.lektor.android.ui.LektorViewModel
import dev.lektor.android.ui.SettingsScreen
import dev.lektor.android.ui.theme.LektorTheme
import dev.lektor.android.ui.theme.LocalLektorPalette

/**
 * Floating modal overlay invoked directly from Android's native text-selection context menu
 * (`Intent.ACTION_PROCESS_TEXT`) in WhatsApp, Gmail, Signal, Slack, Chrome, and any editable field.
 *
 * Returns the polished text in-place via `Intent.EXTRA_PROCESS_TEXT` when the source field is
 * editable, or lets the user copy cleanly when read-only.
 */
class ProcessTextActivity : AppCompatActivity() {
    private val viewModel: LektorViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val selectedText = intent?.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString().orEmpty()
        val isReadOnly = intent?.getBooleanExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, false) ?: false
        if (savedInstanceState == null && selectedText.isNotBlank()) {
            viewModel.setInitialText(selectedText)
        }

        setContent {
            val state by viewModel.state.collectAsState()
            LektorTheme(preference = state.settings.theme) {
                val p = LocalLektorPalette.current
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .systemBarsPadding()
                        .imePadding()
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                        ) { finish() }
                        .padding(horizontal = 10.dp, vertical = 14.dp),
                    contentAlignment = Alignment.BottomCenter,
                ) {
                    Surface(
                        shape = RoundedCornerShape(14.dp),
                        color = p.surface,
                        border = BorderStroke(1.dp, p.border),
                        shadowElevation = 16.dp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(max = 640.dp)
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                            ) { /* consume clicks inside sheet */ },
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
                            )
                        } else {
                            HudScreen(
                                state = state,
                                maxAiChars = viewModel.maxAiInputChars(),
                                isOverlayMode = true,
                                canReplaceInPlace = !isReadOnly,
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
                                onReplaceText = ::returnReplacementText,
                                onOpenSettings = viewModel::openSettings,
                                onCloseOverlay = { finish() },
                            )
                        }
                    }
                }
            }
        }
    }

    private fun returnReplacementText(replacement: String) {
        val result = Intent().putExtra(Intent.EXTRA_PROCESS_TEXT, replacement)
        setResult(Activity.RESULT_OK, result)
        finish()
    }

    private fun copyToClipboard(text: String) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        clipboard.setPrimaryClip(ClipData.newPlainText("Lektor", text))
    }
}
