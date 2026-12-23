// The sender number and address (owner, 20 Dec 2026, sql/zella_sender_setting_rules.sql): saved only through the
// database's own save with the reason; its refusals in words; the database writes the audit row, so the edge writes none.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { AUDITED, SENDER_SETTING_KEYS, SENDER_SETTING_NOT_INSTALLED, SENDER_SETTING_WORDS, senderSettingSave } from "./index.ts";

// deno-lint-ignore no-explicit-any
const client = (answer: any) => {
  const calls: unknown[] = [];
  // deno-lint-ignore no-explicit-any
  return { calls, admin: { rpc: (fn: string, args: unknown) => { calls.push([fn, args]); return Promise.resolve(answer); } } as any };
};
const USER = "c7100000-0000-0000-0000-000000000001";

Deno.test("only the two sender keys go to the database's save", () => {
  assertEquals([...SENDER_SETTING_KEYS].sort(), ["email_from_address", "sms_from_number"]);
});

Deno.test("the save sends the owner, the key, the value and the reason", async () => {
  const c = client({ data: { value: "support@new.test", previous: "hello@old.test", changed: true }, error: null });
  const r = await senderSettingSave(c.admin, "email_from_address", "support@new.test", "Moving to the support mailbox", USER);
  assertEquals(c.calls, [["zella_admin_sender_setting_save", { p_actor: USER, p_key: "email_from_address", p_value: "support@new.test", p_reason: "Moving to the support mailbox" }]]);
  assertEquals(r, { key: "email_from_address", value: "support@new.test", previous: "hello@old.test", changed: true, audited: true });
  // the database recorded it with the reason: the edge writes no second audit row
  assertEquals(AUDITED.platform_setting_save({}, r), null);
  // another setting is still recorded by the edge
  assertEquals(AUDITED.platform_setting_save({}, { key: "team_summary_hour", value: 8, previous: 7 }).action, "platform.setting_updated");
});

Deno.test("each refusal in words, nothing changed", async () => {
  for (const code of Object.keys(SENDER_SETTING_WORDS)) {
    const c = client({ data: null, error: { code: "P0001", message: code } });
    const e = await assertRejects(() => senderSettingSave(c.admin, "sms_from_number", "+15551234567", "x", USER));
    assertEquals((e as Error).message, SENDER_SETTING_WORDS[code][0]);
    assertEquals(/Nothing was changed\.$/.test((e as Error).message), true, code);
  }
  const c = client({ data: null, error: { code: "PGRST202", message: "Could not find the function" } });
  const e = await assertRejects(() => senderSettingSave(c.admin, "sms_from_number", "+15551234567", "x", USER));
  assertEquals((e as Error).message, SENDER_SETTING_NOT_INSTALLED);
});

Deno.test("the words follow the house style: Zella Voice in full, no raw keys", () => {
  for (const [w] of Object.values(SENDER_SETTING_WORDS)) assertEquals(/Zella(?! Voice)|_/.test(w), false, w);
});
