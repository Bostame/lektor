package dev.lektor.android.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PromptBuilderTest {
    @Test
    fun parseOutputSplitsExplanationBullets() {
        val raw = "Guten Tag, Herr Müller.\n\n---EXPLAIN---\n- Formal Sie register applied\n• Fixed punctuation"
        val parsed = PromptBuilder.parseOutput(raw)
        assertEquals("Guten Tag, Herr Müller.", parsed.text)
        assertEquals(listOf("Formal Sie register applied", "Fixed punctuation"), parsed.explanation)
    }

    @Test
    fun visibleStreamingBodyHidesExplainMarkerAndPartialPrefix() {
        assertEquals("Hello world.", PromptBuilder.visibleStreamingBody("Hello world.\n---EXPLAIN---\n- Fix"))
        assertEquals("Hello world.", PromptBuilder.visibleStreamingBody("Hello world.\n---EXP"))
        assertEquals("Hello world.", PromptBuilder.visibleStreamingBody("Hello world."))
    }

    @Test
    fun buildSystemPromptLocksLanguageForNonTranslateModes() {
        val prompt = PromptBuilder.buildSystemPrompt(
            modeId = "fix_grammar",
            targetLanguageCode = "auto",
            targetLanguageName = "Auto",
            formality = FormalityPreference.AUTO,
            formalLabel = null,
            informalLabel = null,
            protectedTerms = listOf("Lektor", "WireGuard"),
            explain = true,
        )
        assertTrue(prompt.contains("NEVER translate"))
        assertTrue(prompt.contains("Lektor, WireGuard"))
        assertTrue(prompt.contains(PromptBuilder.EXPLAIN_MARKER))
    }

    @Test
    fun effectiveRouteRespectsPerActionOverrides() {
        val settings = LektorSettings(
            defaultEngine = DefaultEngine.CLOUD_API,
            cloudProvider = CloudProvider.GEMINI,
            routeFix = RouteTarget.OFFLINE_ONLY,
            routeTranslate = RouteTarget.DEEPL,
        )
        assertTrue(settings.hasCustomRouting())
        assertEquals(RouteTarget.OFFLINE_ONLY, settings.effectiveRouteFor(Pillar.FIX))
        assertEquals(RouteTarget.GEMINI, settings.effectiveRouteFor(Pillar.REWRITE))
        assertEquals(RouteTarget.DEEPL, settings.effectiveRouteFor(Pillar.TRANSLATE))

        val plain = LektorSettings()
        assertFalse(plain.hasCustomRouting())
        assertEquals(RouteTarget.OFFLINE_ONLY, plain.effectiveRouteFor(Pillar.FIX))
    }

    @Test
    fun deeplProtectedTermsSinglePassDoesNotCorruptKeepTags() {
        val (wrapped, useXml) = AiClient.wrapDeepLProtectedTerms(
            "Use Lektor Pro to keep &amp; polish Lektor.",
            listOf("Lektor", "Lektor Pro", "keep"),
        )
        assertTrue(useXml)
        assertTrue(wrapped.contains("<keep>Lektor Pro</keep>"))
        assertTrue(wrapped.contains("<keep>keep</keep>"))
        assertTrue(wrapped.contains("<keep>Lektor</keep>"))
        assertFalse(wrapped.contains("<keep><keep>"))

        val (noMatch, noXml) = AiClient.wrapDeepLProtectedTerms("Hello world", listOf("Ollama"))
        assertFalse(noXml)
        assertEquals("Hello world", noMatch)

        assertEquals(
            "Use \"Lektor\" & 'Pro'",
            AiClient.unwrapDeepLProtectedTerms("Use &quot;<keep>Lektor</keep>&quot; &amp; &apos;Pro&apos;"),
        )
    }
}
