// #169 rebuild R6: the invitation emails switch auth_invite_emails_live in owner-provision-business (D-113, D-145, D-146;
// NN-3, ARC-8). The owner's invitation (Finish setup and Resend invitation) asks zella_invite_email_gate first; Zella Voice's
// own admin invitations (admin_invite) never do and always send. Fakes only: no network, nothing is emailed.
// deno test --no-lock -A web/supabase/functions/owner-provision-business/invite_gate_test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { ownerInviteChecks } from "./settings.ts";

// index.ts starts the server when it is imported; here it must not.
(Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
const { adminInvite, invitationResend, AUDITED } = await import("./index.ts");

const OWNER = "3e000000-0000-0000-0000-0000000000a1";
const BIZ = "3e000000-0000-0000-0000-00000000b000";

// A fake service client. Every query chain records its table and filters; answers come from `rows`. The switch is OFF:
// the gate answers { live: false } to anyone who asks it.
let lastFilters: Record<string, unknown> = {};   // the eq filters of the fake's last update
function fakeAdmin(rows: { business?: unknown; invitation?: unknown; gates?: boolean[]; updates?: boolean; fallback?: string; dbFallback?: string | null | "missing"; dbFallbackSeq?: (string | null)[]; sentGuard?: boolean; giveBack?: boolean; reopenError?: { code: string; message: string } } = {}) {
  let asked = 0; let fbAsked = 0;
  const log: string[] = [];
  const query = (table: string) => {
    const filters: Record<string, unknown> = {};
    let op = "select"; let patch: unknown = null;
    const answer = () => {
      log.push(`${op}:${table}${filters.user_id ? `:${filters.user_id}` : ""}${rows.updates && patch ? `:${JSON.stringify(patch)}` : ""}`);
      if (op === "update") lastFilters = { ...filters };
      // sentGuard: the D-228 trigger, as the database runs it once the number is gone: every write to 'sent' is refused
      if (op === "update" && rows.sentGuard && (patch as { status?: string } | null)?.status === "sent") return { data: null, error: { code: "P0001", message: "FALLBACK_NUMBER_REQUIRED" } };
      // reopenError: the database refuses Resend's reopen (sent to pending), e.g. the D-228 guard once the number is gone
      if (op === "update" && rows.reopenError && (patch as { status?: string } | null)?.status === "pending") return { data: null, error: rows.reopenError };
      if (op !== "select") return { data: rows.updates ? [{ id: "inv-1" }] : [], error: null };
      if (table === "platform_admins") return { data: filters.user_id === OWNER ? { role: "zella_owner", is_active: true } : null, error: null };
      if (table === "businesses") return { data: rows.business ?? null, error: null };
      if (table === "business_invitations") return { data: rows.invitation ?? null, error: null };
      // the receptionist and its saved rules (D-228: Resend checks the fallback number)
      if (table === "ai_agents") return { data: rows.fallback ? { id: "agent-1", name: "Receptionist", status: "active" } : null, error: null };
      if (table === "ai_agent_configs") return { data: rows.fallback ? { escalation_rules: { fallback_number: rows.fallback } } : null, error: null };
      return { data: null, error: null };
    };
    const chain: Record<string, unknown> = {};
    for (const m of ["select", "eq", "neq", "is", "in", "order", "limit"]) {
      chain[m] = (k?: string, v?: unknown) => { if (m === "eq" && typeof k === "string") filters[k] = v; return chain; };
    }
    chain.update = (p?: unknown) => { op = "update"; patch = p ?? null; return chain; };
    chain.insert = () => { op = "insert"; return chain; };
    chain.maybeSingle = () => Promise.resolve(answer());
    chain.single = () => Promise.resolve(answer());
    chain.then = (ok: (v: unknown) => unknown, ko?: (e: unknown) => unknown) => Promise.resolve(answer()).then(ok, ko);
    return chain;
  };
  const admin = {
    from: (t: string) => query(t),
    rpc: (name: string, args: Record<string, unknown>) => {
      log.push(`rpc:${name}`);
      if (name === "zella_invite_email_gate") { asked++; return Promise.resolve({ data: { live: rows.gates?.[asked - 1] ?? false }, error: null }); }
      if (name === "zella_platform_is_approver") return Promise.resolve({ data: args.p_user === OWNER, error: null });
      // the database's own rule for the fallback number (sql/zella_fallback_number_required.sql); "missing": not applied
      if (name === "zella_fallback_number") {
        fbAsked++;
        if (rows.dbFallbackSeq) return Promise.resolve({ data: rows.dbFallbackSeq[Math.min(fbAsked, rows.dbFallbackSeq.length) - 1], error: null });
        if (rows.dbFallback === "missing") return Promise.resolve({ data: null, error: { code: "PGRST202", message: "Could not find the function public.zella_fallback_number" } });
        return Promise.resolve({ data: rows.dbFallback === undefined ? (rows.fallback ?? null) : rows.dbFallback, error: null });
      }
      if (name === "zella_owner_invitation_give_back") { log.push(`giveback:${JSON.stringify(args)}`); return Promise.resolve({ data: rows.giveBack ?? true, error: null }); }
      if (name === "zella_admin_access_set") return Promise.resolve({ data: { reason: null }, error: null });
      return Promise.resolve({ data: true, error: null });
    },
    auth: { admin: {
      listUsers: () => Promise.resolve({ data: { users: [] }, error: null }),
      inviteUserByEmail: (email: string) => { log.push(`email:${email}`); return Promise.resolve({ data: { user: { id: "u-new-admin" } }, error: null }); },
    } },
  };
  return { admin: admin as unknown as SupabaseClient, log };
}

Deno.test("D-146: a Zella Voice admin invitation is emailed while invitation emails are switched off", async () => {
  const { admin, log } = fakeAdmin();
  const r = await adminInvite(admin, { email: "new.admin@example.com", role: "read_only_admin" }, OWNER);
  assertEquals([r.invited, r.email], [true, "new.admin@example.com"]);
  assert(log.includes("email:new.admin@example.com"), log.join(", "));
  assertEquals(log.filter((l) => l === "rpc:zella_invite_email_gate").length, 0);   // never asks the switch
});

Deno.test("D-145: Resend invitation while emails are off: nothing emailed, claimed or changed; the answer says so", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null },
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "pending", invited_at: null, updated_at: null },
  });
  const r = await invitationResend(admin, { businessId: BIZ }, OWNER) as Record<string, unknown>;
  assertEquals([r.emailsOff, r.invitationStatus, r.email], [true, "pending", "owner@example.com"]);
  assertEquals(log.filter((l) => l.startsWith("email:") || l.startsWith("update:") || l.startsWith("insert:")), []);
  assertEquals(log.filter((l) => l === "rpc:zella_invite_email_gate").length, 1);
});

