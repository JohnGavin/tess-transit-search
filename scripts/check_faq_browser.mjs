// Plan 0050: drive the FAQ page in headless Chrome, in the Quarto site build and in the artifact build, and check what the
// rendering engine computed (a grep of the stylesheet cannot show any of this):
//   text size  the computed font size of the page lead, a heading, a question heading, an answer paragraph, a table cell and a
//              table head, after A+ and after A- (each must change, in the right direction, until the 16 px floor), along the
//              whole range of the buttons; running text is not smaller than table text at the default size; a question heading
//              is clearly but modestly larger than the answer text
//   tables     every table of the page spans its container, and no cell of one word breaks inside the word; the checks table
//              is measured (columns, table width, height) and its result column holds its word on one line
//   contents   a link for every question, grouped under its topic; a real hover and a real Tab focus on an entry show the
//              popup with its context text; a click scrolls to the question and leaves the page and its address alone
// The artifact is shown inside a stand-in for the host's page skeleton. The host supplies its own `body` rule; this stand-in sets a
// px size on `body`, which is what the owner's report (running text that does not follow A+) reproduces on (plan 0050, part D).
// Writes one row per check to a CSV (default plans/faq_browser_check.csv): check, build, result (PASS | FAIL | INDETERMINATE), detail, utc.
// Usage: node scripts/check_faq_browser.mjs [--site DIR] [--artifact DIR] [--csv FILE]
// Env: PLANT_PINNED_BODY=1 pins every answer paragraph to 16 px, to show the text-size checks can fail.
// Exit codes: 0 every check passed, 1 a check failed, 2 usage (no built folder), 3 INDETERMINATE (no Chrome).
import { createServer } from "node:http";
import { readFileSync, existsSync, writeFileSync } from "node:fs";
import path from "node:path";
import { Cdp, CHROME, launch, sleep, stopChrome } from "./cdp_client.mjs";

const argv = process.argv.slice(2);
const opt = (name, dflt) => (argv.includes(name) ? argv[argv.indexOf(name) + 1] : dflt);
const BUILDS = [["site", path.resolve(opt("--site", "dashboard/_site")), "faq.html"], ["artifact", path.resolve(opt("--artifact", "dashboard/_artifact")), "index.html#faq"]];
const CSV = opt("--csv", "plans/faq_browser_check.csv");
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".json": "application/json", ".csv": "text/csv", ".css": "text/css", ".woff2": "font/woff2", ".svg": "image/svg+xml" };
const FLOOR_PX = 16;   // 12 pt: the smallest any text may be (css/dashboard.css)
const rows = [];
const record = (check, build, result, detail = "") => {
  rows.push({ check, build, result, detail: String(detail).replace(/\s+/g, " ").slice(0, 400), utc: new Date().toISOString().slice(0, 19) + "Z" });
  console.log(`${result.padEnd(14)} ${check} [${build}] ${rows[rows.length - 1].detail}`);
};
if (!CHROME) { console.error("INDETERMINATE: no Chrome found (set CHROME)"); process.exit(3); }
for (const [, dir] of BUILDS) if (!existsSync(dir)) { console.error(`no ${dir}: build both dashboards first`); process.exit(2); }

const PLANTED = process.env.PLANT_PINNED_BODY ? "<style>.faq-item .body p{font-size:16px !important}</style>" : "";
const hostPage = (content) => `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><style>body{font-size:16px;font-family:system-ui,sans-serif;line-height:1.4}</style>${PLANTED}</head><body>${content}</body></html>`;
const servers = {};
for (const [build, dir] of BUILDS) {
  const server = createServer((req, res) => {
    const rel = decodeURIComponent(new URL(req.url, "http://x").pathname).replace(/^\/+/, "") || "index.html";
    const file = path.join(dir, rel);
    if (!file.startsWith(dir) || !existsSync(file) || !TYPES[path.extname(file)]) { res.writeHead(404); res.end("not found"); return; }
    res.writeHead(200, { "content-type": TYPES[path.extname(file)] });
    if (build === "artifact" && rel === "index.html") res.end(hostPage(readFileSync(file, "utf8")));
    else if (PLANTED && rel === "faq.html") res.end(readFileSync(file, "utf8").replace("</head>", `${PLANTED}</head>`));
    else res.end(readFileSync(file));
  });
  await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
  servers[build] = server;
}

