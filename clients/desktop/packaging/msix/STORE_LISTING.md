# Microsoft Store Submission Kit — Lektor Desktop (Windows)

Copy-paste metadata for submitting **Lektor — Private AI Writing Assistant** (`Store ID: 9NNPRGX5RJ8S`) in [Microsoft Partner Center](https://partner.microsoft.com/en-US/dashboard/products/9NNPRGX5RJ8S/overview).

---

## 1. Product Identity (Already Reserved)

- **Store Display Name:** `Lektor — Private AI Writing Assistant`
- **Store ID:** `9NNPRGX5RJ8S`
- **Package/Identity/Name:** `MdBayazidBostame.LektorPrivateAIWritingAssistant`
- **Package/Identity/Publisher:** `CN=C76FE847-60EB-4289-AA0D-E1B8FF3AF7B5`
- **Publisher Display Name:** `Md Bayazid Bostame`
- **Package Format:** **Unsigned `.msix`** (`Lektor-Windows-x64-vX.Y.Z.msix`) — Microsoft Store automatically signs the certified `.msix` with Microsoft's Store certificate (zero SmartScreen warnings, automatic Store updates).

---

## 2. Pricing & Availability

- **Price:** Free (`$0.00`)
- **Markets:** All markets
- **Visibility:** Make this product available and discoverable in the Store

---

## 3. Properties

- **Category:** Productivity
- **Subcategory:** Utilities & tools (or Word processing)
- **Privacy Policy URL:** `https://github.com/Bostame/lektor/blob/main/PRIVACY.md`
- **Website:** `https://bostame.github.io/lektor/`
- **Support Contact / URL:** `https://github.com/Bostame/lektor/issues`
- **System Requirements (Minimum):** Windows 10 version 2004 (build 19041) or Windows 11, x64, Microsoft Edge WebView2 Runtime (built into Windows 11 and modern Windows 10)

---

## 4. Age Ratings (IARC Questionnaire)

- **App Category:** Utility / Productivity
- **Violence / Sexual Content / Language / Controlled Substances / Gambling:** None
- **User interaction / Sharing personal info / Location:** No
- **In-app purchases:** No

---

## 5. Store Listing (English — `en-US`)

### Short Description
```
Private, local-first, open-source writing studio. Offline 0 ms grammar + embedded Harper paired with local Ollama/LM Studio, your own server, or your own AI keys — zero telemetry.
```

### Description
```
Lektor is a quiet, privacy-first, open-source writing assistant built for Windows in memory-safe Rust + Tauri v2.

Fix spelling and grammar offline in 0–4 ms with zero accounts and zero telemetry — then invoke AI only when you want to Rewrite or Translate across 11 configurable languages.

KEY FEATURES
• Instant Offline Grammar (0–4 ms): Built-in English & German rules plus embedded offline Harper grammar checking with 1-click fixes — works completely without internet or API keys.
• 3-Pillar Writing Studio: Clean Fix, Rewrite (6 styles: Rephrase, Clarity, Concise, Formal, Casual, Academic + custom instructions), and Translate tabs with word-level diffs and opt-in "Why" explanations.
• 11 Configurable Writing Languages: English, German, French, Spanish, Italian, Dutch, Portuguese, Polish, Swedish, Turkish, and Bengali — with explicit Formal / Casual register control (e.g., German Sie / du, French vous / tu).
• Your AI, Your Choice: Connect 1-click local AI (Ollama, LM Studio, llama.cpp on 127.0.0.1), your own self-hosted Lektor Gateway, or your own Gemini, Claude, OpenAI, Mistral, or DeepL API keys.
• Per-Action Routing & Session Engine Switcher: Route Fix, Rewrite, and Translate to different engines (for example, Offline Fix + Local Ollama Rewrite + DeepL Translate), or switch engines per session directly from the HUD header.
• System-Wide Speed: Global Ctrl+Alt+L / R / T shortcuts capture highlighted text from any Windows app and paste the improved version back with Ctrl+Shift+Enter.
• Privacy by Design: Zero telemetry, zero user-text logging, strict WebView CSP, and API keys sealed in Windows Credential Manager (never exposed to the UI).

Open source under the Apache-2.0 License: https://github.com/Bostame/lektor
```

### Search Terms (up to 7)
`writing assistant`, `grammar checker`, `proofreader`, `translator`, `ollama`, `offline grammar`, `local ai`

### Screenshots to Upload (from `site/assets/`)
Upload `1280 × 800` or `1600 × 900` PNGs directly from the repository:
1. `site/assets/00-hero-ecosystem.png` (Hero overview)
2. `site/assets/02-rewrite-hud.png` (Rewrite HUD & word-level diff)
3. `site/assets/03-bilingual-translate.png` (Multilingual translation & Formal/Casual register)
4. `site/assets/05-local-detect-deepl.png` (Local AI auto-detect & Per-Action Routing)
5. `site/assets/06-macos-hud-why.png` (Desktop HUD & opt-in Why explanations)

---

## 6. Submission Options → Notes for Certification (Important for `runFullTrust`)

Paste this concise explanation in **Notes for certification** so reviewers immediately understand why `runFullTrust` is declared:

```
Lektor is an open-source (Apache-2.0) native Rust + Tauri v2 desktop writing assistant.

1. Why runFullTrust is required: Lektor uses standard Win32 desktop APIs for global keyboard shortcuts (Ctrl+Alt+L/R/T), system tray icon integration, reading/pasting selected text across desktop apps via clipboard automation, storing user-supplied API keys securely in Windows Credential Manager, and optional localhost (127.0.0.1) discovery of local AI servers (Ollama / LM Studio).

2. Testing without any account or API key: No login, account, or API key is required to test Lektor. Complete the 2-step welcome card by selecting "Offline Only (0 ms + Harper)" and click Finish. Paste or type any sentence with a typo (e.g., "I want to fix a apple today. Can you gives me your fone nomber?") into the Fix tab to verify instant offline grammar detection and 1-click fixes.

3. Privacy: Lektor collects zero telemetry and performs zero network requests unless the user explicitly configures an AI provider or clicks Check for Updates. Full source code: https://github.com/Bostame/lektor
```
