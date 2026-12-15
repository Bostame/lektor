# Lektor for iOS / iPadOS (Apple Shortcuts + WireGuard)

Because many **iOS / iPadOS** devices do not include Apple Intelligence Writing Tools — and iOS custom keyboards require 7-day re-signing without a paid Apple Developer account — **Apple Shortcuts** is the cleanest, zero-maintenance way to use Lektor in *any* mobile app (WhatsApp, Mail, Slack, Notes, Safari).

Because Lektor exposes a dedicated **`POST /v1/rewrite/plain`** endpoint that returns pure `text/plain`, your Shortcut requires **zero JSON parsing** — just **3 actions**.

## Quickest Way: Print Copy-Paste Values From Your Host
Run this from your Mac / Linux host running Lektor Gateway:
```bash
make ios-setup
# Or pass a custom WireGuard / Homelab IP:
./clients/ios-shortcuts/print-setup.sh 10.8.0.1
```
It prints your exact host URL (`http://<LAN_OR_WG_IP>:8090/v1/rewrite/plain?...`) and `Authorization: Bearer ...` header ready to paste into Apple Shortcuts.

---

## Step 1: WireGuard On-Demand (Optional — For Homelab Use)
1. Open the **WireGuard** app on your iPhone or iPad → tap your homelab tunnel → **Edit**.
2. Under **On-Demand Activation**, toggle **Cellular** and **Wi-Fi** (exclude your home Wi-Fi SSID if desired).
3. Now your device automatically reaches your homelab gateway (e.g., `http://10.8.0.1:8090`) anywhere in the world.

*(Tip: While testing locally on your laptop before deploying to a homelab, point the Shortcut to your laptop's Wi-Fi LAN IP printed by `make ios-setup`.)*

---

## Step 2: Create One Multi-Action "Lektor" Shortcut (All Modes via Menu)

Open the **Shortcuts** app on your iPhone or iPad → tap **`+`** → name it **Lektor** (tap `ⓘ` → enable **Show in Share Sheet**, accepting **Text**):

1. **Action 1 — Get Input (works for both Share Sheet & Back Tap):**
   - **If** `Shortcut Input` *has any value* → **Set Variable** `Draft` to `Shortcut Input`
   - **Otherwise** → **Get Clipboard** → **Set Variable** `Draft` to `Clipboard`
   - *(If you only use Back Tap, you can skip the `If` and just use **Get Clipboard**.)*
2. **Action 2 — Choose from Menu** (Prompt: `Lektor`), adding one **Text** action inside each option:
   - **Fix** → `fix_grammar&formality=auto`
   - **Rephrase** → `rephrase&formality=auto`
   - **Clarity** → `improve_clarity&formality=auto`
   - **Concise** → `concise&formality=auto`
   - **Formal (Sie)** → `professional&formality=formal`
   - **Casual (du)** → `casual&formality=informal`
   - **Translate (EN ⇄ DE)** → `translate&formality=auto`
   - **Academic** *(optional)* → `academic&formality=auto`
   - **Ask Lektor…** *(custom instruction)* → **Ask for Input** (Text) → **URL Encode** → Text: `rephrase&formality=auto&instruction=` + `URL Encoded Text`
3. **Action 3 — Get Contents of URL** *(placed **after** `End Menu`)*:
   - **URL:** `https://<YOUR_GATEWAY_HOST>/v1/rewrite/plain?mode=` + **`Menu Result`** + `&language=auto`
     - *Tip:* Add `&provider=self-hosted` (or `gemini`, `deepl`, `mistral`, `claude`, `openai`) to force a specific backend.
   - **Method:** `POST`
   - **Headers:**
     - `Authorization`: `Bearer <YOUR_LEKTOR_API_KEY>`
     - `Content-Type`: `text/plain`
   - **Request Body:** `File` → select `Shortcut Input` *(set "If there's no input" to **Get Clipboard** at the top of the shortcut so both Share Sheet & Back Tap work with zero `If` blocks!)*.
4. **Action 4 — Preview Before Pasting (`Show Alert`):**
   - **Title:** `Lektor Preview — Tap OK to Copy`
   - **Message:** `Contents of URL`
   - **Show Cancel Button:** ON *(tapping **Cancel** keeps your original clipboard untouched!)*
5. **Action 5 — Copy to Clipboard** (`Contents of URL`).

> **Sharing with family devices (e.g. another iPhone):** Long-press your finished **Lektor** shortcut → **Share → AirDrop** directly (avoid public iCloud links since the shortcut contains your private Bearer token). On iPhone 15 Pro / 16+, you can also bind **Lektor** directly to the physical **Action Button**.

---

## Step 3: Trigger Effortlessly Anywhere
* **Share Sheet:** Select text in any app → tap **Share…** → **Lektor Fix** → paste (`⌘V` / Paste).
* **Back Tap (Fastest):** Settings → Accessibility → Touch → **Back Tap** → **Double Tap** → choose **Lektor Fix** (copy text, double-tap the back of your iPhone, paste!).

---

## Verify Connectivity Before Setting Up iOS
Run the included test script from your host:
```bash
./clients/ios-shortcuts/test-curl.sh http://127.0.0.1:8090 your-lektor-api-key
```
