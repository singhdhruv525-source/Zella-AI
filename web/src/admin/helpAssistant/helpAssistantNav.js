// The Help assistant page's own address (owner, 21 Dec 2026: "bot should get own page below support"; D-349).
//   /help-assistant[/<tab>]          chat (Live chat, the first tab), knowledge, behavior or test
//   /help-assistant/chat/<chat id>   one chat open on Live chat
// Live chat moved here from Support, so the old Support chat addresses open it. Pure: tested in
// web/tests/helpAssistantOwnPage.test.mjs.
import { TABS } from "./helpAssistant.js";

const KEYS = TABS.map(([k]) => k);
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// The tab a /help-assistant/<sub> address opens; anything unknown opens Live chat.
export const helpTabOf = (sub) => (KEYS.includes(sub) ? sub : "chat");

// The Help assistant address for an old Support Live chat link, or null when the link stays on Support (tickets).
export function supportChatRedirect(pathname, search = "") {
  const parts = String(pathname || "").split("/").filter(Boolean);
  if (parts[0] !== "support") return null;
  const params = new URLSearchParams(search || "");
  const to = (id) => (id && UUID_RE.test(id) ? `/help-assistant/chat/${id}` : "/help-assistant/chat");
  if (parts[1] === "chat" || parts[1] === "live-chat") return to(parts[2]);
  if (parts.length === 1) {
    const tab = params.get("tab");
    if (params.get("chat")) return to(params.get("chat"));
    if (tab === "chat" || tab === "live-chat") return to(null);
  }
  return null;
}
