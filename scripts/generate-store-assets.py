#!/usr/bin/env python3
"""Render pixel-exact Chrome Web Store, Firefox AMO & Edge Add-ons PNG assets via headless Chrome."""
from __future__ import annotations

import base64
import pathlib
import struct
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "clients" / "browser" / "store-assets"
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
          <span class="badge teal">MIT Open Source</span>
          <span class="badge">Hostname-Only Memory</span>
          <span class="badge">No Cloud Account</span>
        </div>
      </div>
      <div class="stage">
        <div class="popup">
          <div style="display:flex;align-items:center;justify-content:space-between;">
            <div class="hud-brand"><img src="{icon}"><span>Lektor</span></div>
            <span style="font-size:11.5px;color:#9ca3af;">v0.6.0</span>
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
        <span class="tag m">MIT</span>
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
        <div class="brand-chip"><img src="{icon}"><span>Lektor · Open Source (MIT)</span></div>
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
    icon = icon_data_uri()
    jobs = [
        ("01-inline-underlines.png", shot_01(icon), 1280, 800),
        ("02-rewrite-hud.png", shot_02(icon), 1280, 800),
        ("03-bilingual-translate.png", shot_03(icon), 1280, 800),
        ("04-privacy-settings.png", shot_04(icon), 1280, 800),
        ("promo-small-440x280.png", promo_small(icon), 440, 280),
        ("promo-marquee-1400x560.png", promo_marquee(icon), 1400, 560),
    ]
    for name, html, w, h in jobs:
        render_png(chrome, html, OUT_DIR / name, w, h)


if __name__ == "__main__":
    main()