Deno.test("D-145: Resend invitation asks the switch before its claim and its email; Finish setup passes the switch", () => {
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  const resend = src.slice(src.indexOf("async function invitationResend"), src.indexOf("const invited = { user: { id: sent.userId } }"));
  const gate = resend.indexOf("inviteEmailGate(");
  assert(gate > 0, "invitationResend asks inviteEmailGate");
  assert(gate < resend.indexOf("const lease ="), "before the claim");
  assert(gate < resend.indexOf("sendOwnerEmail("), "before the email");
  const finish = src.slice(src.indexOf("async function finishSetup"), src.indexOf("async function finishSetup") + 6000);
  assert(finish.includes("emailGate: (id) => inviteEmailGate(admin, id, actorId)"), "Finish setup asks the gate as the person finishing");
  const invite = src.slice(src.indexOf("async function adminInvite"), src.indexOf("export const ACCESS_REFUSALS"));
  assertEquals(invite.includes("inviteEmailGate") || invite.includes("zella_invite_email_gate"), false);   // D-146
});

Deno.test("D-145: the activity log says a held resend wasn't emailed, never 'resent' or 'failed'", () => {
  const entry = AUDITED.invitation_resend({}, { businessId: BIZ, email: "owner@example.com", invitationStatus: "pending", emailsOff: true, before: { status: "pending" } });
  assertEquals(entry.action, "invitation.resend_held");
  assertEquals((entry.new_data as Record<string, unknown>).emails_off, true);
  const fin = AUDITED.setup_finish({}, { businessId: BIZ, businessName: "Glow", completed: true, invitationStatus: "pending", emailsOff: true, after: {} });
  assertEquals([fin.action, (fin.new_data as Record<string, unknown>).emails_off], ["setup.finished", true]);
  // CodeAnt on #704 (P2): an invitation that failed earlier, held now: the finish is not "invitation.failed"
  const earlier = AUDITED.setup_finish({}, { businessId: BIZ, businessName: "Glow", completed: true, invitationStatus: "failed", emailsOff: true, after: {} });
  assertEquals([earlier.action, (earlier.new_data as Record<string, unknown>).emails_off], ["setup.finished", true]);
});

