// Runs one of our n8n workflow files as n8n does (execution order v1), for tests: the real boxes, code and connections, with the outside
// world handed in. Only the box types our senders use. ask({ name, method, url, body, headers }) answers every request:
// { statusCode, body }, or null for no answer at all (a timeout).
import { readFileSync } from 'node:fs';

export async function runWorkflow(file, ask) {
  const w = JSON.parse(readFileSync(file, 'utf8')), box = Object.fromEntries(w.nodes.map((n) => [n.name, n])), last = {}, loops = {}, trail = [];
  const look = (name) => { if (!(name in last)) throw new Error('read before it ran: ' + name); return { item: { json: last[name] } }; };
  const value = (v, json) => (typeof v !== 'string' || !v.startsWith('=') ? v : v.slice(1).replace(/^\{\{([\s\S]*)\}\}$/, '$1') !== v.slice(1)
    ? new Function('$json', '$', 'return (' + v.slice(1).replace(/^\{\{([\s\S]*)\}\}$/, '$1') + ')')(json, look)
    : v.slice(1).replace(/\{\{([\s\S]*?)\}\}/g, (_, e) => new Function('$json', '$', 'return (' + e + ')')(json, look)));
  // what one box gives: [items of output 0, items of output 1]
  async function out(n, items) {
    const p = n.parameters, kind = n.type.split('.').pop();
    if (kind === 'webhook') return [items];
    if (kind === 'code') { const it = items.map((x) => { last.$in = x; return p.mode === 'runOnceForEachItem' ? new Function('$json', '$', p.jsCode)(x, look).json : x; }); return [it]; }
    if (kind === 'if') { const c = p.conditions.conditions[0]; const yes = [], no = []; for (const x of items) (value(c.leftValue, x) === true ? yes : no).push(x); return [yes, no]; }
    if (kind === 'httpRequest') {
      const good = [], bad = [];
      for (const x of items) {
        const full = p.options?.response?.response?.fullResponse, tries = n.retryOnFail ? n.maxTries : 1; let a = null;
        const headers = Object.fromEntries((p.headerParameters?.parameters ?? []).map((h) => [h.name, value(h.value, x)]));
        const body = p.specifyBody === 'json' ? JSON.parse(value(p.jsonBody, x)) : Object.fromEntries((p.bodyParameters?.parameters ?? []).map((b) => [b.name, value(b.value, x)]));
        for (let t = 0; t < tries && !a; t++) a = await ask({ name: n.name, method: p.method, url: value(p.url, x), body, headers });
        if (!a) { if (n.onError === 'continueErrorOutput') bad.push({ error: { message: 'timeout' } }); else if (n.onError === 'continueRegularOutput') good.push({ error: { message: 'timeout' } }); else throw new Error(n.name + ' stopped the run: no answer'); }
        else if (full) good.push(a); else if (a.statusCode >= 400) throw new Error(n.name + ' stopped the run: ' + JSON.stringify(a.body)); else good.push(...(Array.isArray(a.body) ? a.body : [a.body]));
      }
      return [good, bad];
    }
    throw new Error('box type not known here: ' + n.type);
  }
  async function go(name, items) {
    const n = box[name]; trail.push(name); if (trail.length > 5000) throw new Error('never ends');
    let outs;
    if (n.type.endsWith('.splitInBatches')) {
      loops[name] ??= [...items]; const next = loops[name].splice(0, 1);
      outs = next.length ? [[], next] : [[{}], []]; if (next.length) last[name] = next[0];
    } else { if (!items.length) return; outs = await out(n, items); for (const o of outs) if (o?.length) last[name] = o[0]; }
    const to = w.connections[name]?.main ?? [];
    for (let i = 0; i < to.length; i++) if (outs[i]?.length) for (const l of [...(to[i] ?? [])].sort((a, b) => box[a.node].position[1] - box[b.node].position[1])) { const mine = outs[i]; if (mine.length) last[name] = mine[0]; await go(l.node, mine); }
  }
  await go(w.nodes.find((n) => n.type.endsWith('.webhook')).name, [{}]);
  return trail;
}
