// PR #227 (owner decisions, 4 Dec 2026; QA-4, UX-1, UX-10, UX-18): the approvals queue on the Plans home ("Waiting for
// you"), in a real browser against the local stand in, the real owner-provision-business function and an ISOLATED test
// database with sql/zella_plan_step_guard.sql applied (and the Plans and offers files before it).
//   a Custom request below a minimum raised after it was made: no reason field at first; approving is refused and the
//     field appears (labelled, required); an empty reason is refused in the page and spoken; with a reason it is
//     approved and the reason is kept with the approver's id
//   a Stripe Checkout in flight, and a business that now pays through Stripe: the refusals in plain words, no field
// At 1280 and 360 wide (no sideways page scroll), screenshots at deviceScaleFactor 2. Nothing is sent anywhere.
// Needs: the stand in (local-backend.mjs, ZDB=<db>, ZTEST_PASSWORD_AAL2=1, ZFUNCTIONS with owner-provision-business),
// the function and the built app (README). Fake people and businesses only (SEC-4); the price list's Custom minimum is
// raised for the test and put back.   Usage: ZDB=<db> SHOTS=<folder> node tests/browser/plans-approvals.cjs
// It empties the approvals queue of the database it runs on (withdraws every waiting Custom request, declines every
// waiting discount), so it runs only on a database of its own, named zapprovals_<something>; any other name is refused
// before anything is loaded or touched (CodeAnt on #227)
if (!/^zapprovals_[a-z0-9_]+$/.test(process.env.ZDB ?? "")) {
  console.log("REFUSED: plans-approvals empties the approvals queue of its database. Run it only on a database of its own, named zapprovals_<something> (tests/browser/README.md).");
  process.exit(1);
}
const path = require("path");
const fs = require("fs");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "plans-approvals");
fs.mkdirSync(SHOTS, { recursive: true });
const APPROVER = "0aa00000-0000-0000-0000-000000000001", REQUESTER = "0aa00000-0000-0000-0000-000000000002";
const A_EMAIL = "approver227@zella.test", R_EMAIL = "requester227@zella.test";
const BIZ = { reason: "0aa00000-0000-0000-0000-0000000000b1", checkout: "0aa00000-0000-0000-0000-0000000000b2", stripe: "0aa00000-0000-0000-0000-0000000000b3" };
const NAMES = { reason: "Approvals Test Clinic", checkout: "Approvals Test Spa", stripe: "Approvals Test Gym" };
const CUST = { tier: "custom", billing_interval: "monthly", languages: ["en"], trial_enabled: false, price_cents: 300000, setup_fee_cents: 199900, minutes: 5000,
  texts: 4000, emails: 10000, team_seats: 12, phone_numbers: 2, locations: 5, business_users: 12, business_locations: 5, business_minutes_per_month: 5000,
  custom_reason: "Fake: a chain of five clinics" };

// a function called as a person (two step sign in), as the page's own session would
const as = (uid, q) => k.sql(`select set_config('request.jwt.claims', '${JSON.stringify({ sub: uid, role: "authenticated", aal: "aal2" })}', true), set_config('role', 'authenticated', true); ${q}`).split("\n").pop();
const minUsers = (n) => k.sql(`set session_replication_role = replica; update public.pricing_plan_limits l set value = ${n} from public.pricing_plans p
  where p.catalog_version = l.catalog_version and p.plan_code = l.plan_code and p.tier = 'custom' and l.limit_key = 'eligibility_min_users'
    and p.catalog_version = (select version from public.pricing_catalog_versions where is_current)`);
const ids = Object.values(BIZ).map((b) => `'${b}'`).join(",");

