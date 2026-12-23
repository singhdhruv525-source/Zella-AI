// UX-22, REQ-WEB-01: customer link pages ship without admin code. Tailwind and the shadcn bridge (styles/kit.css, about
// 12.5 kB gzip) are fetched only when the admin dashboard, the CRM or a development page opens, never with the
// stylesheet every page loads. The production build is checked: the stylesheet index.html links holds no Tailwind, and
// the kit's stylesheet is fetched only through kitLoad.js.
import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, readdirSync, rmSync, statSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { build } from "vite";

const SRC = fileURLToPath(new URL("../src/", import.meta.url));
const read = (p) => readFileSync(join(SRC, p), "utf8");
const TAILWIND = /tailwindcss v\d|--tw-[a-z]|@layer\s+theme|\.tw\\:/;

test("the stylesheet every page loads holds no Tailwind or shadcn bridge", () => {
  const index = read("index.css");
  assert.doesNotMatch(index, /tailwindcss|tw-animate-css|shadcn-bridge|zv-base/);
  assert.doesNotMatch(read("main.jsx"), /kit\.css|tailwindcss/);
  const kit = read("styles/kit.css");
  for (const part of ["tailwindcss/theme.css", "tailwindcss/utilities.css", "tw-animate-css", "./shadcn-bridge.css", "./zv-base.css"]) assert.ok(kit.includes(`"${part}"`), part);
  // Tailwind: the prefix goes on both imports, the theme's variables and the utilities (audit FE1)
  for (const part of ["theme", "utilities"]) assert.match(kit, new RegExp(`@import "tailwindcss/${part}\\.css" layer\\(${part}\\) prefix\\(tw\\);`), part);
});

test("only kitLoad.js fetches the kit's stylesheet, and only the admin dashboard, the CRM, the self sign-up and dev pages wait for it", () => {
  const files = [];
  const walk = (d) => { for (const n of readdirSync(d)) { const p = join(d, n); if (statSync(p).isDirectory()) walk(p); else if (/\.(jsx?|css)$/.test(n)) files.push(p.slice(SRC.length)); } };
  walk(SRC);
  const importers = files.filter((f) => /kit\.css["']/.test(read(f)));
  assert.deepEqual(importers, ["kitLoad.js"]);
  assert.match(read("kitLoad.js"), /import\("\.\/styles\/kit\.css"\)/, "a dynamic import, so it is its own file");
  const app = read("App.jsx");
  assert.match(app, /<KitStyles\b.*?\}?><OwnerDashboard /);
  assert.match(app, /<KitStyles\b.*?\}?><BusinessApp \/><\/KitStyles>/);
  assert.match(app, /\["admin", "business", "signup"\]\.includes\(publicRoute\(/, "fetched early only for the two apps and the self sign-up");
  assert.match(app, /<KitStyles\b.*?\}?><Suspense\b.*?><SignupApp \/><\/Suspense><\/KitStyles>/);
  // no customer page reaches for it
  for (const page of ["Reschedule.jsx", "Unsubscribe.jsx", "WaitlistOffer.jsx", "DocumentPage.jsx", "StatusPage.jsx", "LegalPage.jsx", "BrokenLink.jsx", "NotFound.jsx", "ContinuePlan.jsx"]) {
    assert.doesNotMatch(read(page), /KitStyles|kitLoad|kit\.css|components\/ui\//, page);
  }
});

test("built: index.html's stylesheets hold no Tailwind; the kit is its own stylesheet", async () => {
  process.env.VITE_SUPABASE_URL ??= "https://abcd.supabase.co";
  process.env.VITE_SUPABASE_PUBLISHABLE_KEY ??= "fake-test-publishable-key";
  const out = mkdtempSync(join(tmpdir(), "zv-kitcss-"));
  try {
    await build({ root: fileURLToPath(new URL("..", import.meta.url)), logLevel: "silent", build: { outDir: out, emptyOutDir: true, manifest: true } });
    const manifest = JSON.parse(readFileSync(join(out, ".vite/manifest.json"), "utf8"));
    const html = readFileSync(join(out, "index.html"), "utf8");
    const linked = [...html.matchAll(/<link[^>]+rel="stylesheet"[^>]+href="\/([^"]+\.css)"/g)].map((m) => m[1]);
    assert.ok(linked.length >= 1, "index.html links the app's stylesheet");
    for (const f of linked) assert.doesNotMatch(readFileSync(join(out, f), "utf8"), TAILWIND, f);
    // a customer page that is its own chunk (documents) brings no stylesheet of its own
    assert.equal(manifest["src/DocumentPage.jsx"]?.css, undefined);
    const kit = manifest["src/styles/kit.css"]?.file;
    assert.ok(kit, "kit.css is its own file");
    assert.ok(!linked.includes(kit));
    const css = readFileSync(join(out, kit), "utf8");
    assert.match(css, /tailwindcss v\d/);
    // every utility keeps the tw: prefix, so an older class name such as "hidden" or "border" gets no new styling
    assert.match(css, /\.tw\\:flex\{/);
    assert.doesNotMatch(css, /[},{;]\.(flex|grid|block|inline|hidden|border|container|relative|absolute|fixed|sticky|rounded|shadow|truncate|underline|table|visible|p-\d|m-\d|gap-\d|text-sm|w-full)(?=[{,:.])/);
    for (const [k, v] of Object.entries(manifest)) if (v.isEntry) assert.ok(!(v.css ?? []).includes(kit), `${k} does not link the kit`);
  } finally { rmSync(out, { recursive: true, force: true }); }
});

test("a failed kit stylesheet load is tried again on the next render, not kept by React.lazy", () => {
  // React.lazy keeps a rejected load for good, so KitStyles makes a new lazy component when the load fails
  const kit = read("KitStyles.jsx");
  assert.match(kit, /let Ready = ready\(\);/);
  assert.match(kit, /\.catch\(\(error\) => \{ Ready = ready\(\); throw error; \}\)/);
});

test("admin filter selects are 44px tall on touch screens", () => {
  // native selects can't carry an invisible tap box, so on a coarse pointer they are drawn at the tap minimum
  const css = read("styles/components.css");
  assert.match(css, /@media \(pointer: coarse\) \{\n  \.ao-filter select,\n  \.op-filters select \{ height: auto; min-height: var\(--zella-tap-min\); \}\n\}/);
});