// Owner review M1 on #704: Settings > Business onboarding says an owner invitation is saved, not emailed (UX-1), instead
// of "Missing", from the invitation's own status (pending = never emailed)
Deno.test("onboarding checks: an owner invitation that is saved but not emailed is told apart from a missing one", () => {
  assertEquals(ownerInviteChecks([{ status: "pending" }]), { owner_invited: false, owner_invite_saved: true });
  assertEquals(ownerInviteChecks([{ status: "sent" }]), { owner_invited: true, owner_invite_saved: false });
  assertEquals(ownerInviteChecks([{ status: "accepted" }, { status: "pending" }]), { owner_invited: true, owner_invite_saved: false });
  assertEquals(ownerInviteChecks([{ status: "failed" }]), { owner_invited: false, owner_invite_saved: false });
  assertEquals(ownerInviteChecks([]), { owner_invited: false, owner_invite_saved: false });
});

// CodeAnt on #704 (P1): Resend asks the switch once more right before the email (the dispatch boundary). Turned off
// after the claim: the claim is given back (status and updated_at as they were), nothing is emailed, the answer says so
Deno.test("Resend: switched off between the first check and the email: claim given back, nothing emailed", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null }, gates: [true, false], updates: true, fallback: "+15550103000",
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "failed", invited_at: null, updated_at: "2026-12-01T10:00:00.000Z" },
  });
  Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
  const r = await invitationResend(admin, { businessId: BIZ }, OWNER) as Record<string, unknown>;
  assertEquals([r.emailsOff, r.invitationStatus], [true, "failed"]);
  assertEquals(log.filter((l) => l.startsWith("email:")), []);
  assertEquals(log.filter((l) => l === "rpc:zella_invite_email_gate").length, 2);
  const updates = log.filter((l) => l.startsWith("update:business_invitations"));
  assertEquals(updates.at(-1), 'update:business_invitations:{"status":"failed","updated_at":"2026-12-01T10:00:00.000Z"}');
});

// D-228 (owner, 6 Dec 2026, option A): Resend invitation checks the fallback number before anything is claimed or
// emailed, so an invitation that failed earlier is never emailed (and only then refused by the database) while the
// business has no valid fallback number. The database refuses the claim too.
Deno.test("D-228: Resend invitation without a valid fallback number: refused before the claim and the email", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} },
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "failed", invited_at: null, updated_at: null },
    gates: [true, true],
  });
  let err: unknown = null;
  try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
  assert(err instanceof Error, "refused");
  assertEquals((err as Error).message, "This business needs a valid fallback number: the owner can't be invited and the business can't go live without one, and a live business's number can be replaced but not removed. Nothing was saved.");
  assertEquals((err as { status?: number }).status, 409);
  assertEquals(log.filter((l) => l.startsWith("email:") || l.startsWith("update:") || l.startsWith("insert:")), []);
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  const resend = src.slice(src.indexOf("async function invitationResend"), src.indexOf("const invited = { user: { id: sent.userId } }"));
  const check = resend.indexOf("savedFallbackNumber(");
  assert(check > 0 && check < resend.indexOf("const lease =") && check < resend.indexOf("sendOwnerEmail("), "before the claim and the email");
});

// CodeAnt P1 on #681 (6 Dec 2026): Resend asks the database's rule, which also refuses a number that is an active Zella
// Voice number; only when that file isn't applied yet does it use the saved rules alone.
Deno.test("D-228: Resend refuses a fallback number the database doesn't accept (a Zella Voice number), before any email", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} },
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "failed", invited_at: null, updated_at: null },
    gates: [true, true], fallback: "+15550103000", dbFallback: null,
  });
  let err: unknown = null;
  try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
  assert(err instanceof Error, "refused");
  assertEquals((err as { status?: number }).status, 409);
  assert(log.includes("rpc:zella_fallback_number"), log.join(", "));
  assertEquals(log.filter((l) => l.startsWith("email:") || l.startsWith("update:") || l.startsWith("insert:")), []);
});

