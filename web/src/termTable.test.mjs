// The terminology table (singular and plural words per term) shared by the setup wizard's terminology step and the
// industry configuration page. Renders on the server through Vite (needs web/node_modules: npm ci).
// Run: node web/src/termTable.test.mjs
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { createElement as h } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { createServer } from "vite";

const root = fileURLToPath(new URL("..", import.meta.url));
const vite = await createServer({ root, configFile: false, logLevel: "silent", appType: "custom", server: { middlewareMode: true, hmr: false } });
after(() => vite.close());
const { TerminologyStep } = await vite.ssrLoadModule("/src/wizard/TerminologyStep.jsx");
const ROWS = [{ singular: "customer", plural: "customers", label: "Customers", hint: "People the business serves" }];

// The wizard step as it rendered before the table was shared (5 Dec 2026), pinned so the move changes nothing.
test("wizard terminology step: the table rows, labels, values and industry placeholders", () => {
  const out = renderToStaticMarkup(h(TerminologyStep, { value: { overrides: { customer: "Client" }, industry: { customers: "Patients" } }, onChange: () => {} }));
  assert.ok(out.includes('<div class="wiz-term-table"><div class="wiz-term-head"><span>Term</span><span>Singular</span><span>Plural</span></div>'
    + '<div class="wiz-term-row"><div><strong>Customers</strong><small>People the business serves</small></div>'
    + '<input aria-label="Customers singular" placeholder="Customer" value="Client"/><input aria-label="Customers plural" placeholder="Patients" value=""/></div>'), out);
  assert.equal((out.match(/class="wiz-term-row"/g) || []).length, 6);
  assert.ok(out.includes('<small>Each time a customer comes in or is visited</small>'));
});

test("term table: rows given, values shown, no placeholder unless asked for", async () => {
  const { TermTable } = await vite.ssrLoadModule("/src/wizard/TermTable.jsx");
  assert.equal(renderToStaticMarkup(h(TermTable, { rows: ROWS, values: { customers: "Clients" }, onChange: () => {} })),
    '<div class="wiz-term-table"><div class="wiz-term-head"><span>Term</span><span>Singular</span><span>Plural</span></div>'
    + '<div class="wiz-term-row"><div><strong>Customers</strong><small>People the business serves</small></div>'
    + '<input aria-label="Customers singular" value=""/><input aria-label="Customers plural" value="Clients"/></div></div>');
  assert.match(renderToStaticMarkup(h(TermTable, { rows: ROWS, values: {}, placeholder: (k) => k.toUpperCase(), onChange: () => {} })),
    /aria-label="Customers singular" placeholder="CUSTOMER" value=""/);
});
test("term table: typing passes the term's key and the text", async () => {
  const { TermTable } = await vite.ssrLoadModule("/src/wizard/TermTable.jsx");
  const seen = [];
  const el = TermTable({ rows: ROWS, values: undefined, onChange: (k, v) => seen.push([k, v]) });
  const row = el.props.children[1][0];
  const [single, plural] = row.props.children[1];
  single.props.onChange({ target: { value: "Client" } });
  plural.props.onChange({ target: { value: "Clients" } });
  assert.deepEqual(seen, [["customer", "Client"], ["customers", "Clients"]]);
  assert.equal(single.props.value, "");
});
