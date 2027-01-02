# Running Lektor with a Local Model on Your Computer

Lektor is designed to work **100% offline** with local LLMs running on your own computer — zero cloud API keys, zero subscriptions, and zero text leaving your machine.

---

## 1. Choose a Local Model Runtime

Any runtime exposing an **OpenAI-compatible `/v1/chat/completions` API** works out of the box:

| Runtime | Default Base URL | Best For |
| --- | --- | --- |
| **Ollama** | `http://127.0.0.1:11434/v1` | Simplest CLI & background daemon (macOS, Linux, Windows) |
| **LM Studio** | `http://127.0.0.1:1234/v1` | Visual GUI model downloader & local server |
| **Apple MLX (`mlx_lm.server`)** | `http://127.0.0.1:8080/v1` | Blazing-fast native Apple Silicon inference on laptops |
| **llama.cpp (`llama-server`)** | `http://127.0.0.1:8080/v1` | Maximum portability & minimal memory footprint |

> **Tip:** Select **`Local Ollama (Laptop)`** or **`Custom Server / API`** inside `Lektor.app` or the Browser Extension — paste any local Base URL and model name, with zero terminal or gateway required.

---

## 2. Recommended Models (English & German)

Choose based on your computer's unified memory / GPU VRAM:

| Available RAM / VRAM | Recommended Model | Strengths |
| --- | --- | --- |
| **8 GB** | `qwen2.5:7b-instruct` or `gemma3:4b` | Fast (< 1 s), strong English + reliable German grammar |
| **16 GB** | `qwen2.5:14b-instruct` or `gemma3:12b` | Near-frontier German (`Sie`/`du`, commas) & English rephrasing |
| **32+ GB** | `qwen2.5:32b-instruct` or `mistral-small` | Editorial-grade rewrites & academic prose |

### Example with Ollama
```bash
# Install Ollama from https://ollama.com, then pull a model:
ollama pull qwen2.5:7b-instruct

# Verify the local OpenAI-compatible API is listening:
curl http://127.0.0.1:11434/v1/models
```

---

## 3. Connect Your Local Model to Lektor

### Option A — Zero-Terminal Direct Mode (Easiest, No Gateway Required)
1. **In `Lektor.app` (macOS):**
   - Open Settings (**⚙️**) → **Connection Mode:** `Direct AI Key (No Terminal)`.
   - **AI Provider:** `Local Ollama` (works for LM Studio / `llama-server` too — just paste the URL).
   - **URL:** `http://127.0.0.1:11434/v1` (or `http://127.0.0.1:1234/v1` for LM Studio).
   - **Model:** `qwen2.5:7b-instruct`.
2. **In the Browser Extension (Chrome / Brave / Edge / Arc / Firefox):**
   - Click the **Lektor** icon → **Connection Mode:** `Direct AI Key`.
   - **AI Provider:** `Local Ollama` → **Model:** `qwen2.5:7b-instruct` → **Save**.
   - *(Note for Ollama + Browser Extension: Ollama blocks `chrome-extension://` and `moz-extension://` origins with HTTP 403 by default. Start Ollama with `OLLAMA_ORIGINS="chrome-extension://*,moz-extension://*,http://localhost*,http://127.0.0.1*" ollama serve`, or on macOS run `launchctl setenv OLLAMA_ORIGINS "chrome-extension://*,moz-extension://*"` — or connect via Lektor Gateway which needs no CORS changes.)*

### Option B — Via Lektor Gateway (Recommended if Using iOS Shortcuts or MCP)
Edit `.env` in the repository root:
```env
LEKTOR_DEFAULT_PROVIDER=homelab
LEKTOR_LLM_BASE_URL=http://127.0.0.1:11434/v1
LEKTOR_LLM_API_KEY=ollama
LEKTOR_LLM_MODEL=qwen2.5:7b-instruct
```
Start the gateway (`make gateway-dev` or `make gateway-service-install`), and all clients (`Lektor.app`, Browser, iOS Shortcuts, and MCP agents) share your local model automatically.

---

## 4. Benchmark Your Local Model (EN + DE Latency)
Compare your local laptop model against Gemini or your homelab using the built-in benchmark:
```bash
# Benchmark via Lektor Gateway:
make benchmark

# Benchmark directly against local Ollama / LM Studio / MLX:
gateway/.venv/bin/python scripts/benchmark.py --direct --url http://127.0.0.1:11434/v1 --model qwen2.5:7b-instruct
```

### Reference Benchmark (EN + DE, 4 Cases)
Measured with `scripts/benchmark.py` on an **Apple Silicon laptop (18 GB unified memory)** running Ollama `0.40.21` vs. Cloud API:

| Provider / Mode | EN Fix | EN Rephrase | DE Formal (`Sie`) | DE Casual (`du`) | Median | Privacy |
| --- | --- | --- | --- | --- | --- | --- |
| **Local `qwen2.5:7b-instruct` (Direct, warm)** | `551 ms` | `648 ms` | `921 ms` | `821 ms` | **`734 ms`** | 100% offline |
| **Local `qwen2.5:7b-instruct` (via Gateway)** | `1,130 ms` | `1,097 ms` | `1,765 ms` | `1,159 ms` | **`1,144 ms`** | 100% offline |
| **Cloud `gemini-3.5-flash-lite` (via Gateway)** | `662 ms` | `570 ms` | `1,488 ms` | `1,016 ms` | **`839 ms`** | Cloud API |

> **Battery / RAM Tip:** Ollama automatically unloads idle models from RAM after 5 minutes (`OLLAMA_KEEP_ALIVE=5m`). If you only want to run Ollama on demand, start it manually with `ollama serve` instead of enabling `brew services start ollama`.

---

## 5. Removing Models & Uninstalling Ollama
Because Lektor never bundles or silently installs Ollama, removing models or uninstalling Ollama leaves zero leftover files from Lektor:

- **Delete a downloaded model (reclaim 1.9–4.7 GB disk space):**
  ```bash
  ollama rm qwen2.5:3b
  # or:
  ollama rm qwen2.5:7b-instruct
  ```
- **Uninstall Ollama completely:**
  - **macOS:** Quit Ollama, move `Ollama.app` to Trash (or run `brew uninstall --cask ollama`), and optionally remove `~/.ollama`.
  - **Windows:** Open **Settings → Apps → Installed apps → Ollama → Uninstall** (or run `winget uninstall Ollama.Ollama`), and optionally remove `%USERPROFILE%\.ollama`.
  - **Linux:** Stop the `ollama` service (`sudo systemctl disable --now ollama`), remove `/usr/local/bin/ollama`, and optionally remove `~/.ollama` and `/usr/share/ollama`.
