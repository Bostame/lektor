# Lektor for iOS / iPadOS (Apple Shortcuts + WireGuard)

Because **iOS / iPadOS** does not include Apple Intelligence Writing Tools — and iOS custom keyboards require 7-day re-signing without an Apple Developer account — **Apple Shortcuts** is the cleanest, zero-maintenance way to use Lektor in *any* iPhone app (WhatsApp, Mail, Slack, Notes, Safari).

Because Lektor exposes a dedicated **`POST /v1/rewrite/plain`** endpoint that returns pure `text/plain`, your Shortcut requires **zero JSON parsing** — just **3 actions**.

---

## Step 1: WireGuard On-Demand (For Homelab Use)
1. Open the **WireGuard** app on your iOS / iPadOS → tap your homelab tunnel → **Edit**.
2. Under **On-Demand Activation**, toggle **Cellular** and **Wi-Fi** (exclude your home Wi-Fi SSID if desired).
3. Now your iPhone automatically reaches your homelab gateway (e.g., `http://10.8.0.1:8090`) anywhere in the world.

*(Tip: While testing locally on your laptop before deploying to your homelab, point the Shortcut to your host's LAN IP, e.g., `http://192.168.1.42:8090`.)*

---

## Step 2: Create the "Lektor Rewrite" Shortcut (3 Actions)

Open the **Shortcuts** app on your iOS / iPadOS → tap **`+`** → name it **Lektor Fix** (and enable **Show in Share Sheet** under the `ⓘ` info button, accepting **Text**):

1. **Action 1 — Get Input:**
   - If using via **Share Sheet**: `Shortcut Input` is already available.
   - *(Optional fallback for Back Tap)*: Add **Get Clipboard** if `Shortcut Input` has no value.
2. **Action 2 — Get Contents of URL:**
   - **URL:** `http://<YOUR_GATEWAY_IP>:8090/v1/rewrite/plain?mode=fix_grammar&language=auto&formality=auto`
     - *Tip:* Swap `mode=` to `professional`, `concise`, `improve_clarity`, or `casual`.
     - *Tip:* Add `&provider=gemini` (or `homelab`, `mistral`, `claude`, `openai`) to force a specific AI backend!
     - *Tip:* For German emails, add `&language=de&formality=formal` (`Sie`) or `&formality=informal` (`du`).
   - **Method:** `POST`
   - **Headers:**
     - `Authorization`: `Bearer <YOUR_LEKTOR_API_KEY>`
     - `Content-Type`: `text/plain`
   - **Request Body:** `File` → select `Shortcut Input` (or `Clipboard`).
3. **Action 3 — Copy to Clipboard** (and optionally **Show Notification** `"Lektor: Ready to paste"`):
   - Input: `Contents of URL`.

---

## Step 3: Trigger Effortlessly Anywhere
* **Share Sheet:** Select text in any app → tap **Share…** → **Lektor Fix** → paste (`⌘V` / Paste).
* **Back Tap (Fastest):** Settings → Accessibility → Touch → **Back Tap** → **Double Tap** → choose **Lektor Fix** (copy text, double-tap the back of your iOS / iPadOS, paste!).

---

## Verify Connectivity Before Setting Up iOS
Run the included test script from your Mac:
```bash
chmod +x clients/ios-shortcuts/test-curl.sh
./clients/ios-shortcuts/test-curl.sh http://127.0.0.1:8090 your-lektor-api-key
```
