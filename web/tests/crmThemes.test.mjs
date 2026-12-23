// The CRM's Customize themes (owner approved 22 Dec 2026, D-357 to D-359): every color and chart choice, light and dark,
// read from styles/tokens.css (the only place the values live) and measured (UX-16). Real values, no browser.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { CHART_COLORS, COLORS, DARK_READY, DEFAULT_LOOK, DISPLAY_FONTS, FONTS, RADII, SCALES, fontHref, lookAttributes, normaliseLook } from "../src/crmLook.js";

const css = readFileSync(new URL("../src/styles/tokens.css", import.meta.url), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
const rules = [...css.matchAll(/([^{}]+)\{([^{}]*)\}/g)].map(([, sel, body]) => ({ sel: sel.trim(), vars: Object.fromEntries([...body.matchAll(/(--[\w-]+):\s*([^;]+);/g)].map((m) => [m[1], m[2].trim()])) }));

// The variables <html> has for a set of data-crm-* attributes: the rules that match, weakest first.
function matches(sel, attrs) {
  const s = sel.replace(/^:root/, "");
  const has = (part) => { const m = part.match(/^\[data-crm-([\w]+)(?:="([^"]+)")?\]$/); return m && attrs[m[1]] !== undefined && (m[2] === undefined || attrs[m[1]] === m[2]); };
  const is = s.match(/^:is\((.+)\)$/);
  if (is) return is[1].split(",").some((p) => has(p.trim()));
  const not = s.match(/:not\((\[[^\]]+\])\)$/);
  const parts = (not ? s.slice(0, not.index) : s).match(/\[[^\]]+\]/g) ?? [];
  return sel.startsWith(":root") && (!s || parts.length > 0) && !/ /.test(s.replace(/"[^"]*"/g, "")) && parts.every(has) && !(not && has(not[1]));
}
const weight = (sel) => (sel.match(/\[/g) ?? []).length;
function themeOf(attrs) {
  const v = {};
  for (const r of rules.map((x, i) => ({ ...x, i })).filter((x) => matches(x.sel, attrs)).sort((a, b) => weight(a.sel) - weight(b.sel) || a.i - b.i)) Object.assign(v, r.vars);
  return v;
}

// Colors to linear sRGB with alpha: hex, rgba, oklch, var() and color-mix() (in oklab, or with transparent).
const lin = (c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
const gam = (c) => (c <= 0.0031308 ? 12.92 * c : 1.055 * c ** (1 / 2.4) - 0.055);
const fromLab = ([L, a, b]) => {
  const [l, m, s] = [L + 0.3963377774 * a + 0.2158037573 * b, L - 0.1055613458 * a - 0.0638541728 * b, L - 0.0894841775 * a - 1.291485548 * b].map((x) => x ** 3);
  return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s].map((x) => Math.min(1, Math.max(0, x)));
};
const toLab = ([r, g, b]) => {
  const [l, m, s] = [0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b].map(Math.cbrt);
  return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
};
const topLevel = (s) => { const out = []; let d = 0, cur = ""; for (const ch of s) { if (ch === "(") d++; if (ch === ")") d--; if (ch === "," && !d) { out.push(cur.trim()); cur = ""; } else cur += ch; } return [...out, cur.trim()]; };
function color(x, v) {
  x = x.trim();
  let m;
  if ((m = x.match(/^var\((--[\w-]+)\)$/))) { assert.ok(v[m[1]], `${m[1]} is defined`); return color(v[m[1]], v); }
  if (x === "black") return { rgb: [0, 0, 0], a: 1 };
  if (x === "white") return { rgb: [1, 1, 1], a: 1 };
  if ((m = x.match(/^#([0-9a-f]{6})$/i))) return { rgb: [0, 2, 4].map((i) => lin(parseInt(m[1].slice(i, i + 2), 16) / 255)), a: 1 };
  if ((m = x.match(/^rgba\((.+)\)$/))) { const [r, g, b, a] = m[1].split(",").map(Number); return { rgb: [r, g, b].map((c) => lin(c / 255)), a }; }
  if ((m = x.match(/^oklch\(([\d.]+)(%?) ([\d.]+) ([\d.]+)(?: \/ ([\d.]+)%)?\)$/))) { const h = (m[4] * Math.PI) / 180, C = +m[3]; return { rgb: fromLab([m[2] ? m[1] / 100 : +m[1], C * Math.cos(h), C * Math.sin(h)]), a: m[5] ? m[5] / 100 : 1 }; }
  if ((m = x.match(/^color-mix\((.+)\)$/))) {
    const [, one, two] = topLevel(m[1]);
    const pct = +one.match(/([\d.]+)%$/)[1] / 100, a = color(one.replace(/\s[\d.]+%$/, ""), v);
    if (two === "transparent") return { rgb: a.rgb, a: a.a * pct };
    const A = toLab(a.rgb), B = toLab(color(two, v).rgb);
    return { rgb: fromLab(A.map((n, i) => n * pct + B[i] * (1 - pct))), a: 1 };
  }
  throw new Error(`unknown color ${x}`);
}
const over = (f, b) => (f.a === 1 ? f.rgb : f.rgb.map((c, i) => lin(gam(c) * f.a + gam(b[i]) * (1 - f.a))));
const lum = ([r, g, b]) => 0.2126 * r + 0.7152 * g + 0.0722 * b;
const contrast = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
function ratio(v, fg, bg, base = "--zella-card") { const b = over(color(`var(${bg})`, v), color(`var(${base})`, v).rgb); return contrast(over(color(`var(${fg})`, v), b), b); }

const MODES = ["light", "dark"];
const attrsFor = (color, mode) => ({ ...(color === "default" ? {} : { color }), ...(mode === "dark" ? { mode } : {}) });

test("17 theme colors plus Zella Voice's own, each with all five shades and a text shade in tokens.css", () => {
  assert.equal(COLORS.length, 18);
  assert.equal(COLORS[0][0], "default");
  assert.deepEqual(CHART_COLORS.map(([k]) => k), COLORS.map(([k]) => k));
  const v = themeOf({});
  for (const [k] of COLORS.slice(1)) for (const s of [["yellow", "lime", "green"].includes(k) ? 800 : 700, 600, 500, 400, 300, 200]) assert.match(v[`--zella-palette-${k}-${s}`] ?? "", /^oklch\(/, `${k} ${s}`);
  // the kit's exact pink (the palette the owner chose from)
  assert.equal(v["--zella-palette-pink-600"], "oklch(59.2% 0.249 0.584)");
});

for (const mode of MODES) for (const [k] of COLORS) {
  test(`contrast: ${k}, ${mode}`, () => {
    const v = themeOf(attrsFor(k, mode));
    assert.ok(ratio(v, "--zella-on-primary", "--zella-primary") >= 4.5, `button text ${ratio(v, "--zella-on-primary", "--zella-primary").toFixed(2)}`);
    assert.ok(ratio(v, "--zella-on-primary", "--zella-primary-hover") >= 4.5, `button text under the pointer ${ratio(v, "--zella-on-primary", "--zella-primary-hover").toFixed(2)}`);
    for (const bg of ["--zella-card", "--zella-bg", "--zella-subtle", "--zella-alt", "--zella-nav-active"]) {
      for (const fg of ["--zella-text", "--zella-text-2", "--zella-text-secondary", "--zella-text-faint", "--zella-primary-text"]) {
        if (bg === "--zella-nav-active" && !["--zella-text", "--zella-primary-text"].includes(fg)) continue;   // a selected item's words
        const r = ratio(v, fg, bg);
        // the theme's own tint under its own text is only the icon of a selected item: 3:1 (WCAG 1.4.11)
        assert.ok(r >= (bg === "--zella-nav-active" && fg === "--zella-primary-text" ? 3 : 4.5), `${fg} on ${bg}: ${r.toFixed(2)}`);
      }
      assert.ok(ratio(v, "--zella-primary-ring", bg === "--zella-nav-active" ? "--zella-card" : bg) >= 3, `focus ring on ${bg}`);
    }
    for (const s of ["success", "info", "warning", "danger"]) assert.ok(ratio(v, `--zella-${s}`, `--zella-${s}-bg`) >= 4.5, `${s} words on their tint`);
    // yellow's and lime's exact kit shade is a hair under 3:1 on white; the chart's numbers are always written out too
    assert.ok(ratio(v, "--zella-chart-1", "--zella-card") >= (["yellow", "lime"].includes(k) ? 2.9 : 3), "the main chart line");
  });
}

test("a theme never changes a status color, and no theme is set without an attribute", () => {
  const base = themeOf({});
  for (const [k] of COLORS.slice(1)) {
    const v = themeOf({ color: k, chart: k });
    for (const s of ["success", "info", "warning", "danger"]) for (const p of ["", "-bg", "-border"]) assert.equal(v[`--zella-${s}${p}`], base[`--zella-${s}${p}`], `${k} ${s}${p}`);
    assert.equal(v["--zella-chart-1"], `var(--zella-palette-${k}-600)`);
    assert.equal(v["--zella-chart-5"], `var(--zella-palette-${k}-200)`);
  }
  assert.equal(base["--zella-primary"], "#0B0F1A");
  assert.equal(base["--zella-primary-text"], "var(--zella-primary)");
  assert.equal(base["--zella-spacing"], "4px");
  assert.deepEqual(lookAttributes(DEFAULT_LOOK), {}, "the default look puts nothing on the page");
});

test("scale: text never under 12px, and XS keeps the 44px target for a finger", () => {
  for (const s of SCALES.filter((x) => x !== "none")) for (const t of ["xs", "sm", "base", "md", "lg"]) assert.ok(parseFloat(themeOf({ scale: s })[`--zella-text-${t}`]) >= 12, `${s} ${t}`);
  assert.equal(themeOf({ scale: "sm" })["--zella-tap-min"], "44px");
  assert.match(css, /@media \(pointer: fine\) \{\s*:root\[data-crm-scale="sm"\] \{ --zella-spacing: 3\.56px; \} \}/, "tighter spacing only with a mouse");
  assert.equal((css.match(/data-crm-scale="sm"\] \{[^}]*--zella-spacing/g) ?? []).length, 1);
});

test("every radius, scale and font choice has its rule; each font is one request, made only when picked", () => {
  for (const r of RADII) assert.match(css, new RegExp(`data-crm-radius="${r}"`));
  for (const s of SCALES.filter((x) => x !== "none")) assert.match(css, new RegExp(`data-crm-scale="${s}"`));
  for (const [k, name] of FONTS.slice(1)) { assert.match(css, new RegExp(`data-crm-font="${k}"\\] \\{ --zella-font: "${name}"`)); assert.match(fontHref(k), /^https:\/\/fonts\.googleapis\.com\/css2\?family=/); assert.equal((fontHref(k).match(/family=/g) ?? []).length, 1); }
  for (const [k, name] of DISPLAY_FONTS.slice(1)) assert.match(css, new RegExp(`data-crm-display="${k}"\\] \\{ --zella-display: "${name}"`));
  assert.equal(fontHref("default"), null);
});

test("a saved look is checked against the choices; anything unknown gives the default", () => {
  assert.deepEqual(normaliseLook(null), DEFAULT_LOOK);
  assert.deepEqual(normaliseLook("pink"), DEFAULT_LOOK);
  assert.deepEqual(normaliseLook({ color: "pink", radius: "xl", scale: "huge", font: "url(x)", layout: "full", extra: 1 }), { ...DEFAULT_LOOK, color: "pink", radius: "xl", layout: "full" });
  assert.equal(normaliseLook({ color: "constructor" }).color, "default");
});

test("dark is built and measured but stays hidden until every page reads well in it", () => {
  assert.equal(DARK_READY, false);
  assert.equal(normaliseLook({ mode: "dark" }).mode, "light", "a saved dark choice is ignored until then");
  const panel = readFileSync(new URL("../src/customize/CustomizePanel.jsx", import.meta.url), "utf8");
  assert.match(panel, /\{DARK_READY \? <Toggles label="Color schema:"/);
});

test("themes are for the signed in CRM only: one hook puts the attributes on, and takes them off", () => {
  const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  const app = read("BusinessApp.jsx");
  assert.equal((app.match(/useCrmLook\(/g) ?? []).length, 1);
  assert.ok(app.indexOf("useCrmLook(") > app.indexOf("function Workspace(") && app.indexOf("useCrmLook(") < app.indexOf("function BusinessHome("), "inside the signed in workspace");
  for (const f of ["OwnerDashboard.jsx", "App.jsx", "BusinessAuth.jsx", "signup/SignupApp.jsx"]) assert.doesNotMatch(read(f), /useCrmLook|data-crm-/, f);
  assert.doesNotMatch(read("appearance.js").replace(/^\s*\/\/.*$/gm, ""), /useCrmLook|data-crm-/, "the store only stores");
});

// Found by eye (22 Dec 2026): Settings' main button had fixed white text through its own alias of the primary color, so it
// was unreadable under the nine lighter theme colors. Aliases are followed, whichever stylesheet names them. Sign in and the
// admin dashboard have their own stylesheets and are never themed, so theirs are left out.
test("no stylesheet puts fixed white on the theme or danger color, or writes with the raw theme color", async () => {
  const { readdirSync } = await import("node:fs");
  const dir = new URL("../src/", import.meta.url);
  const sheets = readdirSync(dir, { recursive: true }).filter((f) => f.endsWith(".css") && !/^(dev\/|App\.css|Owner|CreateBusinessWizard)|tokens\.css$/.test(f)).map((f) => [f, readFileSync(new URL(f, dir), "utf8").replace(/\/\*[\s\S]*?\*\//g, "")]);
  const aliasesOf = (token) => {
    const names = new Set([token]);
    for (let grew = true; grew;) { grew = false; for (const [, s] of sheets) for (const m of s.matchAll(/(--[\w-]+):\s*var\((--[\w-]+)\)/g)) if (names.has(m[2]) && !names.has(m[1])) { names.add(m[1]); grew = true; } }
    return [...names].join("|");
  };
  const primary = aliasesOf("--zella-primary"), danger = aliasesOf("--zella-danger");
  const bad = [];
  for (const [f, s] of sheets) for (const [, sel, body] of s.matchAll(/([^{}]+)\{([^{}]*)\}/g)) {
    if (new RegExp(`background(-color)?:[^;]*var\\((${primary}|${danger})\\)\\s*(;|$)`).test(body) && /(^|[;\s])color:\s*(#fff(fff)?|white)\b/i.test(body)) bad.push(`${f} ${sel.trim().slice(0, 60)}: fixed white`);
    if (!/\.pn-live/.test(sel) && new RegExp(`(^|[;\\s])color:\\s*var\\((${primary})\\)`).test(body)) bad.push(`${f} ${sel.trim().slice(0, 60)}: raw theme color as text`);
  }
  assert.deepEqual(bad, []);
});
