import { assert, assertEquals, assertMatch, assertNotMatch } from "jsr:@std/assert@1";
import { assigneeName, CATEGORY_REFUSAL, CATEGORY_REQUIRED, TICKET_CATEGORIES, ticketCategory } from "./tickets.ts";

const SQL = new URL("../../../../sql/zella_support_ticket_categories.sql", import.meta.url);
const INDEX = new URL("./index.ts", import.meta.url);

Deno.test("the category keys are exactly the database check's list, in its order", async () => {
  const sql = await Deno.readTextFile(SQL);
  const check = sql.match(/add constraint support_tickets_category_check check \(category is null or category in\s*\(([^)]*)\)/)?.[1] ?? "";
  assertEquals(check.split(",").map((k) => k.trim().replace(/'/g, "")), [...TICKET_CATEGORIES]);
});

Deno.test("a listed key is kept; a word, free text, a wrong type or nothing is refused with words", () => {
  for (const k of TICKET_CATEGORIES) assertEquals(ticketCategory(k), { key: k });
  for (const v of ["Billing", "phone", "calls ", "CALLS", "technical", 3, ["calls"], {}]) assertEquals(ticketCategory(v), { refusal: CATEGORY_REFUSAL }, JSON.stringify(v));
  for (const v of [undefined, null, "", "  "]) assertEquals(ticketCategory(v), { refusal: CATEGORY_REQUIRED }, JSON.stringify(v));
  for (const words of [CATEGORY_REFUSAL, CATEGORY_REQUIRED]) {
    assertNotMatch(words, /texts_email|calendar\b|support_tickets|sql/);
    assertNotMatch(words, / [-–—] /);
  }
});

Deno.test("ticket_create and ticket_update check the category before writing", async () => {
  const src = await Deno.readTextFile(INDEX);
  const create = src.slice(src.indexOf("async function ticketCreate("), src.indexOf("async function ticketUpdate("));
  assert(create.indexOf("ticketCategory(fields.category)") > 0 && create.indexOf("ticketCategory(fields.category)") < create.indexOf(".insert("), "create checks first");
  assertNotMatch(create, /category: text\(fields\.category/);
  const update = src.slice(src.indexOf("async function ticketUpdate("), src.indexOf("// Plans & subscriptions"));
  assertMatch(update, /if \(fields\.category !== undefined\) \{\s*const picked = ticketCategory\(fields\.category\);\s*if \("refusal" in picked\) throw new InputError\(picked\.refusal\);/);
  assertMatch(update, /changes\.category = \{ from: ticket\.category, to: picked\.key \}/);
});

Deno.test("no user id or sql file name reaches the page from the ticket list or a failed reply", async () => {
  const src = await Deno.readTextFile(INDEX);
  assertNotMatch(src, /email: emails\[id\] \?\? id/);
  assertMatch(src, /assignees: adminIds\.map\(\(id\) => \(\{ id, email: emails\[id\] \?\? null, name: assigneeName\(emails\[id\]\) \}\)\)/);
  const reply = src.slice(src.indexOf('admin.rpc("zella_admin_ticket_reply"'), src.indexOf("changes.reply_added = true"));
  assertNotMatch(reply.replace(/\/zella_admin_ticket_reply\|does not exist\|PGRST202\/i/, ""), /sql\/|\.sql/);
  assertEquals(assigneeName("a@example.com"), "a@example.com");
  for (const v of [null, undefined, "", " "]) assertEquals(assigneeName(v), "A staff member without an email");
});
