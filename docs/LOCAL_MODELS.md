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
   - *(Note for Ollama + Browser Extension: if Ollama blocks extension origins, set `OLLAMA_ORIGINS="*"` in your Ollama environment.)*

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
