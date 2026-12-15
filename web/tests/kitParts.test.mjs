// Kit parts used by the Create Business team step (D-308; CodeAnt on #840): an input group's addon puts focus in the
// group's own field, an input or a textarea; an item group is a list a screen reader names as one, each item a list item,
// with the same look. Rendered on the server through Vite (needs web/node_modules: npm ci).
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { createElement as h } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { createServer } from "vite";

const vite = await createServer({ server: { middlewareMode: true, hmr: false }, appType: "custom", logLevel: "silent" });
after(() => vite.close());
const group = await vite.ssrLoadModule("/src/components/ui/input-group.jsx");
const item = await vite.ssrLoadModule("/src/components/ui/item.jsx");

// a stand in for the group's element: querySelector answers tag names and the control's data-slot, as the browser does
const fakeGroup = (children) => ({
  querySelector(selector) {
    const parts = selector.split(",").map((s) => s.trim());
    return children.find((c) => parts.some((s) => s === c.tag || (s === "[data-slot=input-group-control]" && c.slot === "input-group-control"))) ?? null;
  },
});
const clickAddon = (children, target = { closest: () => null }) => {
  const addon = group.InputGroupAddon({ children: "icon" });
  addon.props.onClick({ target, currentTarget: { parentElement: fakeGroup(children) } });
};
const control = (tag) => { const c = { tag, slot: "input-group-control", focused: 0 }; c.focus = () => { c.focused += 1; }; return c; };

test("clicking an input group's addon focuses the group's textarea, or its input", () => {
  const textarea = control("textarea");
  clickAddon([textarea]);
  assert.equal(textarea.focused, 1, "a textarea gets focus");
  const input = control("input");
  clickAddon([input]);
  assert.equal(input.focused, 1, "an input still gets focus");
  const field = control("input");
  clickAddon([field], { closest: (s) => (s === "button" ? {} : null) });
  assert.equal(field.focused, 0, "a click on a button in the addon leaves focus with the button");
});

// CodeAnt on #840 (input-group.jsx:74): a caller's own onClick runs too, and never replaces the focus; a caller that
// prevents the default keeps focus where it is
test("an addon with its own onClick still focuses the group's field", () => {
  const field = control("input");
  let called = 0;
  const addon = group.InputGroupAddon({ children: "icon", onClick: () => { called += 1; } });
  addon.props.onClick({ target: { closest: () => null }, currentTarget: { parentElement: fakeGroup([field]) }, defaultPrevented: false });
  assert.deepEqual([called, field.focused], [1, 1]);
  const kept = control("input");
  const stopping = group.InputGroupAddon({ children: "icon", onClick: (e) => { e.defaultPrevented = true; } });
  stopping.props.onClick({ target: { closest: () => null }, currentTarget: { parentElement: fakeGroup([kept]) }, defaultPrevented: false });
  assert.equal(kept.focused, 0, "a caller that prevents the default keeps focus where it is");
});

test("an item group is a list and each of its items a list item, with the same look", () => {
  const html = renderToStaticMarkup(h(item.ItemGroup, { "aria-label": "Stylists" },
    h(item.Item, { size: "sm" }, "Maria Lopez"), h(item.Item, { size: "sm" }, "Sam Patel")));
  assert.match(html, /^<div role="list" data-slot="item-group"[^>]*aria-label="Stylists"/);
  const rows = html.match(/<div[^>]*data-slot="item"[^>]*>/g);
  assert.equal(rows.length, 2);
  for (const row of rows) assert.match(row, /role="listitem"/);
  // the look is the same: the item keeps its classes (a div, nothing added to its class)
  const alone = renderToStaticMarkup(h(item.Item, { size: "sm" }, "Maria Lopez"));
  assert.doesNotMatch(alone, /role=/, "an item outside a group is not a list item");
  assert.equal(rows[0].match(/class="([^"]*)"/)[1], alone.match(/class="([^"]*)"/)[1]);
  // a role given by the caller wins
  assert.match(renderToStaticMarkup(h(item.ItemGroup, null, h(item.Item, { role: "option" }, "x"))), /data-slot="item"[^>]*role="option"|role="option"[^>]*data-slot="item"/);
});

