// Owner decision D-80: the partner is a Zella Voice owner with exactly the owner's platform rights. Users and access
// and the sidebar as the partner sees them, in a real browser against the local stand in over an ISOLATED test
// database with sql/zella_platform_approvers.sql and sql/zella_partner_equal_owner.sql applied. Nothing is sent.
// Test people: admin@zella.test (zella_owner), partner@zella.test (security_admin, named the partner),
// readonly@zella.test (read_only_admin), each with a verified authenticator; an owner_change request from the owner
// about themselves is waiting. Screenshots at deviceScaleFactor 2 go to SHOTS.
// Usage: ZDB=<test db> APP_URL=... BACKEND_URL=... SHOTS=<folder> node tests/browser/partner-owner.cjs
const path = require("path");
const fs = require("fs");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "partner-owner");
const PARTNER = "partner@zella.test", OWNER = "admin@zella.test", READONLY = "readonly@zella.test";

async function context(browser, width, height = 900) {
  const ctx = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 2 });
  await ctx.route((url) => ["http:", "https:"].includes(url.protocol), async (route) => {
    const req = route.request(); const url = new URL(req.url());
    if (url.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"].includes(url.hostname) ? route.continue() : route.fulfill({ status: 200, body: "" });
    const target = new URL(k.BACKEND); target.pathname = url.pathname; target.search = url.search;
    const r = await fetch(target.href, { method: req.method(), headers: req.headers(), body: ["GET", "HEAD"].includes(req.method()) ? undefined : req.postDataBuffer(), redirect: "error" });
    await route.fulfill({ status: r.status, headers: Object.fromEntries(r.headers.entries()), body: Buffer.from(await r.arrayBuffer()) });
  });
  return ctx;
}

