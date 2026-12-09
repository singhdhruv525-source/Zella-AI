// The pop-up system (owner decision MA3, the approved mock-up of 2 Dec 2026): the pure rules behind every Popup.
// No React and no DOM here, so each rule is unit tested (web/tests/popupLogic.test.mjs).

// Side panels: narrow for details and one step forms, wide for two columns with a live preview. Dialogs: 460, or 560
// when they list changes. Below 760 px panels open full screen and dialogs rise as bottom sheets (popup.css).
export const SIZES = { narrow: 480, wide: 940, dialog: 460, dialog560: 560 };

// The context tint of the header band: the business, then the AI and phone areas, verification, money, a calm guard
// and danger. A tint is never a status: every status has its own word (UX-14).
export const TINTS = ["biz", "core", "nova", "cust", "apex", "calm", "danger"];
export const safeTint = (tint) => (TINTS.includes(tint) ? tint : "biz");

export const popupKind = (size) => (size === "dialog" || size === "dialog560" ? "dialog" : "side");

export function popupClass({ size = "narrow", tint } = {}) {
  const kind = popupKind(size);
  const sized = kind === "dialog" ? "zp-s-" + size : size === "wide" ? "zp-wide" : "zp-narrow";
  return ["zp", "zp-" + kind, sized, "zp-t-" + safeTint(tint)].join(" ");
}

// What Escape (and a tap on the scrim) does. While saving nothing happens. With unsaved input the guard opens first;
// the guard is a pop-up of its own on top, so it answers its own Escape. A dialog that must be answered has no way
// out but its buttons.
export function escapeAction({ busy = false, dirty = false, guard = false, closable = true } = {}) {
  if (busy || guard || !closable) return "ignore";
  return dirty ? "guard" : "close";
}

// The control that takes focus when a pop-up opens: one marked data-autofocus, else the safe button of a danger
// dialog, else the first field, else the first button, else the pop-up itself.
export function initialFocus({ autofocus = null, danger = false, safe = null, fields = [], buttons = [], box = null } = {}) {
  if (autofocus) return autofocus;
  if (danger && safe) return safe;
  return fields[0] ?? buttons[0] ?? box;
}

// The step tracker: finished steps say Done, the current one You are here, the rest To do.
export const stepStates = (count, current) => Array.from({ length: count }, (_, i) => (i < current ? "done" : i === current ? "now" : "todo"));
export const stepWord = (state) => ({ done: "Done", now: "You are here" }[state] ?? "To do");

// A typed confirm: nothing typed yet, on its way to the word, a match, or a mismatch. Exact unless `caseless`.
export function typedState(typed, word, { caseless = false } = {}) {
  if (!word) return "match";
  const norm = (s) => (caseless ? String(s ?? "").trim().toUpperCase() : String(s ?? "").trim());
  const t = norm(typed), w = caseless ? String(word).toUpperCase() : String(word);
  if (!t) return "empty";
  if (t === w) return "match";
  return w.startsWith(t) ? "partial" : "wrong";
}
export const wordTiles = (word) => [...String(word ?? "")];

// Open pop-ups, newest last: only the top one handles Tab and Escape, so a guard opened over a panel keeps the
// keyboard and the panel underneath never pulls focus back out of it.
export function createLayers() {
  const stack = [];
  return {
    open(me) { stack.push(me); },
    close(me) { const at = stack.indexOf(me); if (at >= 0) stack.splice(at, 1); },
    isTop(me) { return stack[stack.length - 1] === me; },
    size() { return stack.length; },
  };
}

// Unsaved input: any value that differs from where it started (only spaces counts as nothing typed).
// A drag on a phone sheet belongs to the pop-up whose box holds the pointer. A nested pop-up (a confirm over a side
// panel) is rendered in a portal, so its pointer events also bubble to the outer pop-up: only the nearest box acts.
export const dragBelongs = (target, box) => Boolean(target?.closest && box && target.closest(".zp") === box);

