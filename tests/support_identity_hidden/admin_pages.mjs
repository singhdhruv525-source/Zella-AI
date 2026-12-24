// Which database functions Zella Voice's own admin pages name (D-363): every file under web/src/admin and the business wizard, and all
// they import, for tests/support_identity_hidden/run.sh. A function an admin page can call is not proof that a team member acted.
//   node admin_pages.mjs <repo>          one function name per line
//   node admin_pages.mjs <repo> --files  the files read
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

const src = join(resolve(process.argv[2]), "web/src");
const isCode = (f) => /\.(jsx?|mjs|tsx?)$/.test(f) && !/\.test\./.test(f);
const walk = (d) => readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(join(d, e.name)) : [join(d, e.name)]));
const find = (p) => [p, ...[".js", ".jsx", ".mjs", ".ts", ".tsx", "/index.js", "/index.jsx"].map((x) => p + x)].find((f) => existsSync(f) && statSync(f).isFile());

const seen = new Set(), names = new Set();
const todo = [...walk(join(src, "admin")).filter(isCode), join(src, "CreateBusinessWizard.jsx")];
while (todo.length) {
  const f = todo.pop();
  if (seen.has(f)) continue;
  seen.add(f);
  const text = readFileSync(f, "utf8");
  for (const [n] of text.matchAll(/\bzella_[a-z0-9_]+/g)) names.add(n);
  for (const m of text.matchAll(/(?:from\s*|import\s*\(\s*|import\s+)["'](\.[^"']+)["']/g)) {
    const to = find(resolve(dirname(f), m[1]));
    if (to && isCode(to)) todo.push(to);
  }
}
console.log([...(process.argv.includes("--files") ? seen : names)].sort().join("\n"));