(async () => {
  k.guard();
  fs.mkdirSync(SHOTS, { recursive: true });
  k.check("the test database has the partner rule", k.sql("select to_regprocedure('public.zella_owner_change_guard()') is not null") === "t");
  const browser = await k.chromium.launch(process.env.CHROME ? { executablePath: process.env.CHROME } : {});
  try {
    const ctx = await context(browser, 1440);
    const p = await k.page(ctx);
    await k.signIn(p, PARTNER);
    await p.goto(k.APP + "/users");
    await p.waitForSelector("text=Ask to step down");
    await p.waitForTimeout(800);
    const card = await p.locator(".owner-sidebar, aside, nav").first().innerText().catch(() => "");
    k.check("the sidebar card says the partner is a Zella Voice owner, not their stored role", /Zella Voice owner/.test(card) && !/Security admin/.test(card), card.slice(0, 120).replace(/\s+/g, " "));
    const row = (email) => p.locator("tr", { hasText: email }).first();
    const ownerRow = await row(OWNER).innerText(), partnerRow = await row(`${PARTNER} (you)`).innerText(), readRow = await row(READONLY).innerText();
    k.check("both owners show as Zella Voice owner", /Zella Voice owner/.test(ownerRow) && /Zella Voice owner/.test(partnerRow) && !/Security admin/.test(partnerRow), partnerRow.replace(/\s+/g, " "));
    k.check("the owner's row offers Ask to remove or change, never Remove access", /Ask to remove or change/.test(ownerRow) && !/Remove access/.test(ownerRow));
    k.check("the partner's own row offers Ask to step down", /Ask to step down/.test(partnerRow));
    k.check("an admin who isn't an owner keeps the role picker, Ask to make owner and Remove access", /Ask to make owner/.test(readRow) && /Remove access/.test(readRow)
      && await row(READONLY).locator(`select[aria-label="Role for ${READONLY}"]`).count() === 1);
    // the two actions sit apart, with the design token gap between them (UsersAccess.css .us-actions)
    const a = await row(READONLY).getByRole("button", { name: "Ask to make owner" }).boundingBox();
    const b = await row(READONLY).getByRole("button", { name: "Remove access" }).boundingBox();
    const gap = a && b ? (Math.abs(a.y - b.y) < 4 ? b.x - (a.x + a.width) : b.y - (a.y + a.height)) : -1;
    k.check("Ask to make owner and Remove access don't run together", gap >= 8, `${gap}px`);
    const waiting = await p.locator("text=Change admin@zella.test from Zella Voice owner to Super admin").first().locator("xpath=ancestor::*[.//button][1]").innerText().catch(() => "");
    k.check("the owner's request about themselves waits for the partner, who may approve it", /Approve/.test(waiting), waiting.replace(/\s+/g, " ").slice(0, 120));
    await p.screenshot({ path: path.join(SHOTS, "partner-users-and-access.png"), fullPage: true });

    // the dialog: the choices for the owner role account, and asking needs a reason, then a fresh code
    await row(OWNER).getByRole("button", { name: "Ask to remove or change" }).click();
    const dialog = p.getByRole("dialog");
    await dialog.waitFor();
    const options = await dialog.locator("select option").allInnerTexts();
    k.check("the dialog offers removing the owner or another role, never clearing a partner place", options.length === 7 && /Remove admin@zella.test as a Zella Voice owner/.test(options[0]) && !options.some((o) => /keep their admin role/.test(o)), options.join(" | ").slice(0, 160));
    const confirm = dialog.getByRole("button", { name: "Ask the other owner" });
    k.check("asking waits for a reason", await confirm.isDisabled());
    await p.screenshot({ path: path.join(SHOTS, "partner-ask-to-remove-or-change.png") });
    await dialog.locator("select").selectOption("super_admin");
    await dialog.locator("textarea").fill("Fake reason: the owner asked to step back");
    await confirm.click();
    // the stand in asks for a new code (FRESH_CODE_REQUIRED) unless one was entered in the last 5 minutes
    const code = dialog.locator('input[autocomplete="one-time-code"]');
    if (await code.waitFor({ timeout: 4000 }).then(() => true).catch(() => false)) { await code.fill("123456"); await confirm.click(); }
    const refused = await p.waitForSelector("text=There is already a request waiting for this", { timeout: 8000 }).then(() => true).catch(() => false);
    k.check("a second request about the same owner is refused in words (REQUEST_OPEN), and nothing changed", refused
      && k.sql(`select count(*) from public.platform_access_requests where kind = 'owner_change' and status = 'requested'`) === "1");
    await p.screenshot({ path: path.join(SHOTS, "partner-ask-refused-request-open.png") });
    // leave the refused dialog (it holds a typed reason, so it asks before closing): open the page afresh
    await p.goto(k.APP + "/users");
    await p.waitForSelector("text=Ask to step down");
    // asking about themselves: the request is saved and waits for the other owner; the partner can't approve it
    await row(`${PARTNER} (you)`).getByRole("button", { name: "Ask to step down" }).click();
    const own = p.getByRole("dialog");
    await own.waitFor();
    const ownOptions = await own.locator("select option").allInnerTexts();
    k.check("stepping down offers ending access or only the owner place", ownOptions.length === 2 && /Step down as a Zella Voice owner/.test(ownOptions[0]), ownOptions.join(" | "));
    await own.locator("select").selectOption("clear_partner");
    await own.locator("textarea").fill("Fake reason: stepping back");
    await own.getByRole("button", { name: "Ask the other owner" }).click();
    const c2 = own.locator('input[autocomplete="one-time-code"]');
    if (await c2.waitFor({ timeout: 4000 }).then(() => true).catch(() => false)) { await c2.fill("123456"); await own.getByRole("button", { name: "Ask the other owner" }).click(); }
    const asked = await p.waitForSelector("text=Asked. Nothing changes until the other Zella Voice owner confirms it.", { timeout: 8000 }).then(() => true).catch(() => false);
    k.check("the partner's request about themselves is saved and says nothing changed yet", asked
      && k.sql(`select count(*) from public.platform_access_requests where kind = 'owner_change' and status = 'requested' and target_role = 'clear_partner'`) === "1"
      && k.sql(`select count(*) from public.platform_partner`) === "1");
    // review 6194759454: the request's own row must be there (a missing row fails), and it is theirs to cancel, not approve
    const mineRow = p.locator("li.sp-request", { hasText: "Remove partner@zella.test as a Zella Voice owner (they keep their admin role)" });
    await mineRow.waitFor({ state: "visible", timeout: 8000 });
    const mine = await mineRow.innerText();
    const approveButtons = await mineRow.getByRole("button", { name: "Approve" }).count();
    const cancelButtons = await mineRow.getByRole("button", { name: "Cancel request" }).count();
    k.check("the partner can't approve their own request (their row shows Cancel request, no Approve)", (await mineRow.count()) === 1 && approveButtons === 0 && cancelButtons === 1,
      `${approveButtons}/${cancelButtons} ${mine.replace(/\s+/g, " ").slice(0, 160)}`);
    await p.screenshot({ path: path.join(SHOTS, "partner-asked-to-step-down.png"), fullPage: true });
    k.check("no page errors", p.errors.length === 0, p.errors.slice(0, 2).join(" | "));
  } finally {
    await browser.close();
  }
  console.log(`${k.failures()} failed`);
  process.exit(k.failures() ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