export function isDirty(start, now) {
  const norm = (v) => (typeof v === "string" ? v.trim() : v ?? "");
  const keys = new Set([...Object.keys(start ?? {}), ...Object.keys(now ?? {})]);
  for (const k of keys) if (norm(start?.[k]) !== norm(now?.[k])) return true;
  return false;
}

// The icon beside a label and value row (the icon rows of the mock-up), from the words of its label. The first rule
// that matches wins; anything else gets a quiet dot, never a guess that could mislead.
const FACT_ICONS = [
  [/\berror|fail|problem/i, "error"],
  [/\bstatus|state|result|outcome/i, "flag"],
  [/\bbusiness|location|store/i, "storefront"],
  [/\bcreated|updated|added|started|finished|received|sent|last|next|when|date|time|at\b|period|reviewed|decided|due|expires/i, "event"],
  [/\bphone|number|caller|call\b|calls\b|line\b/i, "call"],
  [/\bemail|mail\b|subject|sender|recipient/i, "mail"],
  [/\btext|sms|message/i, "sms"],
  [/\bprice|cost|fee|amount|charge|money|paid|billing|margin/i, "payments"],
  [/\breason|note|description|why|summary/i, "chat"],
  [/\bplan|tier|version/i, "sell"],
  [/\bperson|people|owner|admin|by\b|who|user|staff|team/i, "person"],
  [/\btrigger|workflow|step|automation|run\b|tries|attempt|queue/i, "bolt"],
  [/\bprovider|voice|receptionist|agent|ai\b/i, "graphic_eq"],
  [/\bindustry|type|kind|category|label/i, "label"],
  [/\bid\b|code|key/i, "tag"],
];
export function factIcon(label) {
  const text = typeof label === "string" ? label : "";
  return FACT_ICONS.find(([re]) => re.test(text))?.[1] ?? "radio_button_checked";
}

// Initials for an avatar: two words of a name, or of the part of an email address before the @.
export const initialsOf = (name) => String(name ?? "").replace(/@.*/, "").split(/[\s._]+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join("") || "?";

// The chip tone for a status tone used elsewhere in the admin (the AI and phone dots, the Pill tones). The word
// always travels with it.
const TAG_TONES = { red: "d", danger: "d", amb: "w", warning: "w", ok: "on", on: "on", live: "on", success: "ok", done: "ok", info: "c", now: "c" };
export const tagTone = (tone) => TAG_TONES[tone] ?? "";

// "Zella Voice" is never split across a line (BRD-1): in text a pop-up draws, the space between the two words is a
// no-break space. Anything that isn't text is left as it is.
export const keepBrand = (text) => (typeof text === "string" ? text.replace(/Zella Voice/g, "Zella Voice") : text);

// Whether a reason is still too short: a required one needs its minimum (after trimming); an optional one takes any
// length, empty included.
// The longest reason a preset allows: its own maximum, else none. The settings confirm set no maximum before the
// pop-up system and still sets none, so a long reason reaches the server whole (the server checks it again).
export const reasonMax = (reason) => reason?.max ?? undefined;
// A reason's length is counted in characters (Unicode code points), as the servers count it (PostgreSQL length(),
// REASON_LENGTH), never in UTF-16 units as HTML maxlength does (CodeAnt on #602). The field's own maxlength is only a
// bound that never cuts below the limit (two units a character); clampReason keeps exactly max characters.
const chars = (text) => [...String(text ?? "")];
export const reasonMaxUnits = (reason) => (reason?.max ? reason.max * 2 : undefined);
export function clampReason(text, reason) {
  const max = reasonMax(reason);
  const c = chars(text);
  return max && c.length > max ? c.slice(0, max).join("") : String(text ?? "");
}

export function reasonShort(text, reason) {
  if (!reason || reason.required === false) return false;
  return chars(String(text ?? "").trim()).length < (reason.min ?? 3);
}
