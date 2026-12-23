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

// The tab to show when the address's tab changes (CodeAnt 5005962440 on #931), or null when it didn't. The bare route
// comes as null or undefined (the dashboard turns null into undefined); both mean Live chat, never "keep the old tab".
export const routeTabChange = (prev, sub) => ((prev ?? null) === (sub ?? null) ? null : helpTabOf(sub ?? null));

// The address of one chat on Live chat, or of Live chat's list (an id that isn't a chat's opens the list).
export const chatPath = (id) => (id && UUID_RE.test(id) ? `/help-assistant/chat/${id}` : "/help-assistant/chat");

// Which chat Live chat opens, from the address only (CodeAnt on #931): /help-assistant/chat/<id> that chat,
// /help-assistant/chat the list, any other tab nothing. The waiting toast goes to these addresses, so an old choice of
// the toast can never open again over a later address.
export function openChatOf(sub, itemId) {
  if (sub !== "chat") return null;
  return itemId && UUID_RE.test(itemId) ? { id: itemId, key: itemId } : { list: true, key: "list" };
}

// The Help assistant address for an old Support Live chat link, or null when the link stays on Support (tickets).
export function supportChatRedirect(pathname, search = "") {
  const parts = String(pathname || "").split("/").filter(Boolean);
  if (parts[0] !== "support") return null;
  const params = new URLSearchParams(search || "");
  const to = chatPath;
  if (parts[1] === "chat" || parts[1] === "live-chat") return to(parts[2]);
  if (parts.length === 1) {
    const tab = params.get("tab");
    if (params.get("chat")) return to(params.get("chat"));
    if (tab === "chat" || tab === "live-chat") return to(null);
  }
  return null;
}
