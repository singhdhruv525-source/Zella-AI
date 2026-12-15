// Kit parts used by the Create Business team step (D-308; CodeAnt on #840): an input group's addon puts focus in the
// group's own field, an input or a textarea. Rendered on the server through Vite (needs web/node_modules: npm ci).
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "vite";

const vite = await createServer({ server: { middlewareMode: true, hmr: false }, appType: "custom", logLevel: "silent" });
after(() => vite.close());
const group = await vite.ssrLoadModule("/src/components/ui/input-group.jsx");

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

