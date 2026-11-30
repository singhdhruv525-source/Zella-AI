// Render the actual controls and exercise ordinary and modified clicks without a backend.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import React from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { createServer } from "vite";

let server, SectionLinks, Metric, ReceptionistStep, DailyReportStep, emptySetup, useBusinessList;
before(async () => {
  process.env.VITE_SUPABASE_URL = "https://zlocal.supabase.co";
  process.env.VITE_SUPABASE_PUBLISHABLE_KEY = "sb_publishable_local_test_only";
  server = await createServer({ server: { middlewareMode: true }, appType: "custom" });
  ({ SectionLinks } = await server.ssrLoadModule("/src/navigation/SectionLinks.jsx"));
  ({ Metric } = await server.ssrLoadModule("/src/admin/adminOps.jsx"));
  ({ ReceptionistStep } = await server.ssrLoadModule("/src/wizard/ReceptionistStep.jsx"));
  ({ DailyReportStep } = await server.ssrLoadModule("/src/wizard/TeamStep.jsx"));
  ({ emptySetup } = await server.ssrLoadModule("/src/wizard/setupData.js"));
  ({ useBusinessList } = await server.ssrLoadModule("/src/BusinessesPage.jsx"));
});
after(async () => { await server?.close(); });

function click(props, options = {}) {
  let prevented = false;
  props.onClick({ button: 0, preventDefault: () => { prevented = true; }, ...options });
  return prevented;
}

test("section links expose URLs and keep modified clicks native", () => {
  const selected = [];
  const nav = SectionLinks({ section: "Operations", active: "Automations", onPick: (page) => selected.push(page), pages: [
    { page: "Automations", title: "Automations", href: "/automations" },
    { page: "Integrations", title: "Integrations", href: "/integrations" },
  ] });
  const [active, other] = nav.props.children;
  assert.equal(active.type, "a");
  assert.equal(active.props.href, "/automations");
  assert.equal(active.props["aria-current"], "page");
  assert.equal(other.props.href, "/integrations");
  assert.equal(click(other.props, { ctrlKey: true }), false);
  assert.deepEqual(selected, []);
  assert.equal(click(other.props), true);
  assert.deepEqual(selected, ["Integrations"]);
});

test("metric links and filter buttons retain their semantics", () => {
  let selected = 0;
  const link = Metric({ label: "Calls", value: 5, href: "/voice/calls", onClick: () => selected++ });
  assert.equal(link.type, "a");
  assert.equal(link.props.href, "/voice/calls");
  assert.equal(click(link.props, { metaKey: true }), false);
  assert.equal(selected, 0);
  assert.equal(click(link.props), true);
  assert.equal(selected, 1);
  const button = Metric({ label: "Filter", value: 2, onClick: () => {}, pressed: true });
  assert.equal(button.type, "button");
  assert.equal(button.props["aria-pressed"], true);
  assert.equal(Metric({ label: "Total", value: 1 }).type, "div");
});

test("wizard controls have distinct visible labels", () => {
  const setup = emptySetup();
  const receptionist = renderToStaticMarkup(React.createElement(ReceptionistStep, { value: setup.receptionist, terminology: setup.terminology, onChange: () => {} }));
  const titleId = receptionist.match(/<h3 id="([^"]+)">Things the AI receptionist must never say or do<\/h3>/)?.[1];
  assert.ok(titleId);
  assert.match(receptionist, new RegExp(`<textarea[^>]*aria-labelledby="${titleId}"`));
  const report = renderToStaticMarkup(React.createElement(DailyReportStep, { value: { ...setup.dailyReport, enabled: true }, onChange: () => {} }));
  assert.match(report, /<label>Send at\s*<select/);
  assert.match(report, /<label>covering\s*<select/);
});

test("a direct draft URL initializes the list filter", () => {
  globalThis.window = { location: { pathname: "/businesses", search: "?stage=draft" } };
  try {
    const Probe = () => React.createElement("div", null, useBusinessList({ active: false, authorized: false, search: "" }).filters.stage);
    assert.equal(renderToStaticMarkup(React.createElement(Probe)), "<div>draft</div>");
  } finally { delete globalThis.window; }
});