function people() {   // safe to run again: the test approver stays the database's owner (one must always remain)
  k.sql(`insert into auth.users (id, email, email_confirmed_at, invited_at) values ('${APPROVER}', '${A_EMAIL}', now(), now()), ('${REQUESTER}', '${R_EMAIL}', now(), now())
      on conflict (id) do nothing;
    insert into auth.mfa_factors (id, user_id, factor_type, status) select gen_random_uuid(), u.id, 'totp', 'verified' from auth.users u
      where u.id in ('${APPROVER}','${REQUESTER}') and not exists (select 1 from auth.mfa_factors f where f.user_id = u.id and f.status = 'verified');
    insert into public.platform_admins (user_id, role) select x.u, x.r from (values ('${APPROVER}'::uuid, 'zella_owner'), ('${REQUESTER}'::uuid, 'billing_admin')) x(u, r)
      where not exists (select 1 from public.platform_admins a where a.user_id = x.u);
    insert into public.platform_role_permissions (role, permission) values ('billing_admin', 'billing.view'), ('billing_admin', 'billing.manage') on conflict do nothing`);
}
// one business with one waiting Custom request (nothing else waits, so it is the card shown). The check needs an
// empty queue, so it withdraws every other waiting request: run it only on a test database of its own (README), never
// a shared one (CodeAnt on #227)
function oneRequest(kind) {
  k.sql(`set session_replication_role = replica;
    update public.custom_plan_requests set status = 'withdrawn' where status = 'pending';
    update public.discount_approvals set status = 'declined' where status = 'pending';
    delete from public.billing_checkouts where business_id in (${ids}); delete from public.subscriptions where business_id in (${ids});
    delete from public.business_plans where business_id in (${ids}); delete from public.custom_plan_requests where business_id in (${ids});
    delete from public.audit_logs where business_id in (${ids}); delete from public.businesses where id in (${ids});
    insert into public.businesses (id, name, onboarding_status) values ('${BIZ[kind]}', '${NAMES[kind]}', 'active')`);
  minUsers(10);
  if (kind === "checkout") {   // a plan in force, which the checkout was started for
    as(REQUESTER, `select public.zella_admin_plan_save('${BIZ[kind]}', '{"tier":"core","billing_interval":"monthly","languages":["en"],"trial_enabled":false}', '{}', 'key-pa-core-${Date.now()}')`);
  }
  const r = JSON.parse(as(REQUESTER, `select public.zella_admin_plan_save('${BIZ[kind]}', '${JSON.stringify(CUST)}', '{"minutes_high": "Fake reason for a test"}', 'key-pa-${kind}-${Date.now()}')`));
  if (r.result !== "pending_approval") throw new Error(`fixture: no Custom request for ${kind}: ${JSON.stringify(r)}`);
  if (kind === "reason") minUsers(20);   // the price list's minimum raised after the request: 12 users are now below it
  if (kind === "checkout") k.sql(`insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
    select business_id, id, 'pay', 'open', price_cents + setup_fee_cents, setup_fee_cents, 'pa-test-${Date.now()}' from public.business_plans where business_id = '${BIZ[kind]}'`);
  if (kind === "stripe") k.sql(`insert into public.subscriptions (business_id, status, provider, external_subscription_id) values ('${BIZ[kind]}', 'active', 'stripe', 'sub_test_pa')`);
  return r.request_id;
}

