#!/usr/bin/env python3
"""Render pixel-exact Chrome Web Store, Firefox AMO & Edge Add-ons PNG assets via headless Chrome."""
from __future__ import annotations

import base64
import pathlib
import shutil
import struct
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "clients" / "browser" / "store-assets"
SITE_ASSETS_DIR = ROOT / "site" / "assets"
ICON_PATH = ROOT / "clients" / "browser" / "icons" / "icon-128.png"
CHROME_BINS = [
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
    "google-chrome",
    "chromium",
]


def find_chrome() -> str:
    for candidate in CHROME_BINS:
        if pathlib.Path(candidate).exists():
            return candidate
        resolved = shutil.which(candidate)
        if resolved:
            return resolved
    raise RuntimeError("No local Chrome/Brave binary found for store asset rendering.")


def icon_data_uri() -> str:
    b64 = base64.b64encode(ICON_PATH.read_bytes()).decode("ascii")
    return f"data:image/png;base64,{b64}"


BASE_CSS = """
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 100%; height: 100%; overflow: hidden;
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", "Segoe UI", sans-serif;
  background: radial-gradient(circle at 18% 12%, #182328 0%, #0f1216 55%, #0b0d10 100%);
  color: #f4f5f7;
  -webkit-font-smoothing: antialiased;
}
.canvas {
  width: 100%; height: 100%;
  display: grid; grid-template-columns: 440px 1fr;
  align-items: center; gap: 48px; padding: 56px 64px;
  position: relative;
}
.canvas::before {
  content: ""; position: absolute; right: -120px; top: -120px;
  width: 520px; height: 520px; border-radius: 50%;
  background: radial-gradient(circle, rgba(13, 148, 136, 0.22), transparent 68%);
  pointer-events: none;
}
.left { display: flex; flex-direction: column; gap: 18px; z-index: 2; }
.brand-chip {
  display: inline-flex; align-items: center; gap: 10px;
  width: fit-content; padding: 6px 12px 6px 8px;
  border-radius: 10px; background: rgba(255,255,255,0.055);
  border: 1px solid rgba(255,255,255,0.10);
  font-size: 14px; font-weight: 650; letter-spacing: -0.01em;
}
.brand-chip img { width: 22px; height: 22px; border-radius: 6px; }
.kicker {
  font-size: 12px; font-weight: 700; letter-spacing: 0.09em;
  text-transform: uppercase; color: #2dd4bf;
}
h1 {
  font-size: 40px; line-height: 1.1; font-weight: 720;
  letter-spacing: -0.03em; color: #f8fafc;
}
.lead {
  font-size: 16.5px; line-height: 1.55; color: #9ca3af; max-width: 400px;
}
.badges { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 6px; }
.badge {
  font-size: 12.5px; font-weight: 560; color: #e2e8f0;
  background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.10);
  padding: 6px 11px; border-radius: 7px;
}
.badge.teal {
  color: #2dd4bf; background: rgba(13, 148, 136, 0.16);
  border-color: rgba(13, 148, 136, 0.35);
}
.stage {
  position: relative; z-index: 2;
  display: flex; align-items: center; justify-content: center;
}
.window {
  width: 100%; border-radius: 16px; overflow: hidden;
  border: 1px solid rgba(255,255,255,0.12);
  box-shadow: 0 30px 70px rgba(0,0,0,0.58);
}
.hud {
  width: 600px; border-radius: 14px; padding: 18px;
  background: rgba(20, 22, 26, 0.975);
  border: 1px solid rgba(255,255,255,0.13);
  box-shadow: 0 28px 66px rgba(0,0,0,0.62), inset 0 1px 0 rgba(255,255,255,0.06);
}
.hud-top { display: flex; align-items: center; justify-content: space-between; margin-bottom: 13px; }
.hud-brand { display: inline-flex; align-items: center; gap: 8px; font-weight: 700; font-size: 15px; }
.hud-brand img { width: 20px; height: 20px; border-radius: 5px; }
.meta {
  font-size: 11.5px; color: #a1a7b3; background: rgba(255,255,255,0.06);
  border: 1px solid rgba(255,255,255,0.10); padding: 3px 9px; border-radius: 6px;
}
.pillars {
  display: grid; grid-template-columns: repeat(3, 1fr); gap: 4px; padding: 3.5px;
  background: rgba(255,255,255,0.045); border: 1px solid rgba(255,255,255,0.08);
  border-radius: 10px; margin-bottom: 11px;
}
.pillar {
  text-align: center; padding: 8px 6px; border-radius: 7.5px;
  font-size: 13px; font-weight: 560; color: #9ca3af;
}
.pillar.active {
  background: rgba(255,255,255,0.12); color: #f8fafc;
  border: 1px solid rgba(255,255,255,0.13); font-weight: 630;
}
.pillar.active span { color: #2dd4bf; }
.substrip {
  display: grid; grid-template-columns: repeat(6, 1fr); gap: 3px; padding: 3px;
  background: rgba(255,255,255,0.04); border-radius: 8px; margin-bottom: 7px;
}
.sub { text-align: center; padding: 5px 4px; font-size: 12px; color: #9ca3af; border-radius: 6px; }
.sub.active { background: rgba(255,255,255,0.13); color: #fff; font-weight: 600; }
.inst {
  display: flex; align-items: center; justify-content: space-between; gap: 8px;
  height: 34px; padding: 0 6px 0 11px; border-radius: 7px; margin-bottom: 12px;
  background: rgba(255,255,255,0.05); border: 1px solid rgba(13, 148, 136, 0.45);
  font-size: 13px; color: #f4f5f7;
}
.run-btn {
  background: rgba(13, 148, 136, 0.24); color: #2dd4bf;
  padding: 4px 10px; border-radius: 5px; font-size: 11.5px; font-weight: 650;
}
.diff-box {
  background: rgba(255,255,255,0.045); border: 1px solid rgba(255,255,255,0.085);
  border-radius: 10px; padding: 15px 16px; font-size: 15px; line-height: 1.62;
  color: #f1f5f9; margin-bottom: 13px;
}
.del {
  background: rgba(248, 113, 113, 0.16); color: #fca5a5;
  text-decoration: line-through; padding: 1px 4px; border-radius: 4px;
}
.ins {
  background: rgba(52, 211, 153, 0.16); color: #6ee7b7;
  font-weight: 600; padding: 1px 4px; border-radius: 4px;
}
.foot-row { display: flex; align-items: center; justify-content: space-between; }
.btn-row { display: flex; gap: 8px; }
.btn-primary {
  background: #0d9488; color: #fff; font-weight: 600; font-size: 13px;
  padding: 8px 15px; border-radius: 8px; border: 1px solid rgba(255,255,255,0.14);
}
.btn-sec {
  background: rgba(255,255,255,0.08); color: #f4f5f7; font-weight: 560; font-size: 13px;
  padding: 8px 14px; border-radius: 8px; border: 1px solid rgba(255,255,255,0.12);
}
.seg {
  display: inline-flex; gap: 2px; padding: 2px; border-radius: 7px;
  background: rgba(255,255,255,0.05); border: 1px solid rgba(255,255,255,0.09);
  font-size: 12px;
}
.seg span { padding: 4px 10px; border-radius: 5px; color: #9ca3af; }
.seg span.active { background: rgba(255,255,255,0.14); color: #fff; font-weight: 600; }
"""