// CodeAnt on #840 (item.jsx:74): an item rendered as a link inside a group is still a list item: a list item around the
// link, so the link keeps its own role and the list its count
test("a linked item inside an item group sits in a list item and stays a link", () => {
  const html = renderToStaticMarkup(h(item.ItemGroup, null,
    h(item.Item, { asChild: true }, h("a", { href: "/staff/1" }, "Maria Lopez")), h(item.Item, null, "Sam Patel")));
  assert.equal((html.match(/role="listitem"/g) ?? []).length, 2, "both rows are list items");
  assert.match(html, /<div role="listitem"><a [^>]*data-slot="item"[^>]*>Maria Lopez<\/a><\/div>/);
  assert.doesNotMatch(html, /<a [^>]*role=/, "the link keeps its own role");
  assert.doesNotMatch(renderToStaticMarkup(h(item.Item, { asChild: true }, h("a", { href: "/x" }, "x"))), /listitem/, "a linked item outside a group is just a link");
});

// CodeAnt on #840 (KitTeamStep.jsx:237): the mock-up's full state shows the 50 it counts
test("the team step mock-up's full list shows 50 people and counts the rows it shows", async () => {
  const { readFileSync } = await import("node:fs");
  const mock = readFileSync(new URL("../src/dev/KitTeamStep.jsx", import.meta.url), "utf8");
  assert.match(mock, /state === "full"\s*\? Array\.from\(\{ length: 50 \}/);
  assert.doesNotMatch(mock, /state === "full" \? 50 : people\.length/);
});

test("the team step's roster (List 16) renders as a list of its people, one list item each", async () => {
  const { TeamStep } = await vite.ssrLoadModule("/src/wizard/TeamStep.jsx");
  const team = [{ id: "a", name: "Maria Lopez", title: "Colorist", phone: "+15125550142", email: "maria@example.com" },
    { id: "", key: "k", name: "Sam Patel", title: "", phone: "", email: "" }];
  const html = renderToStaticMarkup(h(TeamStep, { value: team, onChange: () => {}, config: {}, terminology: {}, saved: [team[0]], refused: null }));
  const list = html.match(/<div role="list" data-slot="item-group"[^>]*>/);
  assert.ok(list, "the roster is a list");
  assert.match(list[0], /aria-label="[^"]+"/, "named by the industry's word");
  assert.equal((html.match(/role="listitem" data-slot="item"/g) ?? []).length, 2, "one list item per person");
  assert.match(html, /Maria Lopez/);
  assert.match(html, /\(512\) 555 0142/);
  assert.match(html, /New, not saved yet/);
});

// CodeAnt design review on #840: the empty state's title is a heading (h3 unless the page needs another level)
test("an empty state's title is a heading, h3 by default", async () => {
  const empty = await vite.ssrLoadModule("/src/components/ui/empty.jsx");
  assert.match(renderToStaticMarkup(h(empty.EmptyTitle, null, "No stylists added yet")), /^<h3 [^>]*data-slot="empty-title"[^>]*>No stylists added yet<\/h3>$/);
  assert.match(renderToStaticMarkup(h(empty.EmptyTitle, { as: "h2" }, "x")), /^<h2 /);
});

// CodeAnt design review on #840: the roster's menu actions are 44px tall on touch screens, and its small text uses the
// type scale (tw:text-sm), never an arbitrary size
test("the team step's menu actions meet the touch size, and its text uses the type scale", async () => {
  const { readFileSync } = await import("node:fs");
  const t = readFileSync(new URL("../src/wizard/TeamStep.jsx", import.meta.url), "utf8");
  const items = t.match(/<DropdownMenuItem [^>]*>/g) ?? [];
  assert.equal(items.length, 2);
  for (const i of items) assert.match(i, /tw:pointer-coarse:min-h-\[var\(--zella-tap-min\)\]/);
  assert.doesNotMatch(t, /text-\[\d+px\]/);
});

// CodeAnt on #840 (KitTeamStep.jsx:102): the mock-up's edit sheet and remove dialog are for the person picked, not always Jordan Lee
test("team mock-up: Edit and Remove use the person picked", async () => {
  const { readFileSync } = await import("node:fs");
  const mock = readFileSync(new URL("../src/dev/KitTeamStep.jsx", import.meta.url), "utf8");
  assert.match(mock, /onEdit=\{\(\) => go\("edit", \[name, role, phone, email\]\)\} onRemove=\{\(\) => go\("remove", \[name, role, phone, email\]\)\}/);
  assert.match(mock, /<RemoveDialog open=\{state === "remove"\} name=\{picked\?\.\[0\] \?\? "Jordan Lee"\}/);
  assert.match(mock, /<PersonSheet key=\{state\} mode=\{state\} person=\{picked\}/);
  assert.doesNotMatch(mock, /<AlertDialogTitle>Remove Jordan Lee\?<\/AlertDialogTitle>/);
});