async function visit(browser, kind, width) {
  const req = oneRequest(kind);
  const ctx = await k.context(browser, width, 900, 2);
  const p = await k.page(ctx);
  await k.signIn(p, A_EMAIL, "/");
  await p.goto(k.APP + "/plans");
  const card = p.getByRole("region", { name: "Waiting for you" });
  await card.getByRole("heading", { name: NAMES[kind] }).waitFor();
  const tag = `${kind} ${width}`;
  const field = card.getByLabel("Why approve below the Custom minimum (required)");
  const noSideways = async (where) => k.check(`${tag}: ${where}: no sideways page scroll`,
    await p.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1));
  // the card's top just below the sticky header, or the reason field in the middle once it is shown
  const shot = async (name, at = null) => {
    if (at) await at.evaluate((el) => el.scrollIntoView({ block: "center" }));
    else { await card.evaluate((el) => el.scrollIntoView({ block: "start" })); await p.evaluate(() => window.scrollBy(0, -96)); }
    await p.screenshot({ path: path.join(SHOTS, `${kind}-${name}-${width}.png`), fullPage: false });
  };
  const status = () => k.sql(`select status from public.custom_plan_requests where id = '${req}'`);
  const approve = async () => { await card.getByRole("button", { name: "Approve" }).click(); await p.waitForFunction(() => !document.body.innerText.includes("Working…"), null, { timeout: 15000 }); };

  k.check(`${tag}: no reason field before the server asks for one`, (await field.count()) === 0);
  await noSideways("the waiting card"); await shot("1-waiting");
  await approve();
  let text = await card.innerText().catch(() => "");
  if (kind === "reason") {
    k.check(`${tag}: refused in words: a reason is needed`, /These terms are now below the Custom minimum, so approving them needs a written reason\. Write it below, then approve again\. Nothing was changed\./.test(text), text.slice(0, 300).replace(/\s+/g, " "));
    k.check(`${tag}: the reason field appears, labelled and required`, (await field.count()) === 1 && (await field.getAttribute("required")) !== null);
    k.check(`${tag}: still pending, nothing saved`, status() === "pending");
    await noSideways("the reason field"); await shot("2-reason-asked", field);
    await approve();   // empty: refused in the page, nothing sent
    const err = card.locator(`[role=alert]#po-reason-error-${req}`);
    k.check(`${tag}: an empty reason is refused and spoken (role alert, tied to the field)`, (await err.count()) === 1 && (await err.innerText()) === "Write a reason of at least 5 characters."
      && (await field.getAttribute("aria-invalid")) === "true" && ((await field.getAttribute("aria-describedby")) ?? "").includes(`po-reason-error-${req}`));
    // shown as an error, not as the muted hint (UX-14: the words carry it; the color supports it)
    const colors = await p.evaluate((id) => [getComputedStyle(document.getElementById(id)).color, getComputedStyle(document.querySelector("p.po-error")).color], `po-reason-error-${req}`);
    k.check(`${tag}: the empty reason error has the error color`, colors[0] === colors[1], colors.join(" vs "));
    k.check(`${tag}: still pending after the empty try`, status() === "pending");
    await shot("3-reason-empty", field);
    await field.fill("Fake: agreed with the owner on the sales call");
    await approve();
    text = await p.locator("body").innerText();
    k.check(`${tag}: approved with the reason, in past tense`, /Approved\. Approvals Test Clinic's Custom price is saved as plan version 1\./.test(text), text.match(/Approved.{0,80}/)?.[0]);
    k.check(`${tag}: the reason is kept on the request with the approver's id`, k.sql(`select a ->> 'reason' || '|' || (a ->> 'given_by') from public.custom_plan_requests c, jsonb_array_elements(c.acknowledged_warnings) a
      where c.id = '${req}' and a ->> 'code' = 'custom_below_minimum'`) === `Fake: agreed with the owner on the sales call|${APPROVER}` && status() === "approved");
    await noSideways("the approved message");
    await p.getByText(/Approved\. Approvals Test Clinic/).scrollIntoViewIfNeeded();
    await p.screenshot({ path: path.join(SHOTS, `${kind}-4-approved-${width}.png`), fullPage: false });
    minUsers(10);
  } else {
    const want = kind === "checkout"
      ? "A Stripe payment for this business is still in progress, so its plan can't change yet. Try again once it finishes or expires. Nothing was changed."
      : "This business now pays through Stripe, so its plan changes only through Stripe. Nothing was changed.";
    k.check(`${tag}: refused in plain words`, text.includes(want), text.includes(want) ? "" : text.slice(0, 300).replace(/\s+/g, " "));
    k.check(`${tag}: no code shown, no reason field, still pending`, !/CHECKOUT_IN_PROGRESS|STRIPE_PLAN_MANAGED/.test(text) && (await field.count()) === 0 && status() === "pending");
    await noSideways("the refusal"); await shot("2-refused");
  }
  k.check(`${tag}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
  await ctx.close();
}

(async () => {
  k.guard();
  const browser = await k.chromium.launch();
  try {
    people();
    for (const kind of ["reason", "checkout", "stripe"]) for (const w of [1280, 360]) await visit(browser, kind, w);
  } finally {
    minUsers(10);
    await browser.close();
  }
  console.log(`\n${k.failures() ? "FAILED" : "ALL PASSED"} (${k.failures()} failed). Screenshots: ${SHOTS}`);
  process.exit(k.failures() ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
