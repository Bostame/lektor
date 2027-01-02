package dev.lektor.android.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoFixHigh
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Lightbulb
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.SwapHoriz
import androidx.compose.material.icons.outlined.Undo
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.lektor.android.R
import dev.lektor.android.data.FormalityPreference
import dev.lektor.android.data.LocalHintItem
import dev.lektor.android.data.LocalHintKind
import dev.lektor.android.data.Pillar
import dev.lektor.android.data.RewriteStyle
import dev.lektor.android.data.RouteTarget
import dev.lektor.android.data.WordDiffOp
import dev.lektor.android.data.WordDiffSegment
import dev.lektor.android.ui.theme.LocalLektorPalette
import kotlinx.coroutines.delay

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun HudScreen(
    state: HudUiState,
    maxAiChars: Int,
    isOverlayMode: Boolean,
    canReplaceInPlace: Boolean,
    onInputChanged: (String) -> Unit,
    onPillarSelected: (Pillar) -> Unit,
    onRewriteStyleSelected: (RewriteStyle) -> Unit,
    onLanguageSelected: (String) -> Unit,
    onFormalitySelected: (FormalityPreference) -> Unit,
    onCustomInstructionChanged: (String) -> Unit,
    onToggleExplain: () -> Unit,
    onToggleShowDiff: (Boolean) -> Unit,
    onApplySingleHint: (LocalHintItem) -> Unit,
    onApplyAllLocalFixes: () -> Unit,
    onRunAi: () -> Unit,
    onDismissResult: () -> Unit,
    onUseResultAsInput: () -> Unit,
    onClearInput: () -> Unit,
    onUndo: () -> Unit,
    onCopyText: (String) -> Unit,
    onReplaceText: (String) -> Unit,
    onOpenSettings: () -> Unit,
    onCloseOverlay: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val p = LocalLektorPalette.current
    var copiedFlash by remember { mutableStateOf(false) }

    LaunchedEffect(copiedFlash) {
        if (copiedFlash) {
            delay(1300L)
            copiedFlash = false
        }
    }

    val effectiveRoute = state.settings.effectiveRouteFor(state.pillar)
    val engineSummary = when (effectiveRoute) {
        RouteTarget.OFFLINE_ONLY, RouteTarget.DEFAULT -> stringResource(R.string.engine_badge_local_only)
        RouteTarget.LOCAL_AI -> stringResource(R.string.engine_badge_local_ai)
        RouteTarget.GEMINI -> "Gemini"
        RouteTarget.CLAUDE -> "Claude"
        RouteTarget.OPENAI -> "OpenAI"
        RouteTarget.MISTRAL -> "Mistral"
        RouteTarget.DEEPL -> "DeepL API"
        RouteTarget.GATEWAY -> stringResource(R.string.engine_badge_self_hosted)
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(p.surface),
    ) {
        // Top header bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(
                painter = painterResource(id = R.drawable.ic_lektor_nib),
                contentDescription = null,
                tint = androidx.compose.ui.graphics.Color.Unspecified,
                modifier = Modifier.size(24.dp),
            )
            Spacer(Modifier.width(6.dp))
            Text(
                text = stringResource(R.string.app_name),
                color = p.textPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
            )
            Spacer(Modifier.weight(1f))
            Surface(
                shape = RoundedCornerShape(7.dp),
                color = p.card,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier.clickable { onOpenSettings() },
            ) {
                Text(
                    text = engineSummary,
                    color = p.textSecondary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                )
            }
            Spacer(Modifier.width(4.dp))
            IconButton(onClick = onOpenSettings, modifier = Modifier.size(34.dp)) {
                Icon(
                    imageVector = Icons.Outlined.Settings,
                    contentDescription = stringResource(R.string.settings_title),
                    tint = p.textSecondary,
                    modifier = Modifier.size(19.dp),
                )
            }
            if (isOverlayMode && onCloseOverlay != null) {
                IconButton(onClick = onCloseOverlay, modifier = Modifier.size(34.dp)) {
                    Icon(
                        imageVector = Icons.Outlined.Close,
                        contentDescription = stringResource(R.string.action_close),
                        tint = p.crimson,
                        modifier = Modifier.size(19.dp),
                    )
                }
            }
        }
        HorizontalDivider(color = p.divider, thickness = 1.dp)

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 14.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // 3-Pillar segmented bar
            PillarSegmentedBar(
                selected = state.pillar,
                onSelect = onPillarSelected,
            )

            // Rewrite contextual sub-strip + Custom Instruction
            if (state.pillar == Pillar.REWRITE) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    RewriteStyle.entries.forEach { style ->
                        val active = state.rewriteStyle == style
                        val label = when (style) {
                            RewriteStyle.REPHRASE -> stringResource(R.string.style_rephrase)
                            RewriteStyle.CLARITY -> stringResource(R.string.style_clarity)
                            RewriteStyle.CONCISE -> stringResource(R.string.style_concise)
                            RewriteStyle.FORMAL -> stringResource(R.string.style_formal)
                            RewriteStyle.CASUAL -> stringResource(R.string.style_casual)
                            RewriteStyle.ACADEMIC -> stringResource(R.string.style_academic)
                        }
                        Surface(
                            shape = RoundedCornerShape(7.dp),
                            color = if (active) p.elevated else p.card,
                            border = BorderStroke(1.dp, if (active) p.teal.copy(alpha = 0.55f) else p.border),
                            modifier = Modifier.clickable { onRewriteStyleSelected(style) },
                        ) {
                            Text(
                                text = label,
                                color = if (active) p.textPrimary else p.textSecondary,
                                fontSize = 12.sp,
                                fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                            )
                        }
                    }
                }

                // 1-line Custom Instruction ("Ask Lektor")
                Surface(
                    shape = RoundedCornerShape(8.dp),
                    color = p.card,
                    border = BorderStroke(1.dp, p.border),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    BasicTextField(
                        value = state.customInstruction,
                        onValueChange = onCustomInstructionChanged,
                        singleLine = true,
                        textStyle = TextStyle(color = p.textPrimary, fontSize = 13.sp),
                        cursorBrush = SolidColor(p.teal),
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 10.dp, vertical = 8.dp),
                        decorationBox = { inner ->
                            if (state.customInstruction.isEmpty()) {
                                Text(
                                    text = stringResource(R.string.custom_instruction_placeholder),
                                    color = p.textMuted,
                                    fontSize = 13.sp,
                                )
                            }
                            inner()
                        },
                    )
                }
            }

            // Utility row: [Auto | L1 | L2] + optional Tone + [Why]
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                SegmentedMiniControl(
                    options = listOf(
                        "auto" to stringResource(R.string.lang_auto),
                        state.settings.primaryLanguage to state.settings.primaryLanguage.uppercase(),
                        state.settings.secondaryLanguage to state.settings.secondaryLanguage.uppercase(),
                    ),
                    selectedKey = state.languageSelection,
                    onSelect = onLanguageSelected,
                )

                if (state.pillar == Pillar.TRANSLATE) {
                    SegmentedMiniControl(
                        options = listOf(
                            FormalityPreference.AUTO.name to stringResource(R.string.tone_auto),
                            FormalityPreference.FORMAL.name to stringResource(R.string.tone_formal),
                            FormalityPreference.INFORMAL.name to stringResource(R.string.tone_casual),
                        ),
                        selectedKey = state.formality.name,
                        onSelect = { name ->
                            onFormalitySelected(FormalityPreference.valueOf(name))
                        },
                    )
                }

                Spacer(Modifier.weight(1f))

                Surface(
                    shape = RoundedCornerShape(7.dp),
                    color = if (state.explain) p.tealTint else p.card,
                    border = BorderStroke(
                        1.dp,
                        if (state.explain) p.teal.copy(alpha = 0.5f) else p.border,
                    ),
                    modifier = Modifier.clickable { onToggleExplain() },
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Lightbulb,
                            contentDescription = stringResource(R.string.explain_label),
                            tint = if (state.explain) p.teal else p.textSecondary,
                            modifier = Modifier.size(14.dp),
                        )
                        if (state.explain) {
                            Text(
                                text = stringResource(R.string.explain_label),
                                color = p.teal,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                            )
                        }
                    }
                }
            }

            // Editor Card
            Surface(
                shape = RoundedCornerShape(10.dp),
                color = p.card,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier.fillMaxWidth(),
            ) {
                BasicTextField(
                    value = state.inputText,
                    onValueChange = onInputChanged,
                    textStyle = TextStyle(
                        color = p.textPrimary,
                        fontSize = 15.sp,
                        lineHeight = 22.sp,
                    ),
                    cursorBrush = SolidColor(p.teal),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = if (isOverlayMode) 104.dp else 132.dp, max = 220.dp)
                        .padding(12.dp),
                    decorationBox = { inner ->
                        if (state.inputText.isEmpty()) {
                            Text(
                                text = stringResource(R.string.editor_placeholder),
                                color = p.textMuted,
                                fontSize = 15.sp,
                            )
                        }
                        inner()
                    },
                )
            }

            // Instant 0 ms local hints (Fix tab only)
            if (state.pillar == Pillar.FIX && state.hints.isNotEmpty()) {
                val autoFixableCount = state.hints.count { it.isAutoFixable }
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    if (autoFixableCount > 1) {
                        CalmActionButton(
                            label = stringResource(R.string.fix_all_count, autoFixableCount),
                            onClick = onApplyAllLocalFixes,
                            compact = true,
                        )
                    }
                    state.hints.take(8).forEach { hint ->
                        HintChip(hint = hint, onClick = { onApplySingleHint(hint) })
                    }
                }
            }

            // Editor footer: Clear / Undo + live char count + Primary AI Action
            val charCount = state.inputText.length
            val wordCount = remember(state.inputText) {
                state.inputText.trim().split(Regex("\\s+")).count { it.isNotEmpty() }
            }
            val countColor = when {
                charCount > maxAiChars -> p.crimson
                charCount > (maxAiChars * 0.81).toInt() -> p.grammar
                else -> p.textMuted
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                if (state.inputText.isNotEmpty()) {
                    Text(
                        text = stringResource(R.string.action_clear),
                        color = p.textSecondary,
                        fontSize = 13.sp,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .clickable { onClearInput() }
                            .padding(horizontal = 6.dp, vertical = 4.dp),
                    )
                }
                if (state.undoStack.isNotEmpty()) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .clickable { onUndo() }
                            .padding(horizontal = 6.dp, vertical = 4.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Undo,
                            contentDescription = null,
                            tint = p.textSecondary,
                            modifier = Modifier.size(14.dp),
                        )
                        Spacer(Modifier.width(3.dp))
                        Text(
                            text = stringResource(R.string.action_undo),
                            color = p.textSecondary,
                            fontSize = 13.sp,
                        )
                    }
                }

                Spacer(Modifier.weight(1f))

                Text(
                    text = "${wordCount}w · ${charCount}c",
                    color = countColor,
                    fontSize = 12.sp,
                )

                val primaryLabel = when {
                    state.isStreaming -> stringResource(R.string.action_cancel)
                    state.pillar == Pillar.FIX -> stringResource(R.string.action_ai_fix)
                    state.pillar == Pillar.TRANSLATE -> stringResource(R.string.action_translate)
                    else -> stringResource(R.string.action_ai_rewrite)
                }
                CalmActionButton(
                    label = primaryLabel,
                    icon = if (state.isStreaming) Icons.Outlined.Close else Icons.Outlined.AutoFixHigh,
                    destructive = state.isStreaming,
                    enabled = state.inputText.isNotBlank() && charCount <= maxAiChars,
                    onClick = onRunAi,
                )
            }

            if (state.isStreaming) {
                LinearProgressIndicator(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(2.dp)
                        .clip(RoundedCornerShape(2.dp)),
                    color = p.teal,
                    trackColor = p.elevated,
                )
            }

            // Error banner
            state.errorMessage?.let { msg ->
                Surface(
                    shape = RoundedCornerShape(8.dp),
                    color = p.crimson.copy(alpha = 0.12f),
                    border = BorderStroke(1.dp, p.crimson.copy(alpha = 0.4f)),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(
                        text = msg,
                        color = p.crimson,
                        fontSize = 13.sp,
                        modifier = Modifier.padding(10.dp),
                    )
                }
            }

            // Suggested Changes card
            if (state.resultText.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(
                            text = stringResource(R.string.suggested_changes),
                            color = p.textPrimary,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Spacer(Modifier.weight(1f))
                        if (!state.isStreaming && state.diffSegments.isNotEmpty()) {
                            SegmentedMiniControl(
                                options = listOf(
                                    "diff" to stringResource(R.string.view_diff),
                                    "clean" to stringResource(R.string.view_clean),
                                ),
                                selectedKey = if (state.showDiff) "diff" else "clean",
                                onSelect = { onToggleShowDiff(it == "diff") },
                            )
                        }
                        IconButton(
                            onClick = onDismissResult,
                            modifier = Modifier.size(26.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Outlined.Close,
                                contentDescription = stringResource(R.string.action_close),
                                tint = p.textSecondary,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }

                    if (state.providerBadge.isNotBlank()) {
                        Surface(
                            shape = RoundedCornerShape(6.dp),
                            color = p.elevated,
                            border = BorderStroke(1.dp, p.border),
                        ) {
                            Text(
                                text = state.providerBadge,
                                color = p.textSecondary,
                                fontSize = 11.sp,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                            )
                        }
                    }

                    Surface(
                        shape = RoundedCornerShape(10.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        if (state.showDiff && !state.isStreaming && state.diffSegments.isNotEmpty()) {
                            DiffTextView(
                                segments = state.diffSegments,
                                modifier = Modifier.padding(12.dp),
                            )
                        } else {
                            Text(
                                text = state.resultText,
                                color = p.textPrimary,
                                fontSize = 15.sp,
                                lineHeight = 22.sp,
                                modifier = Modifier.padding(12.dp),
                            )
                        }
                    }

                    // Why explanation card
                    if (state.explanation.isNotEmpty()) {
                        Surface(
                            shape = RoundedCornerShape(8.dp),
                            color = p.card,
                            border = BorderStroke(1.dp, p.border),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Column(
                                modifier = Modifier.padding(10.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                Text(
                                    text = stringResource(R.string.explain_label),
                                    color = p.teal,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                )
                                state.explanation.forEach { bullet ->
                                    Text(
                                        text = "• $bullet",
                                        color = p.textSecondary,
                                        fontSize = 13.sp,
                                        lineHeight = 18.sp,
                                    )
                                }
                            }
                        }
                    }

                    // Result actions: Replace (in editable PROCESS_TEXT) + Copy + Use as Input
                    if (!state.isStreaming) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            if (canReplaceInPlace) {
                                CalmActionButton(
                                    label = stringResource(R.string.action_replace),
                                    onClick = { onReplaceText(state.resultText) },
                                )
                            }
                            CalmActionButton(
                                label = if (copiedFlash) {
                                    stringResource(R.string.action_copied)
                                } else {
                                    stringResource(R.string.action_copy)
                                },
                                icon = Icons.Outlined.ContentCopy,
                                successFlash = copiedFlash,
                                onClick = {
                                    onCopyText(state.resultText)
                                    copiedFlash = true
                                },
                            )
                            CalmActionButton(
                                label = stringResource(R.string.action_use_as_input),
                                onClick = onUseResultAsInput,
                            )
                        }
                    }
                }
            } else if (canReplaceInPlace && state.inputText.isNotBlank()) {
                // Allow returning offline 0 ms local-fixed text back into the host app directly!
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    CalmActionButton(
                        label = stringResource(R.string.action_replace),
                        onClick = { onReplaceText(state.inputText) },
                    )
                    CalmActionButton(
                        label = if (copiedFlash) {
                            stringResource(R.string.action_copied)
                        } else {
                            stringResource(R.string.action_copy)
                        },
                        icon = Icons.Outlined.ContentCopy,
                        successFlash = copiedFlash,
                        onClick = {
                            onCopyText(state.inputText)
                            copiedFlash = true
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun PillarSegmentedBar(
    selected: Pillar,
    onSelect: (Pillar) -> Unit,
) {
    val p = LocalLektorPalette.current
    val items = listOf(
        Triple(Pillar.FIX, stringResource(R.string.pillar_fix), Icons.Outlined.CheckCircle),
        Triple(Pillar.REWRITE, stringResource(R.string.pillar_rewrite), Icons.Outlined.Edit),
        Triple(Pillar.TRANSLATE, stringResource(R.string.pillar_translate), Icons.Outlined.SwapHoriz),
    )

    Surface(
        shape = RoundedCornerShape(8.dp),
        color = p.card,
        border = BorderStroke(1.dp, p.border),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(3.dp),
            horizontalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            items.forEach { (pillar, label, icon) ->
                val active = pillar == selected
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(6.dp))
                        .background(if (active) p.elevated else androidx.compose.ui.graphics.Color.Transparent)
                        .clickable { onSelect(pillar) }
                        .padding(vertical = 8.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(
                            imageVector = icon,
                            contentDescription = null,
                            tint = if (active) p.teal else p.textSecondary,
                            modifier = Modifier.size(16.dp),
                        )
                        Text(
                            text = label,
                            color = if (active) p.textPrimary else p.textSecondary,
                            fontSize = 13.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                        )
                    }
                }
            }
        }
    }
}

@Composable
internal fun SegmentedMiniControl(
    options: List<Pair<String, String>>,
    selectedKey: String,
    onSelect: (String) -> Unit,
) {
    val p = LocalLektorPalette.current
    Surface(
        shape = RoundedCornerShape(7.dp),
        color = p.card,
        border = BorderStroke(1.dp, p.border),
    ) {
        Row(modifier = Modifier.padding(2.dp)) {
            options.forEach { (key, label) ->
                val active = key == selectedKey
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(5.dp))
                        .background(if (active) p.elevated else androidx.compose.ui.graphics.Color.Transparent)
                        .clickable { onSelect(key) }
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                ) {
                    Text(
                        text = label,
                        color = if (active) p.textPrimary else p.textSecondary,
                        fontSize = 12.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                    )
                }
            }
        }
    }
}