Deno.test("D-228: before the fallback file is applied, Resend checks the saved rules alone", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} },
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "failed", invited_at: null, updated_at: null },
    gates: [true, true], dbFallback: "missing",
  });
  let err: unknown = null;
  try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
  assertEquals((err as { status?: number })?.status, 409);
  assertEquals(log.filter((l) => l.startsWith("email:")), []);
});

// CodeAnt on #681 (903d3e47): the reopen is committed before the email, which releases the fallback lock; a Zella Voice
// number registered meanwhile (or a changed setup answer) can make the number invalid. The number is asked again right
// before the email is handed to Auth: no longer valid, the claim is given back as it was and nothing is emailed.
const FALLBACK_AT_SEND_RESEND = "The fallback number stopped being valid while the invitation was being sent (for example it is now a Zella Voice number), so nothing was emailed. Save a valid fallback number, then send it again.";
Deno.test("D-228: Resend: the fallback number turned invalid after the claim: claim given back, nothing emailed", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} }, updates: true,
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "failed", invited_at: null, updated_at: "2026-12-01T10:00:00.000Z" },
    gates: [true, true], fallback: "+15550103000", dbFallbackSeq: ["+15550103000", null],
  });
  Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
  let err: unknown = null;
  try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
  assert(err instanceof Error, "refused");
  assertEquals([(err as Error).message, (err as { status?: number }).status], [FALLBACK_AT_SEND_RESEND, 409]);
  assertEquals(log.filter((l) => l.startsWith("email:")), []);
  assertEquals(log.filter((l) => l === "rpc:zella_fallback_number").length, 2);
  // asked again after the claim and the last switch check, right before the email
  assert(log.lastIndexOf("rpc:zella_fallback_number") > log.lastIndexOf("rpc:zella_invite_email_gate"), log.join(", "));
  const updates = log.filter((l) => l.startsWith("update:business_invitations"));
  assertEquals(updates.at(-1), 'update:business_invitations:{"status":"failed","updated_at":"2026-12-01T10:00:00.000Z"}');
});
Deno.test("D-228: Resend: the fallback number can't be read right before the email: claim given back, nothing emailed", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} }, updates: true,
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "failed", invited_at: null, updated_at: "2026-12-01T10:00:00.000Z" },
    gates: [true, true], fallback: "+15550103000",
  });
  const rpc = admin.rpc.bind(admin); let n = 0;
  (admin as unknown as { rpc: unknown }).rpc = (name: string, args: Record<string, unknown>) =>
    name === "zella_fallback_number" && ++n === 2 ? Promise.resolve({ data: null, error: { code: "08006", message: "connection lost" } }) : rpc(name, args);
  Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
  let err: unknown = null;
  try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
  assertEquals((err as { status?: number })?.status, 503);
  assertEquals(log.filter((l) => l.startsWith("email:")), []);
  const updates = log.filter((l) => l.startsWith("update:business_invitations"));
  assertEquals(updates.at(-1), 'update:business_invitations:{"status":"failed","updated_at":"2026-12-01T10:00:00.000Z"}');
});

// Backend review of #681 (fe59fabe, P2): an invitation that was 'sent' is reopened by Resend (to pending, with a lease);
// giving it back writes 'sent' at its old time, which the D-228 trigger refuses once the number is gone (every move to
// sent is checked). The give-back goes through zella_owner_invitation_give_back, which restores exactly that claim, so
// the person gets the real answer and the invitation isn't left looking "already being sent".
const SENT_AT = "2026-12-01T10:00:00.000Z";
Deno.test("D-228: Resend of a sent invitation: the number turned invalid after the claim: given back as sent, 409, nothing emailed", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} }, updates: true, sentGuard: true,
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "sent", invited_at: "2026-11-20T10:00:00.000Z", updated_at: SENT_AT },
    gates: [true, true], fallback: "+15550103000", dbFallbackSeq: ["+15550103000", null],
  });
  Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
  let err: unknown = null;
  try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
  assertEquals([(err as Error)?.message, (err as { status?: number })?.status], [FALLBACK_AT_SEND_RESEND, 409]);
  assertEquals(log.filter((l) => l.startsWith("email:")), []);
  const back = log.filter((l) => l.startsWith("giveback:")).map((l) => JSON.parse(l.slice("giveback:".length)));
  assertEquals(back.length, 1, log.join(", "));
  assertEquals([back[0].p_invitation, back[0].p_updated_at], ["inv-1", SENT_AT]);
  assert(typeof back[0].p_lease === "string" && Date.parse(back[0].p_lease) > Date.now(), "names this request's lease");
});
Deno.test("D-228: Resend of a sent invitation: emails switched off after the claim: given back as sent through the server", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} }, updates: true, sentGuard: true,
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "sent", invited_at: "2026-11-20T10:00:00.000Z", updated_at: SENT_AT },
    gates: [true, false], fallback: "+15550103000",
  });
  Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
  const r = await invitationResend(admin, { businessId: BIZ }, OWNER) as { emailsOff?: boolean; invitationStatus?: string };
  assertEquals([r.emailsOff, r.invitationStatus], [true, "sent"]);
  assertEquals(log.filter((l) => l.startsWith("email:")), []);
  assertEquals(log.filter((l) => l.startsWith("giveback:")).length, 1, log.join(", "));
});

