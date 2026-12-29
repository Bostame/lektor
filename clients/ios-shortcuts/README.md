# Lektor for iOS / iPadOS (1-Click Apple Shortcut + Mobile `/app` PWA)

Because many **iOS / iPadOS** devices do not include Apple Intelligence Writing Tools — and iOS custom keyboards require 7-day re-signing without a paid Apple Developer account — **Apple Shortcuts** + Lektor's built-in **`/app` PWA** are the cleanest, zero-maintenance way to use Lektor across WhatsApp, Mail, Slack, Notes, and Safari.

Because Lektor exposes a dedicated **`POST /v1/rewrite/plain`** endpoint (supporting all 9 modes, including custom `?instruction=`), you get a **1-click, zero-secret, Apple-signed Shortcut** with full desktop AI parity and **scrollable preview before pasting**.

---

## Option A — 1-Click Install (Recommended, 10 Seconds)

Download the pre-built, **zero-secret, Apple-signed** shortcut directly on your iPhone/iPad:

- **[Download `Lektor.shortcut`](https://github.com/Bostame/lektor/raw/main/clients/ios-shortcuts/Lektor.shortcut)** *(All 9 modes + Language Pair + Preview Before Copy)*
- **[Download `Lektor-Quick-Fix.shortcut`](https://github.com/Bostame/lektor/raw/main/clients/ios-shortcuts/Lektor-Quick-Fix.shortcut)** *(Zero-menu 1-tap grammar fix — ideal for iPhone Back Tap or Action Button)*

*(Both shortcuts are also attached with SHA-256 checksums on every [GitHub Release](https://github.com/Bostame/lektor/releases/latest).)*

### What Happens During Import
1. Open the downloaded **`Lektor.shortcut`** (or **`Lektor-Quick-Fix.shortcut`**) on your iPhone/iPad → tap **Set Up Shortcut**.
2. iOS automatically prompts you for your settings (**zero secrets are stored in the template file**):
   - **Gateway URL:** e.g. `https://lektor.example.com` *(trailing `/` is stripped automatically)*
   - **Bearer API Key:** your `LEKTOR_API_KEY` *(accidental `Bearer ` prefix is stripped automatically)*
   - **Language Pair** *(`Lektor.shortcut` only, optional):* default `en,de` *(supports any pair from `en,de,fr,es,it,nl,pt,pl,sv,tr,bn`)*
3. Tap **Add Shortcut**. On the very first run, tap **Always Allow** when iOS asks permission to connect to your gateway.

> **Auditable & Reproducible:** Every action inside both shortcuts is generated from the plain-text Python script [`build_shortcut.py`](build_shortcut.py). You can read every line or rebuild & re-sign them yourself on macOS:
> ```bash
> python3 clients/ios-shortcuts/build_shortcut.py --sign --output clients/ios-shortcuts/Lektor.shortcut
> python3 clients/ios-shortcuts/build_shortcut.py --quick-fix --sign --output clients/ios-shortcuts/Lektor-Quick-Fix.shortcut
> ```

---

## All 9 Modes + Preview Before Pasting

Triggering **Lektor** opens a single compact iOS menu with full desktop AI parity:

| Menu Item | What It Does |
| :--- | :--- |
| **`✓ Fix`** | Minimal spelling, grammar, and punctuation fixes (`fix_grammar`) |
| **`✎ Rephrase`** | Fresh, natural wording keeping all facts (`rephrase`) |
| **`✦ Clarity`** | Direct, smooth, easy-to-read flow (`improve_clarity`) |
| **`⚡ Concise`** | Cuts filler and redundancy (~30–50% shorter) (`concise`) |
| **`👔 Formal`** | Polished workplace prose + formal register (`professional`) |
| **`💬 Casual`** | Warm conversational tone + informal register (`casual`) |
| **`⇄ Translate`** | Auto-detects translation across your configured language pair (`translate`, 11 languages) |
| **`🎓 Academic`** | Objective, formal scholarly register (`academic`) |
| **`✨ Ask Lektor…`** | Prompts for a 1-line custom instruction (e.g. *"turn into 3 bullets"*), URL-encoded safely and filtered by Lektor's OWASP LLM01 guard |

After Lektor finishes, a native scrollable **`Lektor Preview — Tap OK to Copy`** alert displays the complete result right over your active app:
- Tap **`OK`** → copies the polished text to your clipboard (ready to paste).
- Tap **`Cancel`** → aborts and leaves your original clipboard untouched.

---

## Fastest Ways to Trigger Anywhere on iPhone / iPad

The shortcut uses Apple's native *"Receive Text from Share Sheet — if no input, Get Clipboard"* and coerces input via **`Get Text from Input`** (`is.workflow.actions.detect.text`), so **iOS Live Text** (copying text directly out of Photos, Camera, or screenshots) and **Rich Text** from Mail/Safari work cleanly out of the box alongside plain text. *(If you imported an older version before Live Text coercion was added, re-download the updated `.shortcut` above — and updating your Lektor Gateway also adds server-side `bplist00` / RTF / UTF-16 pasteboard decoding.)*

1. **Share Sheet (Zero Manual Copy):** In Mail, Notes, or Safari, highlight text → tap **Share… → Lektor** → preview → tap **OK** → Paste.
2. **Action Button (Fastest on iPhone 15 Pro / 16+):** **Settings → Action Button → Shortcut → Lektor** *(or **`Lektor-Quick-Fix`** to skip the menu for instant 1-tap grammar fixes)*. In WhatsApp/iMessage: Copy text → press Action Button → pick mode → **OK** → Paste.
3. **Back Tap (All iPhones):** **Settings → Accessibility → Touch → Back Tap → Double Tap → Lektor** *(or **`Lektor-Quick-Fix`**)*. Copy text → double-tap the back of your phone → pick mode → **OK** → Paste.
4. **Control Center (iOS 18+):** Swipe down Control Center → **`+`** → add a **Shortcut** tile mapped to **Lektor** (great if you use a thick phone case).

---

## Sharing Safely With Family Devices

- **Recommended:** Send them the **zero-secret** [`Lektor.shortcut`](https://github.com/Bostame/lektor/raw/main/clients/ios-shortcuts/Lektor.shortcut) link so they enter their URL & key locally during setup — **or** AirDrop your configured shortcut directly between family iPhones.
- **Security Tip:** Never share a configured shortcut via a public *"Copy iCloud Link"* because your configured copy contains your private `LEKTOR_API_KEY`.

---

## Network Access & Connectivity Check

- **HTTPS Edge Proxy (Recommended for 24/7 cellular access):** Host Lektor Gateway behind TLS 1.2/1.3 Nginx/Caddy on port `443` with your 256-bit `LEKTOR_API_KEY`.
- **WireGuard On-Demand (Private LAN/VPN):** Open **WireGuard** on iPhone → tap your tunnel → **Edit** → enable **On-Demand Activation** (Cellular & Wi-Fi).
- **Quick Host Helper:** Print your local/LAN gateway URL and test connectivity with:
  ```bash
  make ios-setup
  ./clients/ios-shortcuts/test-curl.sh http://127.0.0.1:8090 your-lektor-api-key
  ```
