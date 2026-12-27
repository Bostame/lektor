import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

test("desktop UI uses zero unsafe HTML DOM sinks or inline script/event handlers (SEC-06)", () => {
  const appJs = fs.readFileSync(path.join(__dirname, "ui", "app.js"), "utf8");
  const indexHtml = fs.readFileSync(path.join(__dirname, "ui", "index.html"), "utf8");

  const forbiddenJs = [
    /\.innerHTML\b/,
    /\.outerHTML\b/,
    /\binsertAdjacentHTML\b/,
    /\bdocument\.write\b/,
    /\bDOMParser\b/,
    /\beval\s*\(/,
    /\bnew Function\b/,
  ];
  for (const re of forbiddenJs) {
    assert.equal(re.test(appJs), false, `ui/app.js must not match ${re}`);
  }

  assert.equal(/<script(?![^>]*\bsrc=)/i.test(indexHtml), false, "ui/index.html must not contain inline <script>");
  assert.equal(/\son[a-z]+\s*=/i.test(indexHtml), false, "ui/index.html must not contain inline on*= handlers");
  assert.match(indexHtml, /data-theme="auto"/, "ui/index.html must declare static data-theme=\"auto\" (THM-03)");
});

test("tauri.conf.json enforces strict CSP and capabilities/default.json denies fs/shell/http (SEC-05/06)", () => {
  const conf = JSON.parse(
    fs.readFileSync(path.join(__dirname, "src-tauri", "tauri.conf.json"), "utf8")
  );
  const csp = conf?.app?.security?.csp || "";
  assert.match(csp, /script-src 'self'/);
  assert.match(csp, /connect-src 'self'/);
  assert.match(csp, /object-src 'none'/);
  assert.match(csp, /frame-ancestors 'none'/);
  assert.equal(csp.includes("unsafe-inline"), false, "CSP must not allow unsafe-inline");
  assert.equal(csp.includes("unsafe-eval"), false, "CSP must not allow unsafe-eval");

  const cap = JSON.parse(
    fs.readFileSync(path.join(__dirname, "src-tauri", "capabilities", "default.json"), "utf8")
  );
  const perms = cap.permissions || [];
  assert.equal(
    perms.includes("core:event:default"),
    true,
    "Capability must include core:event:default so global hotkeys & SSE streaming events reach the HUD"
  );
  for (const p of perms) {
    const s = String(p);
    assert.equal(s.startsWith("fs:"), false, `Capability must not grant fs permission: ${s}`);
    assert.equal(s.startsWith("shell:"), false, `Capability must not grant shell permission: ${s}`);
    assert.equal(s.startsWith("http:"), false, `Capability must not grant http permission: ${s}`);
    assert.equal(s.startsWith("process:"), false, `Capability must not grant process permission: ${s}`);
  }
});
