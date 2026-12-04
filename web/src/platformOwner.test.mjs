// node web/src/platformOwner.test.mjs: who is a Zella Voice owner on screen (owner decision D-80, 4 Dec 2026). The
// owner and the partner have exactly the same platform rights, so every owner-only screen reads the server's flag
// (platform_owner, from the database's rule through me_admin and admins_list) and never decides from the stored role.
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { adminRoleLabel, isPlatformOwner, mayDeleteDraft } from "./lib/platformOwner.js";
import { describeAccessRequest, ownerChangeChoices } from "./copy/adminRoles.js";

// the flag, and only the flag: fails closed on anything else
assert.equal(isPlatformOwner({ role: "security_admin", platform_owner: true }), true);    // the partner
assert.equal(isPlatformOwner({ role: "zella_owner", platform_owner: true }), true);
assert.equal(isPlatformOwner({ role: "zella_owner" }), false);                            // no flag from the server: not shown as owner
assert.equal(isPlatformOwner({ role: "zella_owner", platform_owner: "true" }), false);
assert.equal(isPlatformOwner({ role: "super_admin", platform_owner: false }), false);
assert.equal(isPlatformOwner(null), false);
assert.equal(isPlatformOwner(undefined), false);
// a never finished draft: either owner or a super admin (the server checks the same)
assert.equal(mayDeleteDraft({ role: "security_admin", platform_owner: true }), true);
assert.equal(mayDeleteDraft({ role: "super_admin", platform_owner: false }), true);
assert.equal(mayDeleteDraft({ role: "billing_admin", platform_owner: false }), false);
assert.equal(mayDeleteDraft({ role: "zella_owner" }), false);
assert.equal(mayDeleteDraft(null), false);

// the role label an admin sees for themselves (sidebar card, avatar, settings): either owner reads "Zella Voice owner"
assert.equal(adminRoleLabel({ role: "security_admin", roleLabel: "Security admin", platform_owner: true }), "Zella Voice owner");
assert.equal(adminRoleLabel({ role: "zella_owner", roleLabel: "Zella Voice owner", platform_owner: true }), "Zella Voice owner");
assert.equal(adminRoleLabel({ role: "security_admin", roleLabel: "Security admin", platform_owner: false }), "Security admin");
assert.equal(adminRoleLabel({ role: "billing_admin" }), "Billing admin");
assert.equal(adminRoleLabel(null), null);
// no screen shows me.roleLabel directly: it goes through adminRoleLabel
for (const f of ["OwnerDashboard.jsx", "SettingsPage.jsx"]) assert.doesNotMatch(readFileSync(new URL(f, import.meta.url), "utf8"), /me\??\.roleLabel/, f);

// asking the other owner to remove or change an owner: the choices for each kind of owner row
const values = (a) => ownerChangeChoices(a).map((c) => c.value);
assert.deepEqual(values({ role: "zella_owner", platform_owner: true, email: "o@x.test" }),
  ["deactivate", "platform_operations", "billing_admin", "support_admin", "security_admin", "read_only_admin", "super_admin"]);
assert.deepEqual(values({ role: "security_admin", platform_owner: true }), ["deactivate", "clear_partner"]);   // the partner
assert.deepEqual(values({ role: "zella_owner" }), []);                       // not an owner by the server's flag: nothing to ask
assert.deepEqual(values({ role: "billing_admin", platform_owner: false }), []);
assert.equal(describeAccessRequest({ kind: "owner_change", target_email: "p@x.test", role: "clear_partner" }), "Remove p@x.test as a Zella Voice owner (they keep their admin role)");
assert.equal(describeAccessRequest({ kind: "owner_change", target_email: "o@x.test", role: "super_admin" }), "Change o@x.test from Zella Voice owner to Super admin");
assert.equal(describeAccessRequest({ kind: "owner_change", target_email: null, role: "deactivate" }), "Remove a former admin as a Zella Voice owner and end their admin access");
assert.deepEqual(ownerChangeChoices({ role: "security_admin", platform_owner: true, isYou: true }).map((c) => c.label),
  ["Step down as a Zella Voice owner and end your admin access", "Step down as a Zella Voice owner (you keep your admin role)"]);
for (const c of ownerChangeChoices({ role: "zella_owner", platform_owner: true, email: "o@x.test" })) assert.doesNotMatch(c.label, /[–—]|partner|Zella(?! Voice)/);

// no screen decides from the stored role: role === "zella_owner" (or !==, includes(...)) appears nowhere in web/src
// outside the role names themselves (copy/adminRoles.js, the role picker's option)
const root = fileURLToPath(new URL(".", import.meta.url));
const files = [];
const walk = (d) => { for (const f of readdirSync(d)) { const p = join(d, f); if (statSync(p).isDirectory()) walk(p); else if (/\.(jsx?|mjs)$/.test(f) && !/\.test\.mjs$/.test(f)) files.push(p); } };
walk(root);
const decides = (line) => (/["']zella_owner["']/.test(line) && /[!=]==|\.includes\(|\.has\(/.test(line)) || /DRAFT_DELETE_ROLES/.test(line);
const found = [];
for (const f of files) {
  readFileSync(f, "utf8").split("\n").forEach((line, i) => {
    // the role's own definitions (what the zella_owner role is, in words and in the role matrix) aren't decisions
    if (decides(line) && !/<option value="zella_owner">|roleExplanation|if \(role === "zella_owner"\) return "Full access|checked=\{r\.key === "zella_owner"\}|owner_change shape/.test(line)) found.push(`${f.slice(root.length)}:${i + 1}: ${line.trim().slice(0, 120)}`);
  });
}
assert.deepEqual(found, [], `owner-only screens must read platform_owner:\n${found.join("\n")}`);
console.log("platformOwner: ok");
