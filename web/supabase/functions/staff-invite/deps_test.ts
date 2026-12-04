// deno test -A web/supabase/functions/staff-invite/deps_test.ts   (fake clients only: no Supabase, no email)
// The one wiring of the invitation email: the two modes differ only in how the invitation is finished.
import { assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { invitationDeps } from "./deps.ts";

function client(name: string, log: string[]) {
  return { rpc: async (fn: string, args: Record<string, unknown>) => { log.push(`${name}:${fn}:${JSON.stringify(args)}`); return { data: "sent", error: null }; } } as unknown as SupabaseClient;
}

Deno.test("member mode finishes with the server key and the member as actor (unchanged)", async () => {
  const log: string[] = [];
  const d = invitationDeps({ admin: client("server", log), caller: client("caller", log), publicClient: client("public", log), appUrl: "https://app.example.test", mode: "member" });
  assertEquals(await d.finalize("i1", "u-owner", "u-new", false), "sent");
  assertEquals(log, ['server:zella_staff_invite_finalize:{"p_invitation_id":"i1","p_actor":"u-owner","p_auth_user_id":"u-new","p_existing_account":false}']);
});

// Owner decision of 3 Dec 2026 (PR #169 review): the platform finalizer is server only. It is called with the server key,
// naming the admin it acts for (checked again in the database by user id); the session never calls it.
Deno.test("platform admin mode finishes with the server key and the verified admin as actor, never as the session", async () => {
  const log: string[] = [];
  const d = invitationDeps({ admin: client("server", log), caller: client("caller", log), publicClient: client("public", log), appUrl: "https://app.example.test", mode: "platform_admin" });
  assertEquals(await d.finalize("i1", "u-platform", "u-new", true), "sent");
  assertEquals(log, ['server:zella_admin_staff_invite_finalize:{"p_actor":"u-platform","p_invitation_id":"i1","p_auth_user_id":"u-new","p_existing_account":true}']);
});

Deno.test("both modes ask the database's two step rule as the caller", async () => {
  for (const mode of ["member", "platform_admin"] as const) {
    const log: string[] = [];
    const caller = { rpc: async (fn: string) => { log.push(fn); return { data: true, error: null }; } } as unknown as SupabaseClient;
    const d = invitationDeps({ admin: client("server", log), caller, publicClient: client("public", log), appUrl: "https://app.example.test", mode });
    assertEquals(await d.mfaSatisfied(), true);
    assertEquals(log, ["zella_mfa_satisfied"]);
  }
});

// The cutover (docs/admin/MANAGE_BACKEND.md, deploy order step 2, PR #169 review): the new senders are deployed before
// sql/zella_invite_emails_switch.sql is applied. Until it lands, the gate is missing and the sender must fail closed
// (NOT_INSTALLED: nothing sent, logic_test.ts "a switch that can't be read sends nothing"), in both modes.
Deno.test("before the switch migration is applied, the gate reads as NOT_INSTALLED, so nothing is sent; other errors stay errors", async () => {
  for (const mode of ["member", "platform_admin"] as const) {
    for (const error of [{ code: "PGRST202", message: "Could not find the function public.zella_invite_email_gate" }, { code: "42883", message: "could not find the function in the schema cache" }]) {
      const admin = { rpc: async () => ({ data: null, error }) } as unknown as SupabaseClient;
      const d = invitationDeps({ admin, caller: admin, publicClient: admin, appUrl: "https://app.example.test", mode });
      let code: unknown = null;
      try { await d.emailGate("i1", "u1"); } catch (e) { code = (e as { code?: string }).code; }
      assertEquals(code, "NOT_INSTALLED", `${mode} ${error.code}`);
    }
    const down = { rpc: async () => ({ data: null, error: { code: "08006", message: "connection failure" } }) } as unknown as SupabaseClient;
    let code: unknown = "none";
    try { await invitationDeps({ admin: down, caller: down, publicClient: down, appUrl: "https://app.example.test", mode }).emailGate("i1", "u1"); }
    catch (e) { code = (e as { code?: string }).code; }
    assertEquals(code, undefined, mode);   // logic.ts answers EMAIL_SWITCH_UNAVAILABLE and sends nothing
    const off = { rpc: async () => ({ data: { live: false }, error: null }) } as unknown as SupabaseClient;
    assertEquals(await invitationDeps({ admin: off, caller: off, publicClient: off, appUrl: "https://app.example.test", mode }).emailGate("i1", "u1"), { live: false, claim: null, busy: false });
  }
});

Deno.test("the gate's claim and the release reach the database with the server key", async () => {
  const log: string[] = [];
  const admin = { rpc: async (fn: string, args: Record<string, unknown>) => { log.push(`${fn}:${JSON.stringify(args)}`);
    return { data: fn === "zella_invite_email_gate" ? { live: true, claim: "c1" } : true, error: null }; } } as unknown as SupabaseClient;
  const d = invitationDeps({ admin, caller: admin, publicClient: admin, appUrl: "https://app.example.test", mode: "member" });
  assertEquals(await d.emailGate("i1", "u1"), { live: true, claim: "c1", busy: false });
  assertEquals(await d.releaseSend("i1", "c1"), true);
  assertEquals(log, ['zella_invite_email_gate:{"p_invitation_id":"i1","p_actor":"u1"}', 'zella_invite_send_release:{"p_invitation_id":"i1","p_claim":"c1"}']);
});
