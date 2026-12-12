import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/BusinessInbox.jsx", import.meta.url), "utf8");
const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");

test("each row shows tinted initials with a small channel badge, like the big inbox tools", () => {
  assert.match(src, /className=\{`ba-avatar sm \$\{avatarHue\(label\)\}`\}/);
  assert.match(src, /className=\{`ba-inbox-badge \$\{missed \? "bad" : ""\}`\}/);
  assert.match(css, /\.ba-inbox-badge \{/);
});

test("the list waits with the Zella Voice loader and a failed load says so with Try again", () => {
  assert.match(src, /<ZellaLoader \/>/);
  assert.doesNotMatch(src, /<p className="ba-muted ba-pad">Loading…<\/p>/);
  assert.match(src, /title="The inbox didn't load"/);
});

test("empty and filtered lists say what to do next", () => {
  assert.match(src, /"No conversations yet"/);
  assert.match(src, /onClick=\{\(\) => setFilter\("all"\)\}>Show all</);
});

test("the reading pane invites a choice in the middle of the pane", () => {
  assert.match(src, /<EmptyState icon="forum" title="Choose a conversation"/);
});

test("the conversation's own loading uses the loader too", () => {
  assert.doesNotMatch(src, /<p className="ba-muted">Loading…<\/p>/);
});

test("unread is a dot beside the time, named for screen readers, and names stay at weight 600", () => {
  assert.match(src, /<i className="ba-dot ba-inbox-unread" role="img" aria-label="Unread" \/>\}<time/);
  assert.match(css, /\.ba-inbox-row\.unread strong \{ font-weight: 600; \}/);
});
