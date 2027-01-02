package dev.lektor.android.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.ExpandLess
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.SwapHoriz
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.lektor.android.BuildConfig
import dev.lektor.android.R
import dev.lektor.android.data.CloudProvider
import dev.lektor.android.data.ConnectionTestResult
import dev.lektor.android.data.DefaultEngine
import dev.lektor.android.data.LektorSecrets
import dev.lektor.android.data.LektorSettings
import dev.lektor.android.data.RouteTarget
import dev.lektor.android.data.SupportedLanguage
import dev.lektor.android.data.ThemePreference
import dev.lektor.android.data.UiLanguagePreference
import dev.lektor.android.ui.theme.LocalLektorPalette

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SettingsScreen(
    initialSettings: LektorSettings,
    initialSecrets: LektorSecrets,
    supportedLanguages: List<SupportedLanguage>,
    testResult: ConnectionTestResult?,
    isTestingConnection: Boolean,
    onTestConnection: (LektorSettings, LektorSecrets) -> Unit,
    onSave: (LektorSettings, LektorSecrets) -> String?,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val p = LocalLektorPalette.current
    var activeTab by remember { mutableIntStateOf(0) }
    var draft by remember(initialSettings) { mutableStateOf(initialSettings) }
    var secrets by remember(initialSecrets) { mutableStateOf(initialSecrets) }
    var validationError by remember { mutableStateOf<String?>(null) }
    var routingExpanded by remember { mutableStateOf(false) }
    var termsExpanded by remember { mutableStateOf(false) }
    var newTermInput by remember { mutableStateOf("") }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(p.surface),
    ) {
        // Pinned Settings header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = stringResource(R.string.settings_title),
                color = p.textPrimary,
                fontSize = 17.sp,
                fontWeight = FontWeight.SemiBold,
            )
            Spacer(Modifier.weight(1f))
            CalmActionButton(
                label = stringResource(R.string.action_cancel),
                compact = true,
                onClick = onCancel,
            )
            CalmActionButton(
                label = stringResource(R.string.action_save),
                compact = true,
                onClick = {
                    val err = onSave(draft, secrets)
                    if (err != null) {
                        validationError = err
                        activeTab = 0 // Cross-tab validation auto-focuses Engines
                    }
                },
            )
        }
        HorizontalDivider(color = p.divider, thickness = 1.dp)

        // Pinned 3-Tab Segmented Bar: [ Engines | Writing | General ]
        Surface(
            shape = RoundedCornerShape(8.dp),
            color = p.card,
            border = BorderStroke(1.dp, p.border),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
        ) {
            val tabs = listOf(
                Triple(0, stringResource(R.string.tab_engines), Icons.Outlined.AutoAwesome),
                Triple(1, stringResource(R.string.tab_writing), Icons.Outlined.Edit),
                Triple(2, stringResource(R.string.tab_general), Icons.Outlined.Settings),
            )
            Row(modifier = Modifier.padding(3.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                tabs.forEach { (index, label, icon) ->
                    val active = activeTab == index
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(6.dp))
                            .background(if (active) p.elevated else Color.Transparent)
                            .clickable { activeTab = index }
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
                                modifier = Modifier.size(15.dp),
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

        // Validation banner
        validationError?.let { err ->
            Surface(
                shape = RoundedCornerShape(8.dp),
                color = p.crimson.copy(alpha = 0.12f),
                border = BorderStroke(1.dp, p.crimson.copy(alpha = 0.4f)),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp)
                    .padding(bottom = 8.dp),
            ) {
                Text(
                    text = err,
                    color = p.crimson,
                    fontSize = 13.sp,
                    modifier = Modifier.padding(10.dp),
                )
            }
        }

        // Scrollable Tab Body
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            when (activeTab) {
                0 -> EnginesTab(
                    draft = draft,
                    secrets = secrets,
                    routingExpanded = routingExpanded,
                    testResult = testResult,
                    isTesting = isTestingConnection,
                    onDraftChange = {
                        draft = it
                        validationError = null
                    },
                    onSecretsChange = {
                        secrets = it
                        validationError = null
                    },
                    onToggleRouting = { routingExpanded = !routingExpanded },
                    onTest = { onTestConnection(draft, secrets) },
                )
                1 -> WritingTab(
                    draft = draft,
                    supportedLanguages = supportedLanguages,
                    termsExpanded = termsExpanded,
                    newTermInput = newTermInput,
                    onDraftChange = { draft = it },
                    onToggleTerms = { termsExpanded = !termsExpanded },
                    onNewTermInputChange = { newTermInput = it },
                    onAddTerm = {
                        val trimmed = newTermInput.trim()
                        if (trimmed.isNotEmpty() && draft.protectedTerms.size < 50 &&
                            !draft.protectedTerms.contains(trimmed)
                        ) {
                            draft = draft.copy(protectedTerms = draft.protectedTerms + trimmed)
                            newTermInput = ""
                        }
                    },
                )
                2 -> GeneralTab(
                    draft = draft,
                    onDraftChange = { draft = it },
                )
            }
            Spacer(Modifier.height(12.dp))
        }

        // Unified Footer
        HorizontalDivider(color = p.divider, thickness = 1.dp)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Lock,
                        contentDescription = null,
                        tint = p.emerald,
                        modifier = Modifier.size(13.dp),
                    )
                    Text(
                        text = stringResource(R.string.footer_keystore),
                        color = p.textSecondary,
                        fontSize = 11.sp,
                    )
                }
                Text(
                    text = stringResource(R.string.footer_grammar),
                    color = p.textMuted,
                    fontSize = 11.sp,
                )
            }
            Spacer(Modifier.weight(1f))
            Text(
                text = "v${BuildConfig.VERSION_NAME}",
                color = p.textMuted,
                fontSize = 12.sp,
            )
        }
    }
}

