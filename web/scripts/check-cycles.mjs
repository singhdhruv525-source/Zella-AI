// Fails when the app's static imports form a cycle (A imports B, B imports A, directly or through other files).
// Cycles make module start-up order fragile: a value can be read before its file has run. Dynamic import() is not
// counted, because it runs later. Usage: node scripts/check-cycles.mjs [--root <dir>]
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs";
import { dirname, join, normalize, relative } from "node:path";

const rootArg = process.argv.indexOf("--root");
const ROOT = rootArg > 0 ? process.argv[rootArg + 1] : new URL("../src", import.meta.url).pathname;

const files = [];
(function walk(dir) {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) { if (name !== "node_modules") walk(p); }
    else if (/\.(jsx?|mjs)$/.test(name) && !/\.test\./.test(name)) files.push(p);
  }
})(ROOT);
const known = new Set(files);

function resolve(from, spec) {
  if (!spec.startsWith(".")) return null;
  const base = normalize(join(dirname(from), spec));
  for (const c of [base, `${base}.js`, `${base}.jsx`, `${base}.mjs`, join(base, "index.js"), join(base, "index.jsx")]) {
    if (known.has(c) && existsSync(c)) return c;
  }
  return null;
}

const STATIC = /^\s*(?:import|export)\s[^;]*?\sfrom\s+["']([^"']+)["']|^\s*import\s+["']([^"']+)["']/gm;
const graph = new Map(files.map((f) => {
  const out = [];
  for (const m of readFileSync(f, "utf8").matchAll(STATIC)) { const r = resolve(f, m[1] ?? m[2]); if (r) out.push(r); }
  return [f, out];
}));

// Tarjan's strongly connected components: any component with more than one file (or a self import) is a cycle.
let index = 0;
const stack = [], onStack = new Set(), idx = new Map(), low = new Map(), cycles = [];
function visit(v) {
  idx.set(v, index); low.set(v, index); index++; stack.push(v); onStack.add(v);
  for (const w of graph.get(v)) {
    if (!idx.has(w)) { visit(w); low.set(v, Math.min(low.get(v), low.get(w))); }
    else if (onStack.has(w)) low.set(v, Math.min(low.get(v), idx.get(w)));
  }
  if (low.get(v) === idx.get(v)) {
    const comp = []; let w;
    do { w = stack.pop(); onStack.delete(w); comp.push(w); } while (w !== v);
    if (comp.length > 1 || graph.get(v).includes(v)) cycles.push(comp);
  }
}
for (const f of files) if (!idx.has(f)) visit(f);

if (cycles.length) {
  console.error(`check-cycles: ${cycles.length} import cycle(s)`);
  for (const c of cycles) console.error("  " + c.map((f) => relative(ROOT, f)).sort().join(" <-> "));
  process.exit(1);
}
console.log(`check-cycles: 0 cycles in ${files.length} files`);
