package dev.lektor.android.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import dev.lektor.android.data.ThemePreference

@Immutable
data class LektorPalette(
    val isDark: Boolean,
    val surface: Color,
    val card: Color,
    val elevated: Color,
    val actionSurface: Color,
    val border: Color,
    val divider: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val textMuted: Color,
    val teal: Color,
    val tealTint: Color,
    val crimson: Color,
    val emerald: Color,
    val spelling: Color,
    val grammar: Color,
    val formatting: Color,
    val diffDeleteBg: Color,
    val diffDeleteText: Color,
    val diffInsertBg: Color,
    val diffInsertText: Color,
)

val DarkLektorPalette = LektorPalette(
    isDark = true,
    surface = Color(0xFF16181C),
    card = Color(0xFF1E2128),
    elevated = Color(0xFF262A33),
    actionSurface = Color(0xFF242830),
    border = Color(0x21FFFFFF),
    divider = Color(0x14FFFFFF),
    textPrimary = Color(0xFFF4F5F7),
    textSecondary = Color(0xFFA1A7B3),
    textMuted = Color(0xFF727885),
    teal = Color(0xFF2DD4BF),
    tealTint = Color(0x220D9488),
    crimson = Color(0xFFF87171),
    emerald = Color(0xFF34D399),
    spelling = Color(0xFFF87171),
    grammar = Color(0xFFFBBF24),
    formatting = Color(0xFF38BDF8),
    diffDeleteBg = Color(0x2EF87171),
    diffDeleteText = Color(0xFFFCA5A5),
    diffInsertBg = Color(0x2834D399),
    diffInsertText = Color(0xFF6EE7B7),
)

val LightLektorPalette = LektorPalette(
    isDark = false,
    surface = Color(0xFFF7F7F5),
    card = Color(0xFFFFFFFF),
    elevated = Color(0xFFECEBE6),
    actionSurface = Color(0xFFF2F1EC),
    border = Color(0x1F000000),
    divider = Color(0x12000000),
    textPrimary = Color(0xFF18181B),
    textSecondary = Color(0xFF52525B),
    textMuted = Color(0xFF71717A),
    teal = Color(0xFF0F766E),
    tealTint = Color(0x1A0F766E),
    crimson = Color(0xFFDC2626),
    emerald = Color(0xFF047857),
    spelling = Color(0xFFDC2626),
    grammar = Color(0xFFB45309),
    formatting = Color(0xFF0284C7),
    diffDeleteBg = Color(0x22DC2626),
    diffDeleteText = Color(0xFFB91C1C),
    diffInsertBg = Color(0x20047857),
    diffInsertText = Color(0xFF047857),
)

val LocalLektorPalette = staticCompositionLocalOf { DarkLektorPalette }

@Composable
fun LektorTheme(
    preference: ThemePreference,
    content: @Composable () -> Unit,
) {
    val useDark = when (preference) {
        ThemePreference.AUTO -> isSystemInDarkTheme()
        ThemePreference.DARK -> true
        ThemePreference.LIGHT -> false
    }
    val palette = if (useDark) DarkLektorPalette else LightLektorPalette
    val colorScheme = if (useDark) {
        darkColorScheme(
            primary = palette.teal,
            background = palette.surface,
            surface = palette.card,
            onPrimary = Color(0xFF082F2A),
            onBackground = palette.textPrimary,
            onSurface = palette.textPrimary,
            error = palette.crimson,
        )
    } else {
        lightColorScheme(
            primary = palette.teal,
            background = palette.surface,
            surface = palette.card,
            onPrimary = Color.White,
            onBackground = palette.textPrimary,
            onSurface = palette.textPrimary,
            error = palette.crimson,
        )
    }

    CompositionLocalProvider(LocalLektorPalette provides palette) {
        MaterialTheme(
            colorScheme = colorScheme,
            content = content,
        )
    }
}
