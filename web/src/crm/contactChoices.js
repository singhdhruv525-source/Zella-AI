// Who may be called, texted or emailed, as the database says it (zella_contact_choices, NN-8). Pure: tests/contactChoices.test.mjs.
// Links ask one by one as they appear; the asks of one moment go in one request. An answer is kept a minute. No answer, a failed one, or someone the
// database left out is never a yes.
const KEEP = 60000, AGAIN = 10000, PEOPLE = 200, NUMBERS = 50;
const parts = (list, size) => Array.from({ length: Math.ceil(list.length / size) }, (_, i) => list.slice(i * size, (i + 1) * size));

// read(ids, numbers): resolves to { people, numbers }, throws when it can't
export function contactChoices(read, { now = Date.now, later = (f) => setTimeout(f, 0) } = {}) {
  const known = new Map(), listeners = new Set();
  let waiting = new Set(), round = 0, version = 0;
  const tell = () => { version += 1; for (const f of listeners) f(); };
  async function send() {
    const keys = [...waiting], mine = round;
    waiting = new Set();
    const ids = keys.filter((k) => k[0] === "p").map((k) => k.slice(1)), numbers = keys.filter((k) => k[0] === "n").map((k) => k.slice(1));
    await Promise.all([...parts(ids, PEOPLE).map((x) => [x, []]), ...parts(numbers, NUMBERS).map((x) => [[], x])].map(async ([p, n]) => {
      let found = null;
      try { found = await read(p, n); } catch { /* not known: no link */ }
      if (mine !== round) return;   // forgotten meanwhile: this answer may be older than what changed
      for (const x of p) known.set(`p${x}`, { at: now(), says: found?.people?.[x] ?? null, failed: !found });
      for (const x of n) known.set(`n${x}`, { at: now(), says: found?.numbers?.[x] ?? null, failed: !found });
      tell();
    }));
  }
  return {
    ask(keys) {
      for (const k of keys) {
        const a = known.get(k);
        if (a && (a.waiting || now() - a.at < (a.failed ? AGAIN : KEEP))) continue;
        known.set(k, { waiting: true });
        if (!waiting.size) later(send);
        waiting.add(k);
      }
    },
    // "yes", "no", or "unknown" while nothing says either
    may(keys, channel) {
      const all = keys.map((k) => known.get(k));
      if (all.some((a) => a?.says?.[channel] === "opted_out")) return "no";
      return all.length && all.every((a) => a?.says) ? "yes" : "unknown";
    },
    // and when it is unknown: "failed" once an answer came without them, or didn't come; "checking" before that
    failed: (keys) => keys.some((k) => { const a = known.get(k); return Boolean(a) && !a.waiting && !a.says; }),
    // everyone it failed for, not only the one that was pressed
    again() { const keys = [...known].filter(([, a]) => !a.waiting && !a.says).map(([k]) => k); for (const k of keys) known.delete(k); this.ask(keys); tell(); },
    forget() { known.clear(); waiting = new Set(); round += 1; tell(); },
    subscribe(f) { listeners.add(f); return () => listeners.delete(f); },
    version: () => version,
  };
}
// the customer, and a number that isn't the one on their page (or nobody's)
export const contactKeys = ({ id, number } = {}) => [id && `p${id}`, number && `n${number}`].filter(Boolean);
