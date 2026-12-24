// The quoted words of the functions Zella Voice's side has in the SQL files that wait to be deployed (D-363), which the isolated copy of
// production doesn't have yet, for tests/support_identity_hidden/run.sh. Standard input: the functions known to be ours or to read who
// is staff, one per line, and with a + those signed-in people may call already. Output: "<function> <word>" for every word in a function that is one of them, calls one, is named
// zella_admin_ or zella_platform_, or isn't given to signed-in people.
//   node pending_words.mjs <repo> <file to leave out>
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

const [repo, skip] = process.argv.slice(2);
const given = readFileSync(0, "utf8").split("\n").filter(Boolean);
const ours = new Set(given.filter((n) => !n.startsWith("+"))), open = new Set(given.filter((n) => n.startsWith("+")).map((n) => n.slice(1)));
const dir = join(repo, "docs/admin/deploy-order.d");
const files = readdirSync(dir).filter((f) => f.endsWith(".txt")).map((f) => f.replace(/^\d{12}-/, "").replace(/\.txt$/, ""))
  .filter((n) => n !== skip && existsSync(join(repo, "sql", `${n}.sql`)));
const out = new Set(), fns = [];
let read = 0;
for (const n of files) {
  const sql = readFileSync(join(repo, "sql", `${n}.sql`), "utf8").replace(/--[^\n]*/g, "");
  for (const m of sql.matchAll(/create\s+(?:or\s+replace\s+)?function\s+(?:public\.)?([a-z0-9_]+)\s*\([\s\S]*?\bas\s+(\$[a-z0-9_]*\$)([\s\S]*?)\2/gi)) {
    read += 1;
    const signedIn = open.has(m[1]) || new RegExp(`grant\\s+execute\\s+on\\s+function[^;]*\\b${m[1]}\\b[^;]*\\bto\\b[^;]*\\bauthenticated\\b`, "i").test(sql);
    fns.push({ name: m[1], body: m[3], mine: ours.has(m[1]) || /^zella_(admin|platform)_/.test(m[1]) || !signedIn });
  }
}
for (const f of fns) {
  const calls = [...f.body.matchAll(/\b([a-z][a-z0-9_]+)\s*\(/g)].map((c) => c[1]);
  if (f.mine || /\bplatform_admins\b/.test(f.body) || calls.some((c) => ours.has(c))) {
    // a word an action is only compared with (where, and, or; when … then) is read, not written (writers.sql says the same)
    // unless the function copies an entry's action into a new one
    const copies = /insert\s+into\s+(public\.)?audit_logs[^;]*\bselect\b[^;]*\b[a-z_]+\.action\s*(,|\bfrom\b)/i.test(f.body);
    const words = copies ? f.body : f.body.replace(/\b(where|and|or)\s+[a-z_]+\.action\s*(=|<>)\s*'[^']*'|\bwhen\s+'[^']*'\s+then\b/gi, " ");
    for (const w of words.matchAll(/'([a-z][a-z_]*(?:[._][a-z_]*)+)'/g)) out.add(`${f.name} ${w[1]}`);
  }
}
console.error(`${read} functions in ${files.length} files`);
console.log([...out].sort().join("\n"));