const b = await launch();
const cdp = await Cdp.open(b.ws);
let problems = [];
cdp.onEvent((method, p) => {
  if (method === "Runtime.exceptionThrown") problems.push(`exception: ${p.exceptionDetails.text} ${(p.exceptionDetails.exception || {}).description || ""}`);
  if (method === "Runtime.consoleAPICalled" && p.type === "error") problems.push(`console.error: ${p.args.map((a) => a.value ?? a.description ?? "").join(" ")}`);
  if (method === "Network.loadingFailed" && !p.canceled) problems.push(`request failed: ${p.errorText}`);
});
for (const m of ["Runtime", "Page", "Network"]) await cdp.send(`${m}.enable`);

async function open(build, target, width = 1280) {
  await cdp.send("Emulation.setDeviceMetricsOverride", { width, height: 900, deviceScaleFactor: 1, mobile: false });
  await cdp.send("Page.navigate", { url: "about:blank" });
  await sleep(100);
  problems = [];
  await cdp.send("Page.navigate", { url: `http://127.0.0.1:${servers[build].address().port}/${target}` });
  for (let i = 0; i < 200; i++) { if ((await cdp.eval("document.readyState")) === "complete") break; await sleep(50); }
  for (let i = 0; i < 200; i++) { if (await cdp.eval("!!document.querySelector('.faq-item table.data td')")) break; await sleep(100); }
  await sleep(400);
}

// What a reader sees of one build: the page root (the active page section in the artifact), the roles whose size is measured.
const rootOf = (build) => (build === "artifact" ? "#page-faq" : "body");
const ROLE_SELECTORS = (build) => {
  const r = rootOf(build);
  return { "page lead": `${r} .section-head .question`, "page title": `${r} .section-head h1`, "question heading": `${r} .faq-item h2`,
           "answer paragraph": `${r} .faq-item .body p`, "table cell": `${r} .faq-item table.data td`, "table head": `${r} .faq-item table.data th` };
};
const sizes = (build) => cdp.eval(`(() => { const o = { root: parseFloat(getComputedStyle(document.documentElement).fontSize) };
  for (const [k, s] of Object.entries(${JSON.stringify(ROLE_SELECTORS(build))})) { const e = document.querySelector(s); o[k] = e ? parseFloat(getComputedStyle(e).fontSize) : null; } return o; })()`);
const press = (id, n = 1) => cdp.eval(`for (let i = 0; i < ${n}; i++) document.getElementById('${id}').click()`);
const fmt = (o) => Object.entries(o).map(([k, v]) => `${k} ${v}`).join(", ");

// ---- the tables of the page: width against container, and words broken inside the word
const TABLES = (build) => `(() => Array.from(document.querySelectorAll('${rootOf(build)} .faq-item table')).map((t) => {
  const box = t.closest('.table-scroll') || t.parentElement; const cb = box.getBoundingClientRect(); const tb = t.getBoundingClientRect();
  let broken = 0, words = 0;
  for (const c of t.querySelectorAll('td, th')) {
    const text = (c.textContent || '').trim();
    if (!text || /\\s/.test(text)) continue;
    words++;
    const r = document.createRange(); r.selectNodeContents(c);
    const lines = new Set(Array.from(r.getClientRects()).map((x) => Math.round(x.top)));
    if (lines.size > 1) broken++;
  }
  const art = t.closest('article');
  return { article: art ? art.id : '', box: Math.round(cb.width), table: Math.round(tb.width), height: Math.round(tb.height), scrolls: box.scrollWidth > box.clientWidth + 1,
           cols: Array.from(t.querySelectorAll('thead th')).map((h) => Math.round(h.getBoundingClientRect().width)), broken, words };
}))()`;

