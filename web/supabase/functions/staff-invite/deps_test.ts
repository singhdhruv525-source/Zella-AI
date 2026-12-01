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

Deno.test("platform admin mode finishes as the caller, so the database checks businesses.manage and two step sign in", async () => {
  const log: string[] = [];
  const d = invitationDeps({ admin: client("server", log), caller: client("caller", log), publicClient: client("public", log), appUrl: "https://app.example.test", mode: "platform_admin" });
  assertEquals(await d.finalize("i1", "u-platform", "u-new", true), "sent");
  assertEquals(log, ['caller:zella_admin_staff_invite_finalize:{"p_invitation_id":"i1","p_auth_user_id":"u-new","p_existing_account":true}']);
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
