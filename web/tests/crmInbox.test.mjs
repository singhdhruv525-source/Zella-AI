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

// The reading pane (owner, 12 Dec 2026: "give icon of all the option call mail text then rest of the extra things in
// three dots").
test("the conversation header has Call, Text and Email icon buttons that respect opt outs", () => {
  assert.match(src, /canCall = fresh && Boolean\(person\?\.phone\) && !person\.do_not_contact && !person\.do_not_call/);
  assert.match(src, /canText = fresh && Boolean\(person\?\.phone\) && !person\.do_not_contact && !person\.do_not_sms/);
  assert.match(src, /canEmail = fresh && Boolean\(person\?\.email\) && !person\.do_not_contact && !person\.do_not_email/);
  assert.match(src, /href=\{`tel:\$\{person\.phone\}`\} aria-label=\{`Call \$\{name\}`\}/);
  assert.match(src, /href=\{`sms:\$\{person\.phone\}`\} aria-label=\{`Text \$\{name\}`\}/);
  assert.match(src, /href=\{`mailto:\$\{person\.email\}`\} aria-label=\{`Email \$\{name\}`\}/);
});

test("the extra actions sit in the shared three dots menu", () => {
  assert.match(src, /import ManageMenu from "\.\/business\/ManageMenu";/);
  assert.match(src, /\{!stopped && more\.length > 0 && <ManageMenu icon id=\{`convo-more-\$\{c\.id\}`\} label=\{`More actions for \$\{name\}`\}/);
  assert.match(src, /label: "Mark unread"/);
  assert.match(src, /label: "Open profile"/);
  assert.doesNotMatch(src, /"Marked unread\."\)\}>Mark unread<\/button>/);
});

test("assigned, priority and status are pill pickers, not plain selects", () => {
  assert.match(src, /className="ba-inbox-props"/);
  assert.match(src, /<ChipSelect label="Status"/);
});

test("screen readers hear each row's channel, since the badge itself is decorative", () => {
  // the channel only ("Call", "Text"); a missed call says "Missed call" once, in the visible line under the name
  assert.match(src, /<span className="zv-visually-hidden">\{\(CHANNEL\[ch\] \?\? CHANNEL\.other\)\[1\]\}, <\/span>/);
});

test("a failed first load shows one message with Try again, not two", () => {
  assert.match(src, /<Notice error=\{list\.status === "failed" \? null : listError\} onRetry=\{reload\} \/>/);
});

test("on a phone the three dots button is a full 44px target like the contact icons", () => {
  assert.match(css, /\.ba-inbox-actions \.bd-row-more \{ width: 44px; height: 44px; min-height: 44px; \}/);
});

test("the handling line says only what the record shows: AI, a real take over, or the team by default", () => {
  assert.match(src, /c\.ai_handled \? <Pill tone="indigo">Your AI receptionist is handling this<\/Pill>\n\s+: c\.handover_at \? <span title=\{`\$\{formatDay\(c\.handover_at, tz\)\}, \$\{formatTime\(c\.handover_at, tz\)\}`\}><Pill tone="warning">A person took over<\/Pill><\/span>\n\s+: <Pill>Your team replies to this one<\/Pill>/);
  assert.doesNotMatch(src, /A person is handling this/);
});

test("Mark unread waits for the read that opening the conversation started, so it is never undone", () => {
  assert.match(src, /opening\.current = supabase\.rpc\("zella_inbox_mark_read", \{ p_conversation_id: c\.id, p_read: true \}\)\.then\(/);
  assert.match(src, /run\("unread", async \(\) => \{ await opening\.current; return supabase\.rpc\("zella_inbox_mark_read", \{ p_conversation_id: c\.id, p_read: false \}\); \}, "Marked unread\."\)/);
});

test("an assignee who left the team reads No longer available, never Unassigned", () => {
  const chip = readFileSync(new URL("../src/ui/ChipSelect.jsx", import.meta.url), "utf8");
  assert.match(chip, /const list = known \? options : \[\[value, missing\], \.\.\.options\];/);
});

test("the contact icons and three dots stay 44px wherever the inbox shows one pane (up to 860px)", () => {
  assert.match(css, /@media \(max-width: 860px\) \{ \.ba-inbox-actions \.ba-icon-btn \{ width: 44px; height: 44px; min-height: 44px; \} \.ba-inbox-actions \.bd-row-more \{ width: 44px; height: 44px; min-height: 44px; \} \}/);
});

test("contact buttons show only once this person's contact preferences have loaded", () => {
  assert.match(src, /const fresh = personStatus === "ok";/);
  assert.match(src, /canCall = fresh && Boolean\(person\?\.phone\)/);
  assert.match(src, /canText = fresh && Boolean\(person\?\.phone\)/);
  assert.match(src, /canEmail = fresh && Boolean\(person\?\.email\)/);
});

test("an assignee missing from the loaded team list reads Team member, true whether the list is loading or they left", () => {
  assert.match(src, /<ChipSelect label="Assigned to"[^>]*missing="Team member"/);
});

test("a mark read that lands after switching away still refreshes the list (a read only), but its error shows only while open", () => {
  // never while the failed payment stop is enforced (CodeAnt on #888): the database refuses the write
  assert.match(src, /let live = true;\n\s+\/\/[^\n]*\n\s+if \(isUnread\(c\) && !stopped\) opening\.current = supabase\.rpc\("zella_inbox_mark_read", \{ p_conversation_id: c\.id, p_read: true \}\)\.then\(/);
  assert.match(src, /\} else if \(live\) onChanged\(\); else onListChanged\(\); \}\)\.catch\(\(\) => \{ if \(live\) setError\([^\n]*\); \}\);\n\s+return \(\) => \{ live = false; \};/);
});