// Backend review of #681 (48322359, P3): the server answers false when it gives nothing back (an old sent invitation
// with no account linked, or a lease that isn't this request's any more). The claim is then given back with the
// direct write, only while the lease is still this request's (the trigger still checks it), never left pending.
Deno.test("D-228: Resend: the server gives nothing back: the direct write gives the claim back, under the lease", async () => {
  const { admin, log } = fakeAdmin({
    business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} }, updates: true, giveBack: false,
    invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "sent", invited_at: "2026-11-20T10:00:00.000Z", updated_at: SENT_AT },
    gates: [true, true], fallback: "+15550103000", dbFallbackSeq: ["+15550103000", null],
  });
  Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
  let err: unknown = null;
  try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
  assertEquals([(err as Error)?.message, (err as { status?: number })?.status], [FALLBACK_AT_SEND_RESEND, 409]);
  assertEquals(log.filter((l) => l.startsWith("email:")), []);
  const gb = log.findIndex((l) => l.startsWith("giveback:"));
  assert(gb >= 0, log.join(", "));
  assertEquals(log.slice(gb + 1).filter((l) => l.startsWith("update:business_invitations")), [`update:business_invitations:{"status":"sent","updated_at":"${SENT_AT}"}`]);
});

// CodeAnt on #681 (09480f81, two Major threads): the reopen (sent to pending) is refused by the database, so the row is
// still sent under this request's lease. Its error is checked: the lease is given back on the row as it is (updated_at
// as it was, status untouched, only while the lease is still this request's) and nothing is emailed, so the invitation
// isn't left looking "already being sent" until the lease runs out.
for (const [label, reopenError, answer] of [
  ["the D-228 guard refuses it (the number turned invalid)", { code: "P0001", message: "FALLBACK_NUMBER_REQUIRED" }, [FALLBACK_AT_SEND_RESEND, 409]],
  ["any other error", { code: "08006", message: "connection lost" }, ["connection lost", undefined]],
] as const) {
  Deno.test(`D-228: Resend of a sent invitation: the reopen is refused (${label}): the lease is given back, nothing emailed`, async () => {
    const { admin, log } = fakeAdmin({
      business: { id: BIZ, name: "Glow", cancelled_at: null, setup_data: {} }, updates: true, reopenError: { ...reopenError },
      invitation: { id: "inv-1", email: "owner@example.com", owner_name: "Pat", status: "sent", invited_at: "2026-11-20T10:00:00.000Z", updated_at: SENT_AT },
      gates: [true, true], fallback: "+15550103000",
    });
    Deno.env.set("ZELLA_APP_URL", "https://app.example.com");
    let err: unknown = null;
    try { await invitationResend(admin, { businessId: BIZ }, OWNER); } catch (e) { err = e; }
    assertEquals([(err as { message?: string })?.message, (err as { status?: number })?.status], [...answer]);
    assertEquals(log.filter((l) => l.startsWith("email:")), []);
    const updates = log.filter((l) => l.startsWith("update:business_invitations"));
    assertEquals(updates.at(-1), `update:business_invitations:{"updated_at":"${SENT_AT}"}`, log.join(", "));
    // only the still-sent row under this request's lease (moveOwnerInvitation's open states don't include sent)
    assertEquals(lastFilters["status"], "sent");
    assert(typeof lastFilters["updated_at"] === "string" && Date.parse(lastFilters["updated_at"] as string) > Date.now(), "under this request's lease");
    assertEquals(log.filter((l) => l.startsWith("giveback:")), []);   // the row is still sent: the server's give-back can't match it
  });
}