def shot_01(icon: str) -> str:
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .mail {{ background: #ffffff; color: #18181b; width: 650px; min-height: 490px; position: relative; }}
    .mail-head {{ background: #f3f6fc; padding: 14px 20px; font-weight: 650; font-size: 15px; color: #1e293b; border-bottom: 1px solid #e2e8f0; }}
    .mail-meta {{ padding: 11px 20px; border-bottom: 1px solid #f1f5f9; font-size: 14px; color: #64748b; }}
    .mail-body {{ padding: 22px 22px 150px; font-size: 18px; line-height: 1.75; color: #18181b; position: relative; }}
    .w {{ position: relative; display: inline-block; }}
    .w.hl {{ background: rgba(245, 158, 11, 0.16); border-radius: 4px; padding: 0 3px; margin: 0 -3px; }}
    .u-gr {{ border-bottom: 2.5px solid #f59e0b; padding-bottom: 1px; }}
    .u-sp {{ border-bottom: 2.5px solid #ef4444; padding-bottom: 1px; }}
    .wf-card {{
      position: absolute; top: 66px; left: 50px; width: 218px; padding: 10px 11px;
      border-radius: 11px; background: rgba(20,22,26,0.97); color: #f4f5f7;
      border: 1px solid rgba(255,255,255,0.14); box-shadow: 0 16px 36px rgba(0,0,0,0.42);
    }}
    .wf-head {{ display: flex; align-items: center; gap: 7px; font-size: 11.5px; color: #9ca3af; font-weight: 600; margin-bottom: 8px; }}
    .wf-dot {{ width: 7px; height: 7px; border-radius: 50%; background: #f59e0b; }}
    .wf-btn {{
      display: flex; align-items: center; justify-content: space-between;
      background: #0d9488; color: #fff; font-weight: 650; font-size: 14px;
      padding: 7px 12px; border-radius: 7px;
    }}
    .wf-orig {{ font-size: 12px; opacity: 0.8; text-decoration: line-through; font-weight: 500; }}
    .pv-card {{
      position: absolute; right: 20px; bottom: 64px; width: 328px; padding: 13px;
      border-radius: 12px; background: rgba(20,22,26,0.97); color: #f4f5f7;
      border: 1px solid rgba(255,255,255,0.13); box-shadow: 0 20px 44px rgba(0,0,0,0.45);
    }}
    .pv-head {{ font-size: 12px; font-weight: 650; color: #e2e8f0; margin-bottom: 9px; }}
    .pv-chips {{ display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 11px; }}
    .pv-chip {{
      font-size: 12px; padding: 4px 8px; border-radius: 7px;
      background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.10);
    }}
    .pv-actions {{ display: flex; justify-content: space-between; gap: 8px; }}
    .corner-pill {{
      position: absolute; right: 20px; bottom: 18px;
      display: inline-flex; align-items: center; gap: 7px; padding: 6px 11px;
      border-radius: 9px; background: rgba(20,22,26,0.96); color: #34d399;
      font-weight: 650; font-size: 13px; border: 1px solid rgba(255,255,255,0.15);
      box-shadow: 0 8px 22px rgba(0,0,0,0.34);
    }}
    .corner-pill img {{ width: 18px; height: 18px; border-radius: 4px; }}
    </style></head><body>
    <div class="canvas">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor</span></div>
        <div class="kicker">OFFLINE HARPER WASM · ~4 MS</div>
        <h1>Instant grammar &amp; inline underlines.</h1>
        <p class="lead">Clean flat editorial bars highlight spelling &amp; grammar right inside Gmail, GitHub, Slack, and Notion — 100% offline with zero server required.</p>
        <div class="badges">
          <span class="badge teal">0 ms + Harper WASM</span>
          <span class="badge">Zero DOM Mutation</span>
          <span class="badge">1-Click Hover Fix</span>
        </div>
      </div>
      <div class="stage">
        <div class="window mail">
          <div class="mail-head">New Message</div>
          <div class="mail-meta">To: sarah@company.com</div>
          <div class="mail-meta">Subject: Release checklist</div>
          <div class="mail-body">
            We <span class="w hl u-gr">uses</span> <span class="w u-sp">recieve</span> <span class="w u-gr">a</span> apple and it <span class="w u-sp">dont</span> work.
            <div class="wf-card">
              <div class="wf-head"><span class="wf-dot"></span><span>Grammar</span></div>
              <div class="wf-btn"><span>use</span><span class="wf-orig">uses</span></div>
            </div>
          </div>
          <div class="pv-card">
            <div class="pv-head">⚡ 4 instant fixes · Local + Harper</div>
            <div class="pv-chips">
              <span class="pv-chip"><span style="color:#fbbf24;text-decoration:line-through">uses</span> → <b style="color:#34d399">use</b></span>
              <span class="pv-chip"><span style="color:#f87171;text-decoration:line-through">recieve</span> → <b style="color:#34d399">receive</b></span>
              <span class="pv-chip"><span style="color:#fbbf24;text-decoration:line-through">a apple</span> → <b style="color:#34d399">an</b></span>
              <span class="pv-chip"><span style="color:#f87171;text-decoration:line-through">dont</span> → <b style="color:#34d399">don't</b></span>
            </div>
            <div class="pv-actions">
              <span class="btn-primary" style="padding:6px 12px;font-size:12px;">Fix All (4)</span>
              <span class="btn-sec" style="padding:6px 12px;font-size:12px;">Open Lektor</span>
            </div>
          </div>
          <div class="corner-pill"><span>Fix (4)</span><img src="{icon}"></div>
        </div>
      </div>
    </div></body></html>"""


def shot_02(icon: str) -> str:
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}</style></head><body>
    <div class="canvas">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor</span></div>
        <div class="kicker">3-PILLAR PROGRESSIVE HUD</div>
        <h1>Rewrite with custom instructions.</h1>
        <p class="lead">Choose Fix, Rewrite (6 styles + 1-line custom instruction), or Translate before spending a single AI token — with instant word-level diffs.</p>
        <div class="badges">
          <span class="badge teal">Ollama · Claude · Gemini</span>
          <span class="badge">Word-Level Diff</span>
          <span class="badge">OWASP LLM01 Guarded</span>
        </div>
      </div>
      <div class="stage">
        <div class="hud">
          <div class="hud-top">
            <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
            <span class="meta">ollama · 685 ms</span>
          </div>
          <div class="pillars">
            <div class="pillar">Fix</div>
            <div class="pillar active"><span>✎</span> Rewrite</div>
            <div class="pillar">⇄ Translate</div>
          </div>
          <div class="substrip">
            <div class="sub">Rephrase</div>
            <div class="sub">Clarity</div>
            <div class="sub">Concise</div>
            <div class="sub active">Formal</div>
            <div class="sub">Casual</div>
            <div class="sub">Academic</div>
          </div>
          <div class="inst">
            <span>💬 make this 3 bullet points</span>
            <span class="run-btn">Run</span>
          </div>
          <div class="diff-box">
            Hi Sarah, thanks for joining the call earlier.<br><br>
            - <span class="ins">Finalize the deployment checklist by Thursday</span><br>
            - <span class="ins">Migrate the database backups to Proxmox over the weekend</span><br>
            - <span class="ins">Send the release notes to the team on Monday morning</span><br><br>
            Best regards, Alex
          </div>
          <div class="foot-row">
            <div class="btn-row">
              <span class="btn-primary">Accept (Replace)</span>
              <span class="btn-sec">Copy</span>
            </div>
            <div class="seg"><span class="active">Diff</span><span>Clean</span></div>
          </div>
        </div>
      </div>
    </div></body></html>"""


def shot_03(icon: str) -> str:
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .util-row {{ display: flex; justify-content: space-between; margin-bottom: 12px; }}
    .pg {{
      display: inline-flex; gap: 3px; padding: 3px; border-radius: 7px;
      background: rgba(255,255,255,0.05); border: 1px solid rgba(255,255,255,0.09);
      font-size: 12px;
    }}
    .pg span {{ padding: 4px 10px; border-radius: 5px; color: #9ca3af; font-weight: 550; }}
    .pg span.active {{ background: rgba(255,255,255,0.14); color: #fff; font-weight: 620; }}
    </style></head><body>
    <div class="canvas">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor</span></div>
        <div class="kicker">BILINGUAL ENGLISH ⇄ GERMAN</div>
        <h1>Smart German Sie / du control.</h1>
        <p class="lead">Translate effortlessly between English and German with explicit Formal (Sie) or Casual (du) register — while writing modes stay strictly same-language locked.</p>
        <div class="badges">
          <span class="badge teal">Formal (Sie) · Casual (du)</span>
          <span class="badge">Neue Rechtschreibung</span>
          <span class="badge">Same-Language Lock</span>
        </div>
      </div>
      <div class="stage">
        <div class="hud">
          <div class="hud-top">
            <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
            <span class="meta">ollama · 540 ms</span>
          </div>
          <div class="pillars">
            <div class="pillar">Fix</div>
            <div class="pillar">Rewrite</div>
            <div class="pillar active"><span>⇄</span> Translate</div>
          </div>
          <div class="util-row">
            <div class="pg"><span>Auto</span><span>EN</span><span class="active">DE</span></div>
            <div class="pg"><span>Auto</span><span class="active">Formal (Sie)</span><span>Casual (du)</span></div>
          </div>
          <div class="diff-box" style="margin-bottom:10px;color:#9ca3af;font-size:13.5px;">
            <div style="font-size:11px;text-transform:uppercase;letter-spacing:0.06em;margin-bottom:5px;color:#6b7280;">Source (EN)</div>
            Could you please send me the updated deployment checklist before Thursday?
          </div>
          <div class="diff-box">
            <div style="font-size:11px;text-transform:uppercase;letter-spacing:0.06em;margin-bottom:5px;color:#2dd4bf;">Translation (DE · Sie)</div>
            Könnten Sie mir bitte die aktualisierte Deployment-Checkliste bis Donnerstag zusenden?
          </div>
          <div class="foot-row">
            <div class="btn-row">
              <span class="btn-primary">Accept (Replace)</span>
              <span class="btn-sec">Copy</span>
            </div>
            <div class="seg"><span>Diff</span><span class="active">Clean</span></div>
          </div>
        </div>
      </div>
    </div></body></html>"""


def shot_04(icon: str) -> str:
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .popup {{
      width: 440px; border-radius: 14px; padding: 18px;
      background: #14161a; border: 1px solid rgba(255,255,255,0.13);
      box-shadow: 0 28px 66px rgba(0,0,0,0.62);
      display: flex; flex-direction: column; gap: 11px;
    }}
    .scard {{
      background: rgba(255,255,255,0.04); border: 1px solid rgba(255,255,255,0.08);
      border-radius: 10px; padding: 13px; display: flex; flex-direction: column; gap: 10px;
    }}
    .skicker {{ font-size: 10px; font-weight: 700; letter-spacing: 0.06em; color: #9ca3af; text-transform: uppercase; }}
    .sfield {{ display: flex; flex-direction: column; gap: 4px; }}
    .slabel {{ font-size: 11px; color: #9ca3af; font-weight: 500; }}
    .sinput {{
      height: 32px; padding: 0 10px; border-radius: 7px; font-size: 12.5px; color: #f4f5f7;
      background: rgba(255,255,255,0.055); border: 1px solid rgba(255,255,255,0.10);
      display: flex; align-items: center; justify-content: space-between;
    }}
    .trow {{ display: flex; align-items: center; justify-content: space-between; gap: 10px; }}
    .ttitle {{ font-size: 12.5px; font-weight: 600; color: #f4f5f7; }}
    .tsub {{ font-size: 11px; color: #9ca3af; }}
    .sw {{ width: 34px; height: 19px; border-radius: 999px; background: #0d9488; position: relative; flex-shrink: 0; }}
    .sw::after {{ content: ""; position: absolute; top: 2px; right: 2px; width: 15px; height: 15px; border-radius: 50%; background: #fff; }}
    .chips {{ display: flex; flex-wrap: wrap; gap: 6px; }}
    .chip {{ font-size: 11.5px; padding: 3px 8px; border-radius: 6px; background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.10); color: #e5e7eb; }}
    </style></head><body>
    <div class="canvas">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor</span></div>
        <div class="kicker">ZERO TELEMETRY · ZERO LOCK-IN</div>
        <h1>Your AI, your glossary, your rules.</h1>
        <p class="lead">Connect local Ollama, LM Studio, Claude, Gemini, OpenAI, Mistral, or your own Gateway. Protect brand terms and auto-recall tone per site (hostname only).</p>
        <div class="badges">
          <span class="badge teal">Apache-2.0 Open Source</span>
          <span class="badge">Hostname-Only Memory</span>
          <span class="badge">No Cloud Account</span>
        </div>
      </div>
      <div class="stage">
        <div class="popup">
          <div style="display:flex;align-items:center;justify-content:space-between;">
            <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
            <span style="font-size:11.5px;color:#9ca3af;">v0.6.9</span>
          </div>
          <div class="scard">
            <div class="skicker">Connection</div>
            <div class="sfield"><span class="slabel">Mode</span><div class="sinput"><span>Direct AI / Local Ollama (No Server)</span><span style="color:#9ca3af;">↕</span></div></div>
            <div class="sfield"><span class="slabel">AI Provider</span><div class="sinput"><span>Local Ollama (qwen2.5:7b-instruct)</span><span style="color:#9ca3af;">↕</span></div></div>
          </div>
          <div class="scard">
            <div class="skicker">Defaults &amp; Personalization</div>
            <div class="sfield"><span class="slabel">Protected Terms (Glossary)</span><div class="sinput"><span>Ollama, WireGuard, Proxmox</span></div></div>
            <div class="trow">
              <div><div class="ttitle">Inline underlines</div><div class="tsub">Clean editorial bars &amp; hover quick-fix</div></div>
              <div class="sw"></div>
            </div>
            <div class="trow">
              <div><div class="ttitle">Remember tone per site</div><div class="tsub">2 sites remembered (hostname only)</div></div>
              <div class="sw"></div>
            </div>
            <div class="chips">
              <span class="chip">mail.google.com · Formal ×</span>
              <span class="chip">app.slack.com · Casual ×</span>
            </div>
          </div>
        </div>
      </div>
    </div></body></html>"""


def shot_05(icon: str) -> str:
    svg_pin = '<svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5.5 2.5h5l-.8 4 2.3 2.3v1.2H4V8.8L6.3 6.5l-.8-4zM8 10v3.8"/></svg>'
    svg_help = '<svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="8" cy="8" r="6"/><path d="M6.3 6.2a1.8 1.8 0 0 1 3.4.6c0 1.2-1.7 1.4-1.7 2.4M8 11.5h.01"/></svg>'
    svg_done = '<svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="8" cy="8" r="6"/><path d="M5.4 8.2l1.8 1.8 3.5-3.8"/></svg>'
    svg_power = '<svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"><path d="M8 2.2v5.2M4.8 4.2a5.2 5.2 0 1 0 6.4 0"/></svg>'
    svg_search = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><circle cx="7" cy="7" r="4.6"/><path d="M10.5 10.5l3.2 3.2"/></svg>'
    svg_shield = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="#34d399" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="M8 1.8l5 2v4.1c0 3.1-2.1 5.3-5 6.3-2.9-1-5-3.2-5-6.3V3.8l5-2z"/><rect x="6" y="7.2" width="4" height="3.2" rx="0.7"/><path d="M6.8 7.2V6a1.2 1.2 0 0 1 2.4 0v1.2"/></svg>'
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .settings-panel {{
      width: 580px; border-radius: 14px; padding: 18px;
      background: rgba(20, 22, 26, 0.975); border: 1px solid rgba(255,255,255,0.13);
      box-shadow: 0 28px 66px rgba(0,0,0,0.62), inset 0 1px 0 rgba(255,255,255,0.06);
      display: flex; flex-direction: column; gap: 12px;
    }}
    .tb-right {{ display: inline-flex; align-items: center; gap: 8px; }}
    .prov-pill {{
      display: inline-flex; align-items: center; gap: 6px; padding: 3px 9px; border-radius: 6px;
      background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.10);
      font-size: 11.5px; font-weight: 560; color: #f4f5f7;
    }}
    .dot-ok {{ width: 6px; height: 6px; border-radius: 50%; background: #34d399; display: inline-block; }}
    .tb-icons {{ display: inline-flex; align-items: center; gap: 9px; color: #9ca3af; padding-left: 8px; border-left: 1px solid rgba(255,255,255,0.10); }}
    .scard {{
      background: rgba(255,255,255,0.04); border: 1px solid rgba(255,255,255,0.08);
      border-radius: 10px; padding: 13px 14px; display: flex; flex-direction: column; gap: 11px;
    }}
    .skicker {{ font-size: 10px; font-weight: 700; letter-spacing: 0.07em; color: #9ca3af; text-transform: uppercase; }}
    .seg3 {{
      display: grid; grid-template-columns: repeat(3, 1fr); gap: 3px; padding: 3px;
      background: rgba(255,255,255,0.04); border: 1px solid rgba(255,255,255,0.08); border-radius: 9px;
    }}
    .seg3 div {{ text-align: center; padding: 6px 4px; border-radius: 7px; font-size: 12px; color: #9ca3af; font-weight: 550; }}
    .seg3 div.active {{ background: rgba(255,255,255,0.12); color: #f8fafc; border: 1px solid rgba(255,255,255,0.13); font-weight: 620; }}
    .seg3 div.active::before {{ content: "• "; color: #2dd4bf; }}
    .sfield {{ display: flex; flex-direction: column; gap: 5px; }}
    .slabel {{ font-size: 11px; color: #9ca3af; font-weight: 500; }}
    .irow {{ display: flex; gap: 8px; align-items: center; }}
    .sinput {{
      height: 31px; padding: 0 10px; border-radius: 8px; font-size: 12.5px; color: #f4f5f7;
      background: rgba(255,255,255,0.055); border: 1px solid rgba(255,255,255,0.11);
      display: flex; align-items: center; justify-content: space-between; flex: 1; min-width: 0;
    }}
    .detect-btn {{
      height: 31px; padding: 0 12px; border-radius: 8px; font-size: 12px; font-weight: 560;
      background: rgba(255,255,255,0.08); border: 1px solid rgba(255,255,255,0.12); color: #f4f5f7;
      display: inline-flex; align-items: center; gap: 6px; white-space: nowrap;
    }}
    .found-row {{ display: flex; align-items: center; gap: 6px; font-size: 11.5px; color: #9ca3af; }}
    .sdiv {{ height: 1px; background: rgba(255,255,255,0.08); }}
    .rhead {{ display: flex; align-items: center; justify-content: space-between; font-size: 12px; font-weight: 600; color: #f4f5f7; }}
    .custom-tag {{
      font-size: 10px; font-weight: 650; color: #2dd4bf; background: rgba(13,148,136,0.18);
      padding: 2px 6px; border-radius: 4px; margin-left: 6px;
    }}
    .rgrid {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; }}
    .rgrid .sinput {{ height: 28px; font-size: 11.5px; padding: 0 8px; }}
    .sfoot {{ display: flex; align-items: center; justify-content: space-between; font-size: 11px; color: #9ca3af; padding-top: 2px; }}
    .sfoot-left {{ display: inline-flex; align-items: center; gap: 6px; }}
    </style></head><body>
    <div class="canvas">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor</span></div>
        <div class="kicker">AUTO-DETECT · PER-ACTION ROUTING</div>
        <h1>Mix local AI and DeepL per action.</h1>
        <p class="lead">One click discovers local Ollama, LM Studio, or Apple MLX models on 127.0.0.1 with zero copy-paste — and routes Fix, Rewrite, and Translate independently.</p>
        <div class="badges">
          <span class="badge teal">1-Click Local Scan</span>
          <span class="badge">DeepL Translate API</span>
          <span class="badge">Keychain Encrypted</span>
        </div>
      </div>
      <div class="stage">
        <div class="settings-panel">
          <div class="hud-top" style="margin-bottom:0;">
            <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
            <div class="tb-right">
              <span class="prov-pill"><span class="dot-ok"></span>Ollama</span>
              <span class="tb-icons">{svg_pin}{svg_help}{svg_done}{svg_power}</span>
            </div>
          </div>
          <div style="font-size:14.5px;font-weight:650;">Settings</div>
          <div class="scard">
            <div class="skicker">Connection</div>
            <div class="seg3">
              <div>Offline (0 ms)</div>
              <div class="active">Direct AI</div>
              <div>Gateway</div>
            </div>
            <div class="sfield">
              <span class="slabel">AI Provider</span>
              <div class="irow">
                <div class="sinput"><span>Local Ollama (Laptop)</span><span style="color:#9ca3af;">↕</span></div>
                <div class="detect-btn">{svg_search}<span>Detect Local</span></div>
              </div>
            </div>
            <div class="irow">
              <div class="sfield" style="flex:1.25;">
                <span class="slabel">Base URL</span>
                <div class="sinput"><span>http://127.0.0.1:11434/v1</span></div>
              </div>
              <div class="sfield" style="flex:1;">
                <span class="slabel">Model</span>
                <div class="sinput"><span>qwen2.5:7b-instruct</span><span style="color:#9ca3af;">↕</span></div>
              </div>
            </div>
            <div class="found-row"><span class="dot-ok"></span><span>Found Ollama (2 models)</span></div>
            <div class="sdiv"></div>
            <div class="rhead">
              <span>▾ Per-Action Routing<span class="custom-tag">Custom</span></span>
              <span style="font-size:11px;color:#9ca3af;font-weight:500;">Optional</span>
            </div>
            <div class="rgrid">
              <div class="sfield"><span class="slabel">Fix</span><div class="sinput"><span>Offline Only</span><span style="color:#9ca3af;">↕</span></div></div>
              <div class="sfield"><span class="slabel">Rewrite</span><div class="sinput"><span>Local Ollama</span><span style="color:#9ca3af;">↕</span></div></div>
              <div class="sfield"><span class="slabel">Translate</span><div class="sinput"><span>DeepL API</span><span style="color:#9ca3af;">↕</span></div></div>
            </div>
            <div class="sfield">
              <span class="slabel">DeepL API Key (Free :fx or Pro)</span>
              <div class="sinput"><span style="letter-spacing:2px;">••••••••••••••••••••••••••</span></div>
            </div>
          </div>
          <div class="sfoot">
            <span class="sfoot-left">{svg_shield}<span>Keys encrypted in macOS Keychain</span></span>
            <span>Check for Updates · v0.6.9</span>
          </div>
        </div>
      </div>
    </div></body></html>"""


def shot_06(icon: str) -> str:
    svg_bulb = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M5.7 11.4c0-1.1-.6-1.8-1.2-2.6a4.5 4.5 0 1 1 7 0c-.6.8-1.2 1.5-1.2 2.6"/><path d="M6 13.4h4M6.6 11.4h2.8"/></svg>'
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .tb-right {{ display: inline-flex; align-items: center; gap: 8px; }}
    .prov-pill {{
      display: inline-flex; align-items: center; gap: 6px; padding: 3px 9px; border-radius: 6px;
      background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.10);
      font-size: 11.5px; font-weight: 560; color: #f4f5f7;
    }}
    .dot-ok {{ width: 6px; height: 6px; border-radius: 50%; background: #34d399; display: inline-block; }}
    .util-row {{ display: flex; align-items: center; justify-content: space-between; margin-bottom: 12px; }}
    .pg {{
      display: inline-flex; gap: 3px; padding: 2.5px; border-radius: 7px;
      background: rgba(255,255,255,0.05); border: 1px solid rgba(255,255,255,0.09);
      font-size: 11.5px;
    }}
    .pg span {{ padding: 3.5px 9px; border-radius: 5px; color: #9ca3af; font-weight: 550; }}
    .pg span.active {{ background: rgba(255,255,255,0.14); color: #fff; font-weight: 620; }}
    .why-chip {{
      display: inline-flex; align-items: center; gap: 5px; padding: 4px 10px; border-radius: 7px;
      background: rgba(13, 148, 136, 0.18); border: 1px solid rgba(13, 148, 136, 0.42);
      color: #2dd4bf; font-size: 11.5px; font-weight: 620;
    }}
    .res-head {{ display: flex; align-items: center; justify-content: space-between; margin-bottom: 8px; font-size: 12.5px; font-weight: 600; color: #e2e8f0; }}
    .why-box {{
      background: rgba(13, 148, 136, 0.09); border: 1px solid rgba(13, 148, 136, 0.28);
      border-radius: 10px; padding: 12px 14px; margin-bottom: 14px;
    }}
    .why-title {{ display: inline-flex; align-items: center; gap: 6px; font-size: 12px; font-weight: 650; color: #2dd4bf; margin-bottom: 6px; }}
    .why-list {{ list-style: none; display: flex; flex-direction: column; gap: 5px; font-size: 13px; color: #d1d5db; line-height: 1.45; }}
    .shortcut-hint {{ font-size: 11.5px; color: #9ca3af; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }}
    </style></head><body>
    <div class="canvas">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor</span></div>
        <div class="kicker">NATIVE MACOS HUD · EXPLAINABLE EDITS</div>
        <h1>See why every edit happened.</h1>
        <p class="lead">Borderless native SwiftUI frosted HUD across Mail, Slack, Notes, and IDEs — with opt-in Why explanations, word-level diffs, and 1-click SHA-256 verified updates.</p>
        <div class="badges">
          <span class="badge teal">Universal arm64 + Intel</span>
          <span class="badge">Opt-in Why Bullets</span>
          <span class="badge">SHA-256 Self-Update</span>
        </div>
      </div>
      <div class="stage">
        <div class="hud">
          <div class="hud-top">
            <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
            <div class="tb-right">
              <span class="prov-pill"><span class="dot-ok"></span>Ollama</span>
              <span class="meta">ollama · 734 ms</span>
            </div>
          </div>
          <div class="pillars">
            <div class="pillar active"><span>✓</span> Fix</div>
            <div class="pillar">✎ Rewrite</div>
            <div class="pillar">⇄ Translate</div>
          </div>
          <div class="util-row">
            <div class="pg"><span class="active">Auto</span><span>EN</span><span>DE</span></div>
            <div class="why-chip">{svg_bulb}<span>Why</span></div>
          </div>
          <div class="res-head">
            <span>Suggestion</span>
            <div class="seg"><span class="active">Diff</span><span>Clean</span></div>
          </div>
          <div class="diff-box" style="margin-bottom:10px;">
            We <span class="del">could of</span> <span class="ins">could have</span> shipped the update earlier, <span class="del">becuase</span> <span class="ins">because</span> every check runs <span class="ins">locally</span> offline.
          </div>
          <div class="why-box">
            <div class="why-title">{svg_bulb}<span>Why</span></div>
            <ul class="why-list">
              <li>• Replaced &ldquo;could of&rdquo; with the standard auxiliary verb &ldquo;could have&rdquo;.</li>
              <li>• Corrected &ldquo;becuase&rdquo; to &ldquo;because&rdquo; and clarified local offline execution.</li>
            </ul>
          </div>
          <div class="foot-row">
            <div class="btn-row">
              <span class="btn-primary">Apply to Mail</span>
              <span class="btn-sec">Copy Result</span>
            </div>
            <span class="shortcut-hint">⇧⌘↩ apply · ⌘↩ AI</span>
          </div>
        </div>
      </div>
    </div></body></html>"""


def shot_07_mobile(icon: str) -> str:
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .phones {{ display: flex; align-items: center; gap: 22px; }}
    .iphone {{
      width: 288px; height: 590px; border-radius: 38px; padding: 12px;
      background: linear-gradient(160deg, #272b33 0%, #15171c 100%);
      border: 1px solid rgba(255,255,255,0.16);
      box-shadow: 0 30px 68px rgba(0,0,0,0.62), inset 0 1px 0 rgba(255,255,255,0.12);
      display: flex; flex-direction: column;
    }}
    .screen {{
      flex: 1; border-radius: 28px; background: #14161a; overflow: hidden;
      display: flex; flex-direction: column; padding: 12px 13px; position: relative;
      border: 1px solid rgba(255,255,255,0.06);
    }}
    .island {{
      width: 78px; height: 20px; border-radius: 999px; background: #07080a;
      margin: 0 auto 12px; flex-shrink: 0;
    }}
    .ios-sheet {{
      background: rgba(255,255,255,0.045); border: 1px solid rgba(255,255,255,0.09);
      border-radius: 14px; padding: 10px; display: flex; flex-direction: column; gap: 5px;
    }}
    .ios-title {{
      display: flex; align-items: center; justify-content: space-between;
      font-size: 12px; font-weight: 650; color: #f4f5f7; padding: 2px 4px 6px;
      border-bottom: 1px solid rgba(255,255,255,0.08);
    }}
    .ios-row {{
      display: flex; align-items: center; justify-content: space-between;
      padding: 6.5px 9px; border-radius: 8px; font-size: 11.5px; color: #e5e7eb;
      background: rgba(255,255,255,0.03);
    }}
    .ios-row.hot {{
      background: rgba(13, 148, 136, 0.22); border: 1px solid rgba(45, 212, 191, 0.42);
      color: #2dd4bf; font-weight: 620;
    }}
    .ios-alert {{
      margin-top: 10px; background: rgba(255,255,255,0.06);
      border: 1px solid rgba(255,255,255,0.12); border-radius: 14px; padding: 11px;
    }}
    .ios-alert-h {{ font-size: 11px; font-weight: 680; color: #2dd4bf; margin-bottom: 5px; }}
    .ios-alert-b {{ font-size: 11.5px; line-height: 1.48; color: #e5e7eb; margin-bottom: 9px; }}
    .ios-alert-btns {{ display: grid; grid-template-columns: 1fr 1fr; gap: 6px; }}
    .ios-ab {{
      text-align: center; padding: 6px 0; border-radius: 8px; font-size: 11.5px; font-weight: 620;
      background: rgba(255,255,255,0.08); color: #cbd5e1;
    }}
    .ios-ab.ok {{ background: #0d9488; color: #fff; }}
    .pwa-top {{ display: flex; align-items: center; justify-content: space-between; margin-bottom: 10px; }}
    .pwa-brand {{ display: inline-flex; align-items: center; gap: 6px; font-size: 13px; font-weight: 680; }}
    .pwa-brand img {{ width: 16px; height: 16px; border-radius: 4px; }}
    .pwa-pill {{ font-size: 10px; color: #34d399; background: rgba(52,211,153,0.12); border: 1px solid rgba(52,211,153,0.28); padding: 2px 7px; border-radius: 999px; }}
    .pwa-seg {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 3px; padding: 3px; border-radius: 9px; background: rgba(255,255,255,0.045); border: 1px solid rgba(255,255,255,0.08); margin-bottom: 10px; }}
    .pwa-seg span {{ text-align: center; padding: 5px 0; border-radius: 6px; font-size: 11px; color: #9ca3af; font-weight: 560; }}
    .pwa-seg span.active {{ background: rgba(255,255,255,0.125); color: #fff; }}
    .pwa-card {{
      background: rgba(255,255,255,0.045); border: 1px solid rgba(255,255,255,0.08);
      border-radius: 11px; padding: 11px; font-size: 12px; line-height: 1.56; color: #f4f5f7;
      margin-bottom: 9px;
    }}
    .pwa-why {{
      background: rgba(13,148,136,0.10); border: 1px solid rgba(13,148,136,0.28);
      border-radius: 10px; padding: 9px 10px; font-size: 11px; line-height: 1.46; color: #d1d5db;
      margin-bottom: 10px;
    }}
    .pwa-btn {{
      background: #0d9488; color: #fff; text-align: center; padding: 8px 0;
      border-radius: 9px; font-size: 12px; font-weight: 630;
    }}
    .pwa-foot {{ margin-top: auto; font-size: 10px; color: #9ca3af; text-align: center; padding-top: 8px; border-top: 1px solid rgba(255,255,255,0.08); }}
    </style></head><body>
    <div class="canvas">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor</span></div>
        <div class="kicker">IPHONE · IPAD · ANDROID PWA</div>
        <h1>Polish in any app on mobile.</h1>
        <p class="lead">Install the zero-secret 1-click Apple Shortcut (all 9 modes + scrollable preview before copying) or add your Gateway&rsquo;s /app PWA straight to your Home Screen.</p>
        <div class="badges">
          <span class="badge teal">1-Click Lektor.shortcut</span>
          <span class="badge">Preview Before Copy</span>
          <span class="badge">Installable /app PWA</span>
        </div>
      </div>
      <div class="stage">
        <div class="phones">
          <div class="iphone">
            <div class="screen">
              <div class="island"></div>
              <div class="ios-sheet">
                <div class="ios-title"><span>Lektor Shortcut</span><span style="color:#9ca3af;font-weight:500;">9 modes</span></div>
                <div class="ios-row"><span>✓ Fix Grammar</span><span style="color:#9ca3af;">EN · DE</span></div>
                <div class="ios-row"><span>✎ Rephrase / Clarity / Concise</span></div>
                <div class="ios-row hot"><span>💼 Formal (Sie)</span><span>Selected</span></div>
                <div class="ios-row"><span>⇄ Translate (EN ⇄ DE)</span></div>
                <div class="ios-row"><span>✨ Ask Lektor…</span><span style="color:#2dd4bf;">Custom</span></div>
              </div>
              <div class="ios-alert">
                <div class="ios-alert-h">Preview Result</div>
                <div class="ios-alert-b">Guten Tag, könnten Sie mir bitte die aktualisierte Übersicht bis morgen zusenden? Vielen Dank im Voraus.</div>
                <div class="ios-alert-btns">
                  <div class="ios-ab">Cancel</div>
                  <div class="ios-ab ok">Copy Result</div>
                </div>
              </div>
            </div>
          </div>
          <div class="iphone">
            <div class="screen">
              <div class="island"></div>
              <div class="pwa-top">
                <span class="pwa-brand"><img src="{icon}"><span>Lektor</span></span>
                <span class="pwa-pill">● Self-Hosted</span>
              </div>
              <div class="pwa-seg">
                <span class="active">Fix</span><span>Rewrite</span><span>Translate</span>
              </div>
              <div class="pwa-card">
                <div style="font-size:10px;color:#9ca3af;text-transform:uppercase;letter-spacing:0.06em;margin-bottom:5px;">Suggested Changes</div>
                We <span class="del">could of</span> <span class="ins">could have</span> sent the update earlier, <span class="del">becuase</span> <span class="ins">because</span> the server is ready.
              </div>
              <div class="pwa-why">
                <div style="color:#2dd4bf;font-weight:650;margin-bottom:3px;">Why</div>
                • Corrected &ldquo;could of&rdquo; → &ldquo;could have&rdquo; and typo &ldquo;becuase&rdquo;.
              </div>
              <div class="pwa-btn">Copy Result</div>
              <div class="pwa-foot">Self-Hosted (qwen2.5:7b) · 685 ms · /app PWA</div>
            </div>
          </div>
        </div>
      </div>
    </div></body></html>"""


def hero_ecosystem(icon: str) -> str:
    svg_bm = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.45" stroke-linecap="round" stroke-linejoin="round"><path d="M4.2 2.4h7.6v11.2L8 10.7l-3.8 2.9V2.4z"/></svg>'
    svg_bulb = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.45" stroke-linecap="round" stroke-linejoin="round"><path d="M5.7 11.4c0-1.1-.6-1.8-1.2-2.6a4.5 4.5 0 1 1 7 0c-.6.8-1.2 1.5-1.2 2.6"/><path d="M6 13.4h4M6.6 11.4h2.8"/></svg>'
    svg_pin = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5.5 2.5h5l-.8 4 2.3 2.3v1.2H4V8.8L6.3 6.5l-.8-4zM8 10v3.8"/></svg>'
    svg_gear = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="8" cy="8" r="2.2"/><path d="M13 8a5 5 0 0 0-.08-.85l1.3-1.02-1.22-2.12-1.56.62a4.9 4.9 0 0 0-1.48-.85L9.72 2.1H7.28l-.24 1.68a4.9 4.9 0 0 0-1.48.85L4 4.01 2.78 6.13l1.3 1.02a5 5 0 0 0 0 1.7l-1.3 1.02L4 11.99l1.56-.62c.44.36.94.64 1.48.85l.24 1.68h2.44l.24-1.68c.54-.21 1.04-.49 1.48-.85l1.56.62 1.22-2.12-1.3-1.02c.05-.28.08-.56.08-.85z"/></svg>'
    svg_pwr = '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"><path d="M8 2.2v5.2M4.8 4.2a5.2 5.2 0 1 0 6.4 0"/></svg>'
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    body {{
      background:
        radial-gradient(ellipse 58% 58% at 50% 42%, rgba(13, 148, 136, 0.22), transparent 68%),
        radial-gradient(ellipse 42% 45% at 15% 85%, rgba(56, 189, 248, 0.10), transparent 62%),
        radial-gradient(ellipse 40% 44% at 88% 18%, rgba(52, 211, 153, 0.10), transparent 60%),
        linear-gradient(180deg, #0d1015 0%, #090b0f 100%);
    }}
    .grid-bg {{
      position: absolute; inset: 0;
      background-image:
        linear-gradient(rgba(255,255,255,0.025) 1px, transparent 1px),
        linear-gradient(90deg, rgba(255,255,255,0.025) 1px, transparent 1px);
      background-size: 64px 64px;
      mask-image: radial-gradient(ellipse 85% 75% at 50% 46%, #000 35%, transparent 92%);
      -webkit-mask-image: radial-gradient(ellipse 85% 75% at 50% 46%, #000 35%, transparent 92%);
      pointer-events: none;
    }}
    .stage-wrap {{
      position: relative; width: 100%; height: 100%;
    }}
    /* Left recessed browser workspace */
    .browser-layer {{
      position: absolute;
      left: 52px; top: 96px; width: 610px;
      border-radius: 15px; overflow: hidden; background: #fbfbfa; color: #18181b;
      border: 1px solid rgba(255,255,255,0.22);
      box-shadow: 0 38px 90px rgba(0,0,0,0.62), 0 0 0 1px rgba(255,255,255,0.06);
      z-index: 1;
    }}
    .b-chrome {{
      background: #1a1d24; padding: 11px 16px; display: flex; align-items: center; gap: 12px;
      border-bottom: 1px solid rgba(255,255,255,0.08);
    }}
    .b-dots {{ display: flex; gap: 6.5px; }}
    .b-dots span {{ width: 9.5px; height: 9.5px; border-radius: 50%; }}
    .b-dots span:nth-child(1) {{ background: rgba(248,113,113,0.65); }}
    .b-dots span:nth-child(2) {{ background: rgba(251,191,36,0.65); }}
    .b-dots span:nth-child(3) {{ background: rgba(52,211,153,0.65); }}
    .b-url {{
      flex: 1; background: rgba(255,255,255,0.06); color: #9ca3af; font-size: 11.5px;
      padding: 4px 12px; border-radius: 6px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      display: flex; justify-content: space-between; align-items: center;
    }}
    .m-head {{ background: #f3f5f8; padding: 13px 20px; font-size: 14px; font-weight: 650; color: #1e293b; border-bottom: 1px solid #e5e7eb; }}
    .m-meta {{ padding: 9px 20px; border-bottom: 1px solid #f1f5f9; font-size: 12.5px; color: #64748b; }}
    .m-body {{ padding: 22px 22px 68px; font-size: 16px; line-height: 1.72; color: #18181b; position: relative; min-height: 334px; }}
    .m-p2 {{ margin-top: 96px; }}
    .u-gr {{ border-bottom: 2.5px solid #f59e0b; padding-bottom: 1px; background: rgba(245, 158, 11, 0.14); border-radius: 3px; }}
    .u-sp {{ border-bottom: 2.5px solid #ef4444; padding-bottom: 1px; }}
    .sel-hi {{ background: rgba(13, 148, 136, 0.16); border-radius: 3px; padding: 2px 4px; }}
    .sel-micro {{
      display: inline-flex; align-items: center; justify-content: center; vertical-align: middle;
      width: 24px; height: 24px; border-radius: 7px; margin-left: 6px;
      background: #14161a; border: 1px solid rgba(45, 212, 191, 0.52);
      box-shadow: 0 8px 20px rgba(0,0,0,0.34);
    }}
    .sel-micro img {{ width: 14px; height: 14px; }}
    .wf-mini {{
      position: absolute; top: 56px; left: 42px; width: 208px; padding: 8px 10px;
      border-radius: 10px; background: rgba(20,22,26,0.97); color: #f4f5f7;
      border: 1px solid rgba(255,255,255,0.14); box-shadow: 0 16px 34px rgba(0,0,0,0.40);
    }}
    .wf-mini-h {{ display: flex; align-items: center; gap: 6px; font-size: 11px; color: #9ca3af; font-weight: 600; margin-bottom: 7px; }}
    .wf-mini-b {{ display: flex; align-items: center; justify-content: space-between; background: #0d9488; color: #fff; font-weight: 640; font-size: 13px; padding: 6px 10px; border-radius: 7px; }}
    .corner-p {{
      position: absolute; left: 22px; bottom: 18px;
      display: inline-flex; align-items: center; gap: 7px; padding: 5px 10px;
      border-radius: 8px; background: rgba(20,22,26,0.96); color: #34d399;
      font-weight: 640; font-size: 12.5px; border: 1px solid rgba(255,255,255,0.15);
      box-shadow: 0 8px 20px rgba(0,0,0,0.34);
    }}
    .corner-p img {{ width: 16px; height: 16px; border-radius: 4px; }}

    /* Center-stage elevated macOS Native HUD */
    .mac-layer {{
      position: absolute;
      left: 586px; top: 186px; width: 632px;
      border-radius: 16px; padding: 20px 21px;
      background: rgba(20, 22, 26, 0.96);
      backdrop-filter: blur(28px);
      -webkit-backdrop-filter: blur(28px);
      border: 1px solid rgba(255,255,255,0.17);
      box-shadow:
        0 48px 110px rgba(0,0,0,0.78),
        0 14px 32px rgba(0,0,0,0.50),
        0 0 0 1px rgba(45, 212, 191, 0.12),
        inset 0 1px 0 rgba(255,255,255,0.10);
      z-index: 3;
    }}
    .mac-hdr-r {{ display: inline-flex; align-items: center; gap: 7px; }}
    .mac-div {{ width: 1px; height: 14px; background: rgba(255,255,255,0.12); }}
    .mac-ic {{
      width: 24px; height: 24px; border-radius: 6px;
      display: inline-flex; align-items: center; justify-content: center; color: #9ca3af;
    }}
    .mac-ic.on {{
      background: rgba(13,148,136,0.18); border: 1px solid rgba(13,148,136,0.38); color: #2dd4bf;
    }}
    .why-card {{
      background: rgba(13, 148, 136, 0.09); border: 1px solid rgba(13, 148, 136, 0.26);
      border-radius: 9px; padding: 10px 12px; margin-bottom: 12px;
      font-size: 12.2px; line-height: 1.5; color: #d1d5db;
    }}

    /* Right titanium iPhone */
    .phone-layer {{
      position: absolute;
      right: 52px; top: 82px; width: 298px; height: 642px;
      border-radius: 44px; padding: 11px;
      background: linear-gradient(155deg, #323741 0%, #171a20 48%, #242830 100%);
      border: 1px solid rgba(255,255,255,0.20);
      box-shadow: 0 42px 96px rgba(0,0,0,0.72), inset 0 1px 1px rgba(255,255,255,0.18);
      display: flex; flex-direction: column;
      z-index: 2;
    }}
    .phone-screen {{
      flex: 1; border-radius: 34px; background: #121418; padding: 14px;
      display: flex; flex-direction: column; gap: 10px; border: 1px solid rgba(255,255,255,0.06);
    }}
    .island {{ width: 78px; height: 20px; border-radius: 999px; background: #050608; margin: 0 auto 6px; }}
    .ios-box {{
      background: rgba(255,255,255,0.045); border: 1px solid rgba(255,255,255,0.08);
      border-radius: 14px; padding: 10px; display: flex; flex-direction: column; gap: 5px;
    }}
    .ios-r {{
      display: flex; justify-content: space-between; align-items: center;
      padding: 6.5px 9px; border-radius: 8px; font-size: 11.8px; color: #e5e7eb;
      background: rgba(255,255,255,0.03);
    }}
    .ios-r.on {{ background: rgba(13,148,136,0.22); border: 1px solid rgba(45,212,191,0.42); color: #2dd4bf; font-weight: 620; }}
    .ios-prev {{
      background: rgba(255,255,255,0.055); border: 1px solid rgba(255,255,255,0.11);
      border-radius: 14px; padding: 11px; font-size: 11.8px; line-height: 1.5; color: #e5e7eb;
    }}
    .ios-cta {{ display: grid; grid-template-columns: 1fr 1fr; gap: 6px; margin-top: 9px; }}
    .ios-cta span {{ text-align: center; padding: 6.5px 0; border-radius: 8px; font-size: 11.5px; font-weight: 620; background: rgba(255,255,255,0.08); color: #cbd5e1; }}
    .ios-cta span.ok {{ background: #0d9488; color: #fff; }}

    /* Quiet architectural legend bar at bottom */
    .bottom-strip {{
      position: absolute; bottom: 28px; left: 52px; right: 52px;
      display: flex; align-items: center; justify-content: space-between;
      font-size: 12px; letter-spacing: 0.02em; color: #8b93a1; padding-top: 16px;
      border-top: 1px solid rgba(255,255,255,0.08);
      z-index: 4;
    }}
    .bottom-strip span {{ display: inline-flex; align-items: center; gap: 18px; }}
    .bottom-strip b {{ color: #e5e7eb; font-weight: 600; }}
    </style></head><body>
    <div class="grid-bg"></div>
    <div class="stage-wrap">
      <div class="browser-layer">
        <div class="b-chrome">
          <div class="b-dots"><span></span><span></span><span></span></div>
          <div class="b-url"><span>mail.google.com — Compose</span><span style="color:#2dd4bf;">Harper WASM · 4 ms</span></div>
        </div>
        <div class="m-head">New Message</div>
        <div class="m-meta">To: engineering@company.com · Subject: Q3 Rollout</div>
        <div class="m-body">
          <div>We <span class="u-gr">could of</span> shipped earlier, <span class="u-sp">becuase</span> checks run offline.</div>
          <div class="m-p2"><span class="sel-hi">Can we move the launch call to Thursday?</span><span class="sel-micro"><img src="{icon}"></span></div>
          <div class="wf-mini">
            <div class="wf-mini-h"><span style="width:6px;height:6px;border-radius:50%;background:#f59e0b;display:inline-block;"></span><span>Grammar · Offline</span></div>
            <div class="wf-mini-b"><span>could have</span><span style="opacity:.78;text-decoration:line-through;font-size:11.5px;">could of</span></div>
          </div>
        </div>
        <div class="corner-p"><span>Fix (2)</span><img src="{icon}"></div>
      </div>

      <div class="phone-layer">
        <div class="phone-screen">
          <div class="island"></div>
          <div style="display:flex;align-items:center;justify-content:space-between;padding:0 2px;">
            <span style="display:inline-flex;align-items:center;gap:6px;font-size:13.5px;font-weight:680;"><img src="{icon}" style="width:17px;height:17px;border-radius:4px;">Lektor</span>
            <span style="font-size:11px;color:#34d399;font-weight:600;">● 9 Modes</span>
          </div>
          <div class="ios-box">
            <div class="ios-r"><span>✓ Fix Grammar</span></div>
            <div class="ios-r"><span>✎ Rephrase · Clarity · Concise</span></div>
            <div class="ios-r on"><span>⇄ Translate (DE · Sie)</span><span>✓</span></div>
            <div class="ios-r"><span>✨ Ask Lektor…</span><span style="color:#2dd4bf;">Custom</span></div>
          </div>
          <div class="ios-prev">
            <div style="font-size:10.5px;color:#2dd4bf;font-weight:680;margin-bottom:5px;">Preview Before Copy</div>
            Könnten wir das Launch-Gespräch bitte auf Donnerstag verschieben?
            <div class="ios-cta">
              <span>Cancel</span>
              <span class="ok">Copy Result</span>
            </div>
          </div>
          <div style="margin-top:auto;font-size:10.5px;color:#8b93a1;text-align:center;padding-top:8px;border-top:1px solid rgba(255,255,255,0.08);">
            Zero secrets in file · Share Sheet or Back Tap
          </div>
        </div>
      </div>

      <div class="mac-layer">
        <div class="hud-top">
          <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
          <div class="mac-hdr-r">
            <span class="meta">Self-Hosted (qwen2.5:7b) · 685 ms</span>
            <span class="mac-div"></span>
            <span class="mac-ic">{svg_pin}</span>
            <span class="mac-ic">{svg_gear}</span>
            <span class="mac-ic">{svg_pwr}</span>
          </div>
        </div>
        <div class="pillars">
          <div class="pillar">✓ Fix</div>
          <div class="pillar active"><span>✎</span> Rewrite</div>
          <div class="pillar">⇄ Translate</div>
        </div>
        <div class="substrip">
          <div class="sub">Rephrase</div>
          <div class="sub">Clarity</div>
          <div class="sub">Concise</div>
          <div class="sub active">Formal</div>
          <div class="sub">Casual</div>
          <div class="sub">Academic</div>
        </div>
        <div class="inst">
          <span>💬 turn into 3 concise bullets</span>
          <span class="run-btn">Run</span>
        </div>
        <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
          <div class="seg"><span class="active">Auto</span><span>EN</span><span>DE</span></div>
          <div style="display:inline-flex;align-items:center;gap:6px;">
            <span style="display:inline-flex;align-items:center;gap:4px;height:24px;padding:0 8px;border-radius:7px;background:rgba(255,255,255,0.05);border:1px solid rgba(255,255,255,0.09);color:#9ca3af;">{svg_bm}</span>
            <span style="display:inline-flex;align-items:center;gap:4px;height:24px;padding:0 9px;border-radius:7px;background:rgba(13,148,136,0.18);border:1px solid rgba(13,148,136,0.40);color:#2dd4bf;font-size:11px;font-weight:620;">{svg_bulb}<span>Why</span></span>
          </div>
        </div>
        <div class="diff-box" style="font-size:13.8px;margin-bottom:10px;">
          Hi team, <span class="del">quick</span> <span class="ins">brief</span> update on the rollout:<br>
          - <span class="ins">Offline checks pass in ~4 ms via Harper WASM</span><br>
          - <span class="ins">Translations route directly to DeepL (Sie / du)</span><br>
          - <span class="ins">Ready to move Thursday&rsquo;s launch call up</span>
        </div>
        <div class="why-card">
          <strong style="color:#2dd4bf;">Why:</strong> Kept opening line as prose, tightened wording, and structured the 3 action points cleanly.
        </div>
        <div class="foot-row">
          <div class="btn-row">
            <span class="btn-primary">Apply to Mail</span>
            <span class="btn-sec">Copy</span>
          </div>
          <span style="font-size:11px;color:#8b93a1;font-family:ui-monospace,SFMono-Regular,Menlo,monospace;">⌥⌘L Fix · ⌃⌥R Rewrite · ⌃⌥T Translate</span>
          <div class="seg"><span class="active">Diff</span><span>Clean</span></div>
        </div>
      </div>

      <div class="bottom-strip">
        <span><b>Chrome &amp; Firefox</b> Offline Harper WASM &amp; Selection Button &nbsp;·&nbsp; <b>macOS Native HUD</b> ⌥⌘L Anywhere &nbsp;·&nbsp; <b>iPhone</b> 1-Click Shortcut &amp; /app PWA</span>
        <span>Zero Telemetry · Apache-2.0 Open Source</span>
      </div>
    </div>
    </body></html>"""


def promo_small(icon: str) -> str:
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .pwrap {{
      width: 100%; height: 100%; padding: 28px 30px;
      display: flex; flex-direction: column; justify-content: space-between;
      position: relative;
    }}
    .pwrap::after {{
      content: ""; position: absolute; right: -40px; bottom: -40px;
      width: 220px; height: 220px; border-radius: 50%;
      background: radial-gradient(circle, rgba(13, 148, 136, 0.30), transparent 70%);
    }}
    .top {{ display: flex; align-items: center; gap: 12px; z-index: 2; }}
    .top img {{ width: 42px; height: 42px; border-radius: 10px; box-shadow: 0 8px 20px rgba(0,0,0,0.45); }}
    .title {{ font-size: 26px; font-weight: 750; letter-spacing: -0.03em; }}
    .mid {{ font-size: 16px; line-height: 1.4; color: #cbd5e1; z-index: 2; max-width: 340px; }}
    .bot {{ display: flex; gap: 7px; z-index: 2; }}
    .tag {{
      font-size: 11px; font-weight: 600; padding: 4px 9px; border-radius: 6px;
      background: rgba(13, 148, 136, 0.18); border: 1px solid rgba(13, 148, 136, 0.38); color: #2dd4bf;
    }}
    .tag.m {{ background: rgba(255,255,255,0.06); border-color: rgba(255,255,255,0.12); color: #e2e8f0; }}
    </style></head><body>
    <div class="pwrap">
      <div class="top"><img src="{icon}"><div class="title">Lektor</div></div>
      <div class="mid">Private, local-first grammar &amp; AI writing assistant for <b>English &amp; German</b>.</div>
      <div class="bot">
        <span class="tag">Offline Harper WASM</span>
        <span class="tag m">Zero Telemetry</span>
        <span class="tag m">Apache-2.0</span>
      </div>
    </div></body></html>"""


def promo_marquee(icon: str) -> str:
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE_CSS}
    .mwrap {{
      width: 100%; height: 100%; padding: 48px 72px;
      display: grid; grid-template-columns: 1.1fr 1fr; align-items: center; gap: 48px;
      position: relative;
    }}
    .mwrap::before {{
      content: ""; position: absolute; right: 120px; top: -80px;
      width: 460px; height: 460px; border-radius: 50%;
      background: radial-gradient(circle, rgba(13, 148, 136, 0.25), transparent 68%);
    }}
    </style></head><body>
    <div class="mwrap">
      <div class="left">
        <div class="brand-chip"><img src="{icon}"><span>Lektor · Open Source (Apache 2.0)</span></div>
        <h1 style="font-size:48px;">Private writing clarity — offline first.</h1>
        <p class="lead" style="max-width:520px;">Instant ~4 ms offline Harper WASM grammar, Grammarly-style inline underlines, and on-demand AI Rewrite &amp; EN ⇄ DE Translate with your own model or API key.</p>
        <div class="badges">
          <span class="badge teal">Offline Harper WASM</span>
          <span class="badge">Ollama · Claude · Gemini</span>
          <span class="badge">Zero Telemetry</span>
        </div>
      </div>
      <div class="stage">
        <div class="hud" style="width:540px;">
          <div class="hud-top">
            <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
            <span class="meta">Local + Harper · 4 ms</span>
          </div>
          <div class="pillars">
            <div class="pillar active"><span>✓</span> Fix</div>
            <div class="pillar">Rewrite</div>
            <div class="pillar">Translate</div>
          </div>
          <div class="diff-box" style="font-size:15px;">
            We <span class="del">uses</span> <span class="ins">use</span> <span class="del">recieve</span> <span class="ins">receive</span> <span class="del">a</span> <span class="ins">an</span> apple and it <span class="del">dont</span> <span class="ins">doesn't</span> work.
          </div>
          <div class="foot-row">
            <div class="btn-row"><span class="btn-primary">Fix All (4)</span><span class="btn-sec">AI Fix</span></div>
            <div class="seg"><span class="active">Diff</span><span>Clean</span></div>
          </div>
        </div>
      </div>
    </div></body></html>"""


def render_png(chrome: str, html: str, out_path: pathlib.Path, width: int, height: int) -> None:
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as tf:
        tf.write(html)
        html_path = pathlib.Path(tf.name)
    try:
        subprocess.run(
            [
                chrome,
                "--headless=new",
                "--disable-gpu",
                "--hide-scrollbars",
                "--force-device-scale-factor=1",
                f"--window-size={width},{height}",
                f"--screenshot={out_path}",
                html_path.as_uri(),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    finally:
        html_path.unlink(missing_ok=True)
    # Verify exact PNG dimensions and opaque 24-bit RGB (no alpha for CWS)
    b = out_path.read_bytes()
    w, h, bit_depth, color_type = struct.unpack(">IIBB", b[16:26])
    assert (w, h) == (width, height), f"{out_path.name}: expected {width}x{height}, got {w}x{h}"
    assert bit_depth == 8 and color_type == 2, f"{out_path.name}: expected 24-bit RGB (no alpha), got depth={bit_depth} color_type={color_type}"
    print(f"✓ {out_path.name}: {w}x{h} 24-bit RGB ({len(b) // 1024} KB)")


def main() -> None:
    chrome = find_chrome()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    SITE_ASSETS_DIR.mkdir(parents=True, exist_ok=True)
    icon = icon_data_uri()
    store_jobs = [
        ("01-inline-underlines.png", shot_01(icon), 1280, 800),
        ("02-rewrite-hud.png", shot_02(icon), 1280, 800),
        ("03-bilingual-translate.png", shot_03(icon), 1280, 800),
        ("04-privacy-settings.png", shot_04(icon), 1280, 800),
        ("05-local-detect-deepl.png", shot_05(icon), 1280, 800),
        ("06-macos-hud-why.png", shot_06(icon), 1280, 800),
        ("promo-small-440x280.png", promo_small(icon), 440, 280),
        ("promo-marquee-1400x560.png", promo_marquee(icon), 1400, 560),
    ]
    for name, html, w, h in store_jobs:
        out_path = OUT_DIR / name
        render_png(chrome, html, out_path, w, h)
        if name.startswith(("01-", "02-", "03-", "04-", "05-", "06-")):
            shutil.copy2(out_path, SITE_ASSETS_DIR / name)

    site_only_jobs = [
        ("00-hero-ecosystem.png", hero_ecosystem(icon), 1600, 900),
        ("07-mobile-ios-shortcut.png", shot_07_mobile(icon), 1280, 800),
    ]
    for name, html, w, h in site_only_jobs:
        render_png(chrome, html, SITE_ASSETS_DIR / name, w, h)


if __name__ == "__main__":
    main()