@Composable
private fun HintChip(
    hint: LocalHintItem,
    onClick: () -> Unit,
) {
    val p = LocalLektorPalette.current
    val kindColor = when (hint.kind) {
        LocalHintKind.SPELLING -> p.spelling
        LocalHintKind.GRAMMAR -> p.grammar
        LocalHintKind.FORMATTING -> p.formatting
    }
    Surface(
        shape = RoundedCornerShape(7.dp),
        color = p.card,
        border = BorderStroke(1.dp, kindColor.copy(alpha = 0.4f)),
        modifier = Modifier.clickable(enabled = hint.isAutoFixable) { onClick() },
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                text = hint.original.ifBlank { "␣" },
                color = kindColor,
                fontSize = 12.sp,
                textDecoration = if (hint.isAutoFixable) TextDecoration.LineThrough else TextDecoration.None,
            )
            if (hint.isAutoFixable) {
                Text(text = "→", color = p.textMuted, fontSize = 11.sp)
                Text(
                    text = when {
                        hint.suggestion.isEmpty() -> "⌫"
                        hint.suggestion.isBlank() -> "␣"
                        else -> hint.suggestion
                    },
                    color = if (hint.suggestion.isEmpty()) p.crimson else p.emerald,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                )
            }
        }
    }
}

@Composable
private fun DiffTextView(
    segments: List<WordDiffSegment>,
    modifier: Modifier = Modifier,
) {
    val p = LocalLektorPalette.current
    val annotated = remember(segments, p) {
        buildAnnotatedString {
            segments.forEach { seg ->
                when (seg.op) {
                    WordDiffOp.EQUAL -> append(seg.text)
                    WordDiffOp.DELETE -> withStyle(
                        SpanStyle(
                            color = p.diffDeleteText,
                            background = p.diffDeleteBg,
                            textDecoration = TextDecoration.LineThrough,
                        ),
                    ) { append(seg.text) }
                    WordDiffOp.INSERT -> withStyle(
                        SpanStyle(
                            color = p.diffInsertText,
                            background = p.diffInsertBg,
                            fontWeight = FontWeight.SemiBold,
                        ),
                    ) { append(seg.text) }
                }
            }
        }
    }
    Text(
        text = annotated,
        color = p.textPrimary,
        fontSize = 15.sp,
        lineHeight = 22.sp,
        modifier = modifier,
    )
}