test("a closed conversation says Closed, not who is handling it", () => {
  assert.match(src, /\{c\.status === "closed" \? <Pill>Closed<\/Pill>\n\s+: c\.ai_handled \?/);
});

test("the hand over button says back only when the AI had it before", () => {
  assert.match(src, /\{c\.ai_handled \? "Take over" : c\.handover_at \? "Hand back to AI receptionist" : "Hand to AI receptionist"\}/);
});

test("Mark unread is offered only where it can work: a conversation with a message from the customer that is read", () => {
  assert.match(src, /\.\.\.\(c\.last_inbound_at && !isUnread\(c\) \? \[\{ key: "unread", label: "Mark unread"/);
});

test("the inbox icon button sizes stay inside the inbox and never change the Tables page's buttons", () => {
  const all = (css.match(/\.ba-icon-btn \{ width/g) ?? []).length;
  const inbox = (css.match(/\.ba-inbox-actions \.ba-icon-btn \{ width/g) ?? []).length;
  assert.ok(all > 0 && all === inbox, "every icon button size rule is scoped to .ba-inbox-actions");
});

test("opening a conversation that fails to mark read says so, and a success refreshes the list even after moving on", () => {
  const s = readFileSync(new URL("../src/BusinessInbox.jsx", import.meta.url), "utf8");
  assert.match(s, /\.then\(\(\{ error: readFailed \}\) => \{ if \(readFailed\) \{ if \(live\) setError\(`Couldn't mark this conversation read\. \$\{explain\(readFailed\)\}`\); \} else if \(live\) onChanged\(\); else onListChanged\(\); \}\)/);
});

test("handing a conversation to the AI receptionist the first time says handed to, not handed back", () => {
  const s = readFileSync(new URL("../src/BusinessInbox.jsx", import.meta.url), "utf8");
  assert.match(s, /c\.ai_handled \? "You took over from the AI receptionist\." : c\.handover_at \? "Handed back to the AI receptionist\." : "Handed to the AI receptionist\."/);
});

test("the larger primary unread dot is the inbox's own; status pill dots keep their size and colour", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.doesNotMatch(css, /^\.ba-dot \{ width: 8px;/m);
  assert.match(css, /\.ba-dot\.ba-inbox-unread \{ width: 8px; height: 8px; border-radius: 50%; background: var\(--ba-primary\); \}/);
});

test("a network failure never leaves the reading pane's actions locked: the opening mark read is caught, and run catches a thrown failure", () => {
  const inbox = readFileSync(new URL("../src/BusinessInbox.jsx", import.meta.url), "utf8");
  assert.match(inbox, /else onListChanged\(\); \}\)\.catch\(\(\) => \{ if \(live\) setError\("Couldn't mark this conversation read\. Check your connection, then try again\."\); \}\);/);
  assert.match(inbox, /let failure;\n    try \{ \(\{ error: failure \} = await work\(\)\); \} catch \(e\) \{ failure = e; \}/);
});

test("a late mark read after switching away refreshes only the list, never the old conversation's details", () => {
  assert.match(src, /\} else if \(live\) onChanged\(\); else onListChanged\(\); \}\)/);
  assert.match(src, /onChanged=\{refreshConversation\} onListChanged=\{reload\}/);
  assert.match(src, /function ConversationPane\(\{ item, person, personStatus, workspace, roster, integrations, onChanged, onListChanged, onNotice,/);
});

test("pickers stay full touch size wherever the inbox is one pane (up to 860px)", () => {
  const chipCss = readFileSync(new URL("../src/ui/chipSelect.css", import.meta.url), "utf8");
  assert.match(chipCss, /@media \(max-width: 860px\) \{ \.zv-chip-face \{ min-height: var\(--zella-tap-min\); \} \}/);
});

test("a call row offers Call only once the caller's preferences loaded and they have not opted out of calls", () => {
  assert.match(src, /function CallPane\(\{ item, person, personStatus, workspace,/);
  assert.match(src, /const callerCanCall = Boolean\(phone\) && personStatus === "ok" && !person\?\.do_not_contact && !person\?\.do_not_call;/);
  assert.match(src, /\{callerCanCall && <a className="ba-btn sm" href=\{`tel:\$\{phone\}`\}><Icon name="call" size="sm" \/>Call<\/a>\}/);
  assert.match(src, /<CallPane key=\{current\.key\} item=\{current\} person=\{person\} personStatus=\{current\.customer_id \? personStatus : "ok"\}/);
});
