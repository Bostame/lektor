#!/usr/bin/env python3
"""Benchmark Lektor across any provider (Local Ollama/MLX, Self-Hosted, or Cloud API).

Usage:
    gateway/.venv/bin/python scripts/benchmark.py --url http://127.0.0.1:8090 --api-key <KEY>
    gateway/.venv/bin/python scripts/benchmark.py --direct --url http://127.0.0.1:11434/v1 --model qwen2.5:7b-instruct
"""

from __future__ import annotations

import argparse
import os
import statistics
import sys
import time
from pathlib import Path

import httpx

CASES = [
    (
        "EN Fix",
        "fix_grammar",
        "en",
        "auto",
        "I has went to the meeting yesterday and we discuss about alot of topics.",
    ),
    (
        "EN Rephrase",
        "rephrase",
        "en",
        "auto",
        "In my opinion we basically need to make the app simpler so normal people can use it.",
    ),
    (
        "DE Formal (Sie)",
        "professional",
        "de",
        "formal",
        "hallo, kannst du mir bis morgen die neuen zahlen schicken? danke im vorraus.",
    ),
    (
        "DE Casual (du)",
        "casual",
        "de",
        "informal",
        "hey, ich bin heute ein bischen spaeter da weil mein zug verspaetung hat.",
    ),
]


def _load_dotenv_key() -> str:
    env_path = Path(__file__).resolve().parent.parent / ".env"
    if not env_path.exists():
        return ""
    for line in env_path.read_text(encoding="utf-8").splitlines():
        if line.startswith("LEKTOR_API_KEY="):
            return line.split("=", 1)[1].strip()
    return ""


def main() -> int:
    parser = argparse.ArgumentParser(description="Benchmark Lektor EN + DE latency & output.")
    parser.add_argument("--url", default="http://127.0.0.1:8090", help="Gateway or OpenAI-compat URL")
    parser.add_argument("--api-key", default=os.getenv("LEKTOR_API_KEY") or _load_dotenv_key())
    parser.add_argument("--provider", default=None, help="Gateway provider override (e.g. self-hosted, gemini)")
    parser.add_argument("--direct", action="store_true", help="Call /chat/completions directly (Ollama/MLX/LM Studio)")
    parser.add_argument("--model", default="qwen2.5:7b-instruct", help="Model name for --direct mode")
    args = parser.parse_args()

    base = args.url.rstrip("/")
    headers = {"Content-Type": "application/json"}
    if args.api_key:
        headers["Authorization"] = f"Bearer {args.api_key}"

    latencies: list[int] = []
    print(f"\nLektor Benchmark — {base} ({'direct:' + args.model if args.direct else 'gateway'})\n")
    print(f"{'Case':<18} {'Status':<8} {'Latency':<10} Output")
    print("-" * 92)

    with httpx.Client(timeout=30.0) as client:
        for label, mode, lang, formality, text in CASES:
            t0 = time.perf_counter()
            try:
                if args.direct:
                    resp = client.post(
                        f"{base}/chat/completions",
                        headers=headers,
                        json={
                            "model": args.model,
                            "temperature": 0.1 if mode == "fix_grammar" else 0.3,
                            "messages": [
                                {
                                    "role": "system",
                                    "content": (
                                        f"You are Lektor. Mode: {mode}. Language: {lang}. "
                                        f"Formality: {formality}. Return ONLY the rewritten text."
                                    ),
                                },
                                {"role": "user", "content": text},
                            ],
                        },
                    )
                    ms = int((time.perf_counter() - t0) * 1000)
                    out = (
                        resp.json()["choices"][0]["message"]["content"].strip().replace("\n", " ")
                        if resp.status_code == 200
                        else resp.text[:60]
                    )
                else:
                    body: dict[str, object] = {
                        "text": text,
                        "mode": mode,
                        "language": lang,
                        "formality": formality,
                    }
                    if args.provider:
                        body["provider"] = args.provider
                    resp = client.post(f"{base}/v1/rewrite", headers=headers, json=body)
                    ms = int((time.perf_counter() - t0) * 1000)
                    out = (
                        resp.json().get("rewritten_text", "").replace("\n", " ")
                        if resp.status_code == 200
                        else resp.text[:60]
                    )
                if resp.status_code == 200:
                    latencies.append(ms)
                preview = (out[:62] + "…") if len(out) > 63 else out
                print(f"{label:<18} {resp.status_code:<8} {ms:>5} ms   {preview}")
            except httpx.HTTPError as exc:
                print(f"{label:<18} ERROR    -          {exc}")

    if latencies:
        avg = int(statistics.mean(latencies))
        p50 = int(statistics.median(latencies))
        print("-" * 92)
        print(f"Summary: {len(latencies)}/{len(CASES)} succeeded | median: {p50} ms | avg: {avg} ms\n")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