@Composable
internal fun CalmActionButton(
    label: String,
    onClick: () -> Unit,
    icon: ImageVector? = null,
    enabled: Boolean = true,
    destructive: Boolean = false,
    successFlash: Boolean = false,
    compact: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val p = LocalLektorPalette.current
    val contentColor = when {
        !enabled -> p.textMuted
        successFlash -> p.emerald
        destructive -> p.crimson
        else -> p.textPrimary
    }
    val borderColor = when {
        successFlash -> p.emerald.copy(alpha = 0.55f)
        destructive -> p.crimson.copy(alpha = 0.45f)
        else -> p.border
    }
    val pad = if (compact) {
        PaddingValues(horizontal = 9.dp, vertical = 5.dp)
    } else {
        PaddingValues(horizontal = 12.dp, vertical = 8.dp)
    }

    Surface(
        shape = RoundedCornerShape(8.dp),
        color = p.actionSurface,
        border = BorderStroke(1.dp, borderColor),
        modifier = modifier.clickable(enabled = enabled) { onClick() },
    ) {
        Row(
            modifier = Modifier.padding(pad),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            if (icon != null) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = contentColor,
                    modifier = Modifier.size(15.dp),
                )
            }
            Text(
                text = label,
                color = contentColor,
                fontSize = if (compact) 12.sp else 13.sp,
                fontWeight = FontWeight.Medium,
            )
        }
    }
}