@Composable
private fun EnginesTab(
    draft: LektorSettings,
    secrets: LektorSecrets,
    routingExpanded: Boolean,
    testResult: ConnectionTestResult?,
    isTesting: Boolean,
    onDraftChange: (LektorSettings) -> Unit,
    onSecretsChange: (LektorSecrets) -> Unit,
    onToggleRouting: () -> Unit,
    onTest: () -> Unit,
) {
    val p = LocalLektorPalette.current
    Surface(
        shape = RoundedCornerShape(10.dp),
        color = p.card,
        border = BorderStroke(1.dp, p.border),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = stringResource(R.string.section_default_engine),
                    color = p.textSecondary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                )
                Spacer(Modifier.weight(1f))
                CalmActionButton(
                    label = if (isTesting) "..." else stringResource(R.string.action_test),
                    compact = true,
                    enabled = !isTesting,
                    successFlash = testResult?.ok == true,
                    onClick = onTest,
                )
            }

            testResult?.let { res ->
                Text(
                    text = if (res.ok) "✓ ${res.message}" else res.message,
                    color = if (res.ok) p.emerald else p.crimson,
                    fontSize = 12.sp,
                )
            }

            DropdownSelector(
                label = stringResource(R.string.engine_mode_label),
                selectedLabel = when (draft.defaultEngine) {
                    DefaultEngine.LOCAL_ONLY -> stringResource(R.string.engine_local_only)
                    DefaultEngine.LOCAL_AI -> stringResource(R.string.engine_local_ai)
                    DefaultEngine.CLOUD_API -> stringResource(R.string.engine_cloud_api)
                    DefaultEngine.GATEWAY -> stringResource(R.string.engine_gateway)
                },
                options = listOf(
                    DefaultEngine.LOCAL_ONLY to stringResource(R.string.engine_local_only),
                    DefaultEngine.LOCAL_AI to stringResource(R.string.engine_local_ai),
                    DefaultEngine.CLOUD_API to stringResource(R.string.engine_cloud_api),
                    DefaultEngine.GATEWAY to stringResource(R.string.engine_gateway),
                ),
                onSelect = { onDraftChange(draft.copy(defaultEngine = it)) },
            )

            when (draft.defaultEngine) {
                DefaultEngine.LOCAL_ONLY -> {
                    Text(
                        text = stringResource(R.string.engine_local_only_desc),
                        color = p.textSecondary,
                        fontSize = 12.sp,
                    )
                }
                DefaultEngine.LOCAL_AI -> {
                    LabeledInputField(
                        label = stringResource(R.string.field_base_url),
                        value = draft.localBaseUrl,
                        placeholder = "http://192.168.1.50:11434/v1",
                        onValueChange = { onDraftChange(draft.copy(localBaseUrl = it)) },
                    )
                    LabeledInputField(
                        label = stringResource(R.string.field_model),
                        value = draft.localModel,
                        placeholder = "qwen2.5:7b-instruct",
                        onValueChange = { onDraftChange(draft.copy(localModel = it)) },
                    )
                    LabeledInputField(
                        label = stringResource(R.string.field_optional_api_key),
                        value = secrets.localKey,
                        placeholder = stringResource(R.string.placeholder_optional_bearer),
                        secret = true,
                        onValueChange = { onSecretsChange(secrets.copy(localKey = it)) },
                    )
                }
                DefaultEngine.CLOUD_API -> {
                    DropdownSelector(
                        label = stringResource(R.string.field_cloud_provider),
                        selectedLabel = draft.cloudProvider.displayName,
                        options = CloudProvider.entries.map { it to it.displayName },
                        onSelect = { provider ->
                            onDraftChange(
                                draft.copy(
                                    cloudProvider = provider,
                                    cloudModel = provider.defaultModel,
                                ),
                            )
                        },
                    )
                    LabeledInputField(
                        label = stringResource(R.string.field_api_key),
                        value = secrets.keyForCloud(draft.cloudProvider),
                        placeholder = stringResource(R.string.placeholder_paste_key),
                        secret = true,
                        onValueChange = { newVal ->
                            val updated = when (draft.cloudProvider) {
                                CloudProvider.GEMINI -> secrets.copy(geminiKey = newVal)
                                CloudProvider.CLAUDE -> secrets.copy(claudeKey = newVal)
                                CloudProvider.OPENAI -> secrets.copy(openaiKey = newVal)
                                CloudProvider.MISTRAL -> secrets.copy(mistralKey = newVal)
                            }
                            onSecretsChange(updated)
                        },
                    )
                    LabeledInputField(
                        label = stringResource(R.string.field_model),
                        value = draft.cloudModel,
                        placeholder = draft.cloudProvider.defaultModel,
                        onValueChange = { onDraftChange(draft.copy(cloudModel = it)) },
                    )
                }
                DefaultEngine.GATEWAY -> {
                    LabeledInputField(
                        label = stringResource(R.string.field_gateway_url),
                        value = draft.gatewayUrl,
                        placeholder = "https://lektor.example.com",
                        onValueChange = { onDraftChange(draft.copy(gatewayUrl = it)) },
                    )
                    LabeledInputField(
                        label = stringResource(R.string.field_bearer_key),
                        value = secrets.gatewayKey,
                        placeholder = stringResource(R.string.field_bearer_key),
                        secret = true,
                        onValueChange = { onSecretsChange(secrets.copy(gatewayKey = it)) },
                    )
                    LabeledInputField(
                        label = stringResource(R.string.field_optional_model),
                        value = draft.gatewayModel,
                        placeholder = stringResource(R.string.placeholder_server_default),
                        onValueChange = { onDraftChange(draft.copy(gatewayModel = it)) },
                    )
                }
            }

            HorizontalDivider(color = p.divider, thickness = 1.dp)

            // Collapsed Per-Action Routing disclosure
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { onToggleRouting() }
                    .padding(vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(
                    imageVector = if (routingExpanded) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore,
                    contentDescription = null,
                    tint = p.textSecondary,
                    modifier = Modifier.size(18.dp),
                )
                Text(
                    text = stringResource(R.string.per_action_routing),
                    color = p.textPrimary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                )
                if (draft.hasCustomRouting()) {
                    Surface(
                        shape = RoundedCornerShape(5.dp),
                        color = p.tealTint,
                    ) {
                        Text(
                            text = stringResource(R.string.badge_custom),
                            color = p.teal,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
                        )
                    }
                }
            }

            if (routingExpanded) {
                val routeDefault = stringResource(R.string.route_default)
                val generalTargets = listOf(
                    RouteTarget.DEFAULT to routeDefault,
                    RouteTarget.OFFLINE_ONLY to stringResource(R.string.engine_local_only),
                    RouteTarget.LOCAL_AI to stringResource(R.string.engine_badge_local_ai),
                    RouteTarget.GEMINI to "Gemini",
                    RouteTarget.CLAUDE to "Claude",
                    RouteTarget.OPENAI to "OpenAI",
                    RouteTarget.MISTRAL to "Mistral",
                    RouteTarget.GATEWAY to stringResource(R.string.engine_gateway),
                )
                val translateTargets = generalTargets + (RouteTarget.DEEPL to "DeepL API")

                DropdownSelector(
                    label = stringResource(R.string.pillar_fix),
                    selectedLabel = generalTargets.find { it.first == draft.routeFix }?.second ?: routeDefault,
                    options = generalTargets,
                    onSelect = { onDraftChange(draft.copy(routeFix = it)) },
                )
                DropdownSelector(
                    label = stringResource(R.string.pillar_rewrite),
                    selectedLabel = generalTargets.find { it.first == draft.routeRewrite }?.second ?: routeDefault,
                    options = generalTargets,
                    onSelect = { onDraftChange(draft.copy(routeRewrite = it)) },
                )
                DropdownSelector(
                    label = stringResource(R.string.pillar_translate),
                    selectedLabel = translateTargets.find { it.first == draft.routeTranslate }?.second ?: routeDefault,
                    options = translateTargets,
                    onSelect = { onDraftChange(draft.copy(routeTranslate = it)) },
                )

                if (draft.routeTranslate == RouteTarget.DEEPL) {
                    LabeledInputField(
                        label = stringResource(R.string.field_deepl_key),
                        value = secrets.deeplKey,
                        placeholder = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx:fx",
                        secret = true,
                        onValueChange = { onSecretsChange(secrets.copy(deeplKey = it)) },
                    )
                    LabeledInputField(
                        label = stringResource(R.string.field_deepl_endpoint),
                        value = draft.deeplBaseUrl,
                        placeholder = "https://api-free.deepl.com/v2",
                        onValueChange = { onDraftChange(draft.copy(deeplBaseUrl = it)) },
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WritingTab(
    draft: LektorSettings,
    supportedLanguages: List<SupportedLanguage>,
    termsExpanded: Boolean,
    newTermInput: String,
    onDraftChange: (LektorSettings) -> Unit,
    onToggleTerms: () -> Unit,
    onNewTermInputChange: (String) -> Unit,
    onAddTerm: () -> Unit,
) {
    val p = LocalLektorPalette.current
    val langOptions = remember(supportedLanguages) {
        if (supportedLanguages.isNotEmpty()) {
            supportedLanguages.map { it.code to "${it.name} (${it.nativeName})" }
        } else {
            listOf("en" to "English", "de" to "German (Deutsch)")
        }
    }

    Surface(
        shape = RoundedCornerShape(10.dp),
        color = p.card,
        border = BorderStroke(1.dp, p.border),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                text = stringResource(R.string.section_writing),
                color = p.textSecondary,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
            )

            // Language Pair
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    text = stringResource(R.string.language_pair_title),
                    color = p.textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Box(modifier = Modifier.weight(1f)) {
                        DropdownSelector(
                            label = "",
                            selectedLabel = langOptions.find { it.first == draft.primaryLanguage }?.second
                                ?: draft.primaryLanguage.uppercase(),
                            options = langOptions,
                            onSelect = { onDraftChange(draft.copy(primaryLanguage = it)) },
                        )
                    }
                    Surface(
                        shape = RoundedCornerShape(7.dp),
                        color = p.tealTint,
                        modifier = Modifier.clickable {
                            onDraftChange(
                                draft.copy(
                                    primaryLanguage = draft.secondaryLanguage,
                                    secondaryLanguage = draft.primaryLanguage,
                                ),
                            )
                        },
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.SwapHoriz,
                            contentDescription = stringResource(R.string.cd_swap_languages),
                            tint = p.teal,
                            modifier = Modifier.padding(7.dp).size(18.dp),
                        )
                    }
                    Box(modifier = Modifier.weight(1f)) {
                        DropdownSelector(
                            label = "",
                            selectedLabel = langOptions.find { it.first == draft.secondaryLanguage }?.second
                                ?: draft.secondaryLanguage.uppercase(),
                            options = langOptions,
                            onSelect = { onDraftChange(draft.copy(secondaryLanguage = it)) },
                        )
                    }
                }
            }

            HorizontalDivider(color = p.divider, thickness = 1.dp)

            // Remember tone & language switch
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = stringResource(R.string.remember_tone_title),
                        color = p.textPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                    )
                    Text(
                        text = stringResource(R.string.remember_tone_desc),
                        color = p.textSecondary,
                        fontSize = 12.sp,
                    )
                }
                Switch(
                    checked = draft.rememberToneAndLanguage,
                    onCheckedChange = { onDraftChange(draft.copy(rememberToneAndLanguage = it)) },
                    colors = SwitchDefaults.colors(
                        checkedThumbColor = Color.White,
                        checkedTrackColor = p.teal,
                    ),
                )
            }

            HorizontalDivider(color = p.divider, thickness = 1.dp)

            // Protected Terms (Glossary) with collapsible chip drawer
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = stringResource(R.string.protected_terms_title),
                            color = p.textPrimary,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                        )
                        Text(
                            text = stringResource(R.string.protected_terms_desc, draft.protectedTerms.size),
                            color = p.textSecondary,
                            fontSize = 12.sp,
                        )
                    }
                    if (draft.protectedTerms.isNotEmpty()) {
                        Surface(
                            shape = RoundedCornerShape(7.dp),
                            color = p.elevated,
                            border = BorderStroke(1.dp, p.border),
                            modifier = Modifier.clickable { onToggleTerms() },
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                Text(
                                    text = "${draft.protectedTerms.size}",
                                    color = p.textPrimary,
                                    fontSize = 12.sp,
                                )
                                Icon(
                                    imageVector = if (termsExpanded) {
                                        Icons.Outlined.ExpandLess
                                    } else {
                                        Icons.Outlined.ExpandMore
                                    },
                                    contentDescription = null,
                                    tint = p.textSecondary,
                                    modifier = Modifier.size(15.dp),
                                )
                            }
                        }
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Surface(
                        shape = RoundedCornerShape(8.dp),
                        color = p.surface,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier.weight(1f),
                    ) {
                        BasicTextField(
                            value = newTermInput,
                            onValueChange = onNewTermInputChange,
                            singleLine = true,
                            textStyle = TextStyle(color = p.textPrimary, fontSize = 13.sp),
                            cursorBrush = SolidColor(p.teal),
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                            decorationBox = { inner ->
                                if (newTermInput.isEmpty()) {
                                    Text(
                                        text = stringResource(R.string.protected_terms_placeholder),
                                        color = p.textMuted,
                                        fontSize = 13.sp,
                                    )
                                }
                                inner()
                            },
                        )
                    }
                    CalmActionButton(
                        label = stringResource(R.string.action_add),
                        compact = true,
                        enabled = newTermInput.trim().isNotEmpty() && draft.protectedTerms.size < 50,
                        onClick = onAddTerm,
                    )
                }

                if (termsExpanded && draft.protectedTerms.isNotEmpty()) {
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        draft.protectedTerms.forEach { term ->
                            Surface(
                                shape = RoundedCornerShape(6.dp),
                                color = p.elevated,
                                border = BorderStroke(1.dp, p.border),
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                                ) {
                                    Text(text = term, color = p.textPrimary, fontSize = 12.sp)
                                    Icon(
                                        imageVector = Icons.Outlined.Close,
                                        contentDescription = stringResource(R.string.cd_remove_term, term),
                                        tint = p.textSecondary,
                                        modifier = Modifier
                                            .size(14.dp)
                                            .clickable {
                                                onDraftChange(
                                                    draft.copy(protectedTerms = draft.protectedTerms - term),
                                                )
                                            },
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun GeneralTab(
    draft: LektorSettings,
    onDraftChange: (LektorSettings) -> Unit,
) {
    val p = LocalLektorPalette.current
    Surface(
        shape = RoundedCornerShape(10.dp),
        color = p.card,
        border = BorderStroke(1.dp, p.border),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                text = stringResource(R.string.section_appearance),
                color = p.textSecondary,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
            )

            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    text = stringResource(R.string.interface_language),
                    color = p.textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                )
                SegmentedMiniControl(
                    options = listOf(
                        UiLanguagePreference.AUTO.name to stringResource(R.string.lang_auto),
                        UiLanguagePreference.ENGLISH.name to "English",
                        UiLanguagePreference.GERMAN.name to "Deutsch",
                    ),
                    selectedKey = draft.uiLanguage.name,
                    onSelect = { onDraftChange(draft.copy(uiLanguage = UiLanguagePreference.valueOf(it))) },
                )
            }

            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    text = stringResource(R.string.theme_label),
                    color = p.textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                )
                SegmentedMiniControl(
                    options = listOf(
                        ThemePreference.AUTO.name to stringResource(R.string.theme_auto),
                        ThemePreference.DARK.name to stringResource(R.string.theme_dark),
                        ThemePreference.LIGHT.name to stringResource(R.string.theme_light),
                    ),
                    selectedKey = draft.theme.name,
                    onSelect = { onDraftChange(draft.copy(theme = ThemePreference.valueOf(it))) },
                )
            }
        }
    }
}

