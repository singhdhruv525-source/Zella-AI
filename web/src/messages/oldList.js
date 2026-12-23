// The Messages list while the database doesn't have zella_messages_page yet (sql/zella_crm_messages.sql): the conversations
// themselves, by the member's own row security, newest first, a page at a time. No search, days, unread or counts.
import { messagesWaiting } from "../home/homeReads.js";

export const notThereYet = (code) => code === "PGRST202" || code === "42883";
const MAIN = ["sms", "email"];
export async function readOldList(client, { business, channel, show }, limit, after) {
  const from = after?.n ?? 0;
  const base = () => client.from("conversations").select("*").eq("business_id", business).neq("channel", "call");
  const social = (query) => query.not("channel", "in", `(${[...MAIN, "call"].join(",")})`);
  let query = show === "human" ? messagesWaiting(client.from("conversations").select("*"), business) : base();
  if (MAIN.includes(channel)) query = query.eq("channel", channel); else if (channel === "social") query = social(query);
  const [rows, any] = await Promise.all([
    query.order("last_message_at", { ascending: false, nullsFirst: false }).order("id", { ascending: false }).range(from, from + limit),
    social(client.from("conversations").select("id").eq("business_id", business)).limit(1),
  ]);
  if (rows.error) return { data: null, error: rows.error };
  return { data: { rows: rows.data.slice(0, limit).map((row) => ({ at: row.last_message_at ?? row.created_at, id: row.id, row })), next: rows.data.length > limit ? { n: from + limit } : null, has_social: Boolean(any.data?.length) }, error: null };
}