try {
  for (const [build, , target] of BUILDS) {
    // ---- the page draws and logs nothing
    await open(build, target);
    await cdp.eval("localStorage.clear()");
    await open(build, target);
    const articles = await cdp.eval(`document.querySelectorAll('${rootOf(build)} .faq-item').length`);
    record("the FAQ page draws its questions, with no console error or failed request", build, articles > 0 && problems.length === 0 ? "PASS" : "FAIL", `${articles} questions; ${problems.join(" | ") || "no problem"}`);

    // ---- D: text roles at the default size
    const roles = Object.keys(ROLE_SELECTORS(build));
    const s0 = await sizes(build);
    const missing = roles.filter((r) => s0[r] === null);
    record("every text role is on the page", build, missing.length === 0 ? "PASS" : "FAIL", `${fmt(s0)}${missing.length ? `; missing: ${missing.join(", ")}` : ""}`);
    record("running text is not smaller than table text at the default size", build, s0["answer paragraph"] >= s0["table cell"] ? "PASS" : "FAIL", `answer ${s0["answer paragraph"]}px, table cell ${s0["table cell"]}px`);
    const ratio = s0["question heading"] / s0["answer paragraph"];
    record("a question heading is clearly but modestly larger than the answer text (1.1 to 1.4 times)", build, ratio >= 1.1 && ratio <= 1.4 ? "PASS" : "FAIL", `heading ${s0["question heading"]}px / answer ${s0["answer paragraph"]}px = ${ratio.toFixed(2)}`);
    record("the page lead is not smaller than the answer text", build, s0["page lead"] >= s0["answer paragraph"] ? "PASS" : "FAIL", `lead ${s0["page lead"]}px, answer ${s0["answer paragraph"]}px`);

    // ---- D: after A+ and after A- every role moves in the right direction
    await press("fs-inc");
    const up = await sizes(build);
    const stuckUp = roles.filter((r) => !(up[r] > s0[r]));
    record("A+ enlarges every text role: lead, headings, answer, table cell and table head", build, stuckUp.length === 0 ? "PASS" : "FAIL", `default [${fmt(s0)}] -> A+ [${fmt(up)}]${stuckUp.length ? `; did not grow: ${stuckUp.join(", ")}` : ""}`);
    await cdp.eval("localStorage.clear()");
    await open(build, target);
    await press("fs-dec");
    const down = await sizes(build);
    const stuckDown = roles.filter((r) => !(down[r] < s0[r] || (down[r] === FLOOR_PX && s0[r] >= FLOOR_PX)));
    record("A- shrinks every text role (until the 16 px floor)", build, stuckDown.length === 0 ? "PASS" : "FAIL", `default [${fmt(s0)}] -> A- [${fmt(down)}]${stuckDown.length ? `; did not shrink: ${stuckDown.join(", ")}` : ""}`);

    // ---- D: the whole range: 1, 2, 3 presses each way, then the ends
    await cdp.eval("localStorage.clear()");
    await open(build, target);
    const upWalk = [await sizes(build)];
    for (let i = 0; i < 30 && !(await cdp.eval("document.getElementById('fs-inc').disabled")); i++) { await press("fs-inc"); upWalk.push(await sizes(build)); }
    const grows = (key) => upWalk.every((v, i) => i === 0 || v[key] > upWalk[i - 1][key]);
    const badUp = roles.filter((r) => !grows(r));
    record("every A+ click enlarges every text role, up to the maximum", build, badUp.length === 0 && upWalk.length > 3 ? "PASS" : "FAIL", `answer paragraph ${upWalk.map((v) => v["answer paragraph"]).join(" -> ")}${badUp.length ? `; stuck: ${badUp.join(", ")}` : ""}`);
    await cdp.eval("localStorage.clear()");
    await open(build, target);
    const downWalk = [await sizes(build)];
    for (let i = 0; i < 30 && !(await cdp.eval("document.getElementById('fs-dec').disabled")); i++) { await press("fs-dec"); downWalk.push(await sizes(build)); }
    const shrinks = (key) => downWalk.every((v, i) => i === 0 || v[key] < downWalk[i - 1][key] || (v[key] === FLOOR_PX && downWalk[i - 1][key] === FLOOR_PX));
    const badDown = roles.filter((r) => !shrinks(r));
    const lowest = Math.min(...downWalk.flatMap((v) => roles.map((r) => v[r])));
    record("every A- click shrinks every text role, down to the minimum, never under 16 px", build, badDown.length === 0 && lowest >= FLOOR_PX ? "PASS" : "FAIL", `answer paragraph ${downWalk.map((v) => v["answer paragraph"]).join(" -> ")}; smallest ${lowest}px${badDown.length ? `; stuck: ${badDown.join(", ")}` : ""}`);
    await cdp.eval("localStorage.clear()");

    // ---- C: the tables
    await open(build, target);
    const tables = await cdp.eval(TABLES(build));
    const narrow = tables.filter((t) => t.table < t.box * 0.97 - 17);   // 17 px: a vertical scrollbar of the table's own box
    record("every table of the page spans the width of its container", build, tables.length >= 9 && narrow.length === 0 ? "PASS" : "FAIL", `${tables.length} tables; narrow: ${narrow.map((t) => `${t.article} ${t.table}/${t.box}px`).join("; ") || "none"}`);
    const brokenCells = tables.filter((t) => t.broken > 0);
    record("no cell of one word breaks inside the word, in any table", build, brokenCells.length === 0 ? "PASS" : "FAIL", `${tables.reduce((n, t) => n + t.words, 0)} one-word cells; broken: ${brokenCells.map((t) => `${t.article} ${t.broken}`).join("; ") || "none"}`);
    const checks = tables.find((t) => t.article === "faq-checks");
    const widest = checks ? Math.max(...checks.cols) : 0;
    record("the checks table: the result column is no wider than needed, the free-text column takes the rest", build,
      checks && checks.cols.length === 3 && checks.cols[2] === widest && checks.cols[1] < checks.cols[2] * 0.2 && checks.broken === 0 ? "PASS" : "FAIL",
      checks ? `columns ${checks.cols.join(" / ")} px in a table of ${checks.table} px (box ${checks.box} px), height ${checks.height} px, ${checks.broken} broken words` : "no checks table");

    // ---- B: the contents list
    const toc = await cdp.eval(`(() => { const n = document.querySelector('${rootOf(build)} nav.faq-toc'); if (!n) return null;
      const links = Array.from(n.querySelectorAll('a.faq-toc-link'));
      return { topics: n.querySelectorAll('.faq-toc-topic').length, links: links.length, withPop: links.filter((a) => a.hasAttribute('data-pop-from')).length,
               targets: links.every((a) => document.getElementById(a.getAttribute('data-scroll-to'))), questions: document.querySelectorAll('${rootOf(build)} .faq-item').length }; })()`);
    record("the contents list has a link for every question, under topic headings, and each link has its question", build,
      toc && toc.links === toc.questions && toc.topics >= 2 && toc.targets ? "PASS" : "FAIL", JSON.stringify(toc));
    record("some questions have a context text and some do not", build, toc && toc.withPop >= 3 && toc.withPop < toc.links ? "PASS" : "FAIL", toc ? `${toc.withPop} of ${toc.links}` : "no contents");

    try {
    const POP = `(() => { const p = document.querySelector('.gl-pop:not([hidden])'); if (!p) return null; const r = p.getBoundingClientRect(); const cs = getComputedStyle(p);
      const t = p.querySelector('.gl-pop-ctx'); return { text: t ? t.textContent.replace(/\\s+/g, ' ').trim() : null, left: r.left, right: r.right, top: r.top, bottom: r.bottom, w: innerWidth,
        size: parseFloat(getComputedStyle(t || p).fontSize), color: cs.color, back: cs.backgroundColor }; })()`;
    const first = await cdp.eval(`(() => { const a = document.querySelector('${rootOf(build)} nav.faq-toc a.faq-toc-link[data-pop-from]'); if (!a) return null;
      const src = document.getElementById(a.getAttribute('data-pop-from')); return { id: a.getAttribute('data-scroll-to'), ctx: src ? src.textContent.replace(/\\s+/g, ' ').trim() : null }; })()`);
    const centre = () => cdp.eval(`(() => { const a = document.querySelector('${rootOf(build)} nav.faq-toc a.faq-toc-link[data-pop-from]'); a.scrollIntoView({ block: 'center' }); const r = a.getBoundingClientRect(); return { x: r.left + 20, y: r.top + r.height / 2 }; })()`);
    // a real hover
    await cdp.eval("document.activeElement && document.activeElement.blur()");
    const pt = await centre();
    await cdp.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 1, y: 1 });
    await sleep(450);
    await cdp.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: pt.x, y: pt.y });
    let hov = null;
    for (let i = 0; i < 40 && !hov; i++) { await sleep(100); hov = await cdp.eval(POP); }
    const inView = (p) => p && p.left >= 0 && p.right <= p.w && p.bottom > p.top;
    record("hovering a contents entry shows its context in a popup", build, first && hov && hov.text && hov.text === first.ctx && inView(hov) ? "PASS" : "FAIL", `${JSON.stringify(hov)} expected "${first && first.ctx}"`);
    // the popup follows the type scale and is readable in both themes
    record("the popup text is at least 16 px and follows the text size", build, hov && hov.size >= FLOOR_PX ? "PASS" : "FAIL", `${hov && hov.size}px`);
    // a real Tab key from the element before the entry
    await cdp.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 1, y: 1 });
    await sleep(600);
    await cdp.eval(`(() => { document.activeElement && document.activeElement.blur(); const a = document.querySelector('${rootOf(build)} nav.faq-toc a.faq-toc-link[data-pop-from]');
      const tmp = document.createElement('button'); tmp.id = 'faq-tab-start'; tmp.textContent = 'start'; tmp.style.cssText = 'position:fixed;left:0;top:0;opacity:0.01'; a.parentElement.insertBefore(tmp, a); tmp.focus(); })()`);
    await cdp.send("Input.dispatchKeyEvent", { type: "keyDown", key: "Tab", code: "Tab", windowsVirtualKeyCode: 9 });
    await cdp.send("Input.dispatchKeyEvent", { type: "keyUp", key: "Tab", code: "Tab", windowsVirtualKeyCode: 9 });
    let foc = null;
    for (let i = 0; i < 30 && !foc; i++) { await sleep(100); foc = await cdp.eval(POP); }
    const focused = await cdp.eval("(document.activeElement && document.activeElement.getAttribute('data-scroll-to')) || null");
    record("moving to a contents entry with the Tab key shows its context in a popup", build, first && foc && foc.text === first.ctx && focused === first.id ? "PASS" : "FAIL", `focus on ${focused}; ${JSON.stringify(foc)}`);
    await cdp.eval("document.getElementById('faq-tab-start') && document.getElementById('faq-tab-start').remove()");
    // popup text in both themes: contrast of its text on its background
    const contrastOf = () => cdp.eval(`(() => { const p = document.querySelector('.gl-pop:not([hidden])'); if (!p) return null; const parse = (c) => c.match(/[0-9.]+/g).map(Number);
      const lum = (m) => { const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }; return 0.2126 * f(m[0]) + 0.7152 * f(m[1]) + 0.0722 * f(m[2]); };
      const t = p.querySelector('.gl-pop-ctx') || p; const a = lum(parse(getComputedStyle(t).color)), c = lum(parse(getComputedStyle(p).backgroundColor)); return (Math.max(a, c) + 0.05) / (Math.min(a, c) + 0.05); })()`);
    const ratios = {};
    for (const theme of ["light", "dark"]) {
      await cdp.eval(`document.documentElement.dataset.theme = '${theme}'`);
      await sleep(100);
      ratios[theme] = await contrastOf();
    }
    await cdp.eval("delete document.documentElement.dataset.theme");
    record("the popup text has contrast of at least 4.5 in the light and the dark theme", build, ratios.light >= 4.5 && ratios.dark >= 4.5 ? "PASS" : "FAIL", `light ${ratios.light && ratios.light.toFixed(2)}, dark ${ratios.dark && ratios.dark.toFixed(2)}`);
    // the popup after A+: bigger
    await press("fs-inc", 2);
    await cdp.eval(`document.querySelector('${rootOf(build)} nav.faq-toc a.faq-toc-link[data-pop-from]').focus()`);
    let big = null;
    for (let i = 0; i < 30 && !big; i++) { await sleep(100); big = await cdp.eval(POP); }
    record("the popup text grows with A+", build, big && hov && big.size > hov.size ? "PASS" : "FAIL", `${hov && hov.size}px -> ${big && big.size}px`);
    await cdp.eval("localStorage.clear()");
    // the context is also on the page itself: reachable without hover (touch)
    await open(build, target);
    const visibleCtx = await cdp.eval(`(() => { const ps = Array.from(document.querySelectorAll('${rootOf(build)} .faq-item p.faq-context')); return { n: ps.length, shown: ps.filter((p) => p.getClientRects().length > 0 && getComputedStyle(p).visibility !== 'hidden').length }; })()`);
    record("every context text is also shown with its question, so it is reachable without hover (touch)", build, visibleCtx.n >= 3 && visibleCtx.n === visibleCtx.shown ? "PASS" : "FAIL", JSON.stringify(visibleCtx));
    // a real click on an entry far down the list scrolls to its question, and leaves the page and the address alone
    const lastId = await cdp.eval(`(() => { const l = Array.from(document.querySelectorAll('${rootOf(build)} nav.faq-toc a.faq-toc-link')).pop(); l.scrollIntoView({ block: 'center' }); const r = l.getBoundingClientRect(); window.__pt = { x: r.left + 20, y: r.top + r.height / 2 }; return l.getAttribute('data-scroll-to'); })()`);
    const before = await cdp.eval("({ hash: location.hash, y: scrollY })");
    const cp = await cdp.eval("window.__pt");
    await cdp.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: cp.x, y: cp.y });
    await cdp.send("Input.dispatchMouseEvent", { type: "mousePressed", x: cp.x, y: cp.y, button: "left", clickCount: 1 });
    await cdp.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: cp.x, y: cp.y, button: "left", clickCount: 1 });
    await sleep(900);
    const after = await cdp.eval(`(() => { const t = document.getElementById(${JSON.stringify(lastId)}); const r = t.getBoundingClientRect(); const nav = document.querySelector('.topnav');
      return { hash: location.hash, y: scrollY, top: Math.round(r.top), navBottom: nav ? Math.round(nav.getBoundingClientRect().bottom) : 0, h: innerHeight,
               pageActive: ${build === "artifact" ? "!!document.querySelector('#page-faq.active')" : "true"} }; })()`);
    const moved = after.y > before.y + 100;
    const placed = after.top >= after.navBottom - 2 && after.top < after.h * 0.6;
    const addressOk = build === "artifact" ? after.hash === "#faq" && after.pageActive : true;
    record("clicking a contents entry scrolls to its question, below the sticky header, and keeps the FAQ page open", build, moved && placed && addressOk ? "PASS" : "FAIL", `before ${JSON.stringify(before)} after ${JSON.stringify(after)}`);
    await cdp.eval("localStorage.clear()");
    } catch (e) {
      record("the contents list can be driven by hover, Tab key and click", build, "FAIL", `the interaction stopped: ${e.message}`);
    }

    // ---- no sideways scroll of the page at phone width, at the default and the largest size
    for (const big of [false, true]) {
      await open(build, target, 400);
      if (big) { await cdp.eval("for (let i = 0; i < 20; i++) document.getElementById('fs-inc').click()"); await sleep(300); }
      const w = await cdp.eval("({ scroll: document.documentElement.scrollWidth, body: document.body.scrollWidth })");
      record(`the FAQ page does not scroll sideways at 400 px${big ? " with the largest text" : ""}`, build, w.scroll <= 400 && w.body <= 400 ? "PASS" : "FAIL", JSON.stringify(w));
      await cdp.eval("localStorage.clear()");
    }
  }
} finally {
  cdp.close();
  await stopChrome(b);
  for (const s of Object.values(servers)) s.close();
}
writeFileSync(CSV, ["check,build,result,detail,utc", ...rows.map((r) => [r.check, r.build, r.result, r.detail, r.utc].map((x) => `"${String(x).replace(/"/g, '""')}"`).join(","))].join("\n") + "\n");
const failed = rows.filter((r) => r.result !== "PASS");
console.log(`${rows.length - failed.length} of ${rows.length} checks passed; wrote ${CSV}`);
process.exit(failed.length ? 1 : 0);