@Composable
private fun LabeledInputField(
    label: String,
    value: String,
    placeholder: String,
    secret: Boolean = false,
    onValueChange: (String) -> Unit,
) {
    val p = LocalLektorPalette.current
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(text = label, color = p.textSecondary, fontSize = 12.sp)
        Surface(
            shape = RoundedCornerShape(8.dp),
            color = p.surface,
            border = BorderStroke(1.dp, p.border),
            modifier = Modifier.fillMaxWidth(),
        ) {
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                singleLine = true,
                visualTransformation = if (secret) {
                    PasswordVisualTransformation()
                } else {
                    VisualTransformation.None
                },
                textStyle = TextStyle(color = p.textPrimary, fontSize = 13.sp),
                cursorBrush = SolidColor(p.teal),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp, vertical = 9.dp),
                decorationBox = { inner ->
                    if (value.isEmpty()) {
                        Text(text = placeholder, color = p.textMuted, fontSize = 13.sp)
                    }
                    inner()
                },
            )
        }
    }
}

@Composable
private fun <T> DropdownSelector(
    label: String,
    selectedLabel: String,
    options: List<Pair<T, String>>,
    onSelect: (T) -> Unit,
) {
    val p = LocalLektorPalette.current
    var expanded by remember { mutableStateOf(false) }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (label.isNotBlank()) {
            Text(text = label, color = p.textSecondary, fontSize = 12.sp)
        }
        Box {
            Surface(
                shape = RoundedCornerShape(8.dp),
                color = p.surface,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { expanded = true },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = selectedLabel,
                        color = p.textPrimary,
                        fontSize = 13.sp,
                        modifier = Modifier.weight(1f),
                    )
                    Icon(
                        imageVector = Icons.Outlined.ExpandMore,
                        contentDescription = null,
                        tint = p.textSecondary,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
            DropdownMenu(
                expanded = expanded,
                onDismissRequest = { expanded = false },
                modifier = Modifier.background(p.card),
            ) {
                options.forEach { (value, text) ->
                    DropdownMenuItem(
                        text = { Text(text = text, color = p.textPrimary, fontSize = 13.sp) },
                        onClick = {
                            onSelect(value)
                            expanded = false
                        },
                    )
                }
            }
        }
    }
}
