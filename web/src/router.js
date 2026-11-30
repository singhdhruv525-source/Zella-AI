import { useEffect, useState } from "react";

// Tiny address-bar router for the admin dashboard and the business app.
// The page lives in the URL, so refresh keeps it, Back and Forward work, and a
// link can open a page directly. The host must send every path to index.html
// (the reschedule, unsubscribe and /app links already rely on that).

const EVENT = "zella:navigate";
const FORWARD_EVENT = "zella:forward";
const HISTORY_POSITION = "zellaPosition";
const LEAVE_MESSAGE = "You have unsaved changes. Leave this page and lose them?";

// Forms with unsaved changes register a check; every navigation asks first.
const guards = new Set();
let shownPath = typeof window === "undefined" ? "/" : window.location.pathname + window.location.search;

// Returns the function that removes the check (call it when the form goes away).
export function addLeaveGuard(isDirty) {
  guards.add(isDirty);
  return () => guards.delete(isDirty);
}

let position;
const historyState = (index) => ({ ...window.history.state, [HISTORY_POSITION]: index });

const hasUnsaved = () => [...guards].some((g) => g());
const mayLeave = () => !hasUnsaved() || window.confirm(LEAVE_MESSAGE);

export function navigate(to, { replace = false, force = false } = {}) {
  if (to === window.location.pathname + window.location.search) return;
  if (!force && !mayLeave()) return;
  const nextPosition = (position ?? 0) + (replace ? 0 : 1);
  window.history[replace ? "replaceState" : "pushState"](historyState(nextPosition), "", to);
  position = nextPosition;
  shownPath = to;
  window.dispatchEvent(new Event(EVENT));
}

if (typeof window !== "undefined") {
  // popstate does not report direction. Number the entries created by this router.
  position = window.history.state?.[HISTORY_POSITION] ?? 0;
  window.history.replaceState(historyState(position), "");
  // Back/Forward cannot be cancelled, so put the address back if the person stays.
  window.addEventListener("popstate", (event) => {
    const next = window.location.pathname + window.location.search;
    const nextPosition = event.state?.[HISTORY_POSITION];
    if (hasUnsaved() && !window.confirm(LEAVE_MESSAGE)) {
      position = (nextPosition ?? 0) + 1;
      window.history.pushState(historyState(position), "", shownPath);
      event.stopImmediatePropagation();
      return;
    }
    const forward = position != null && nextPosition > position;
    position = nextPosition;
    shownPath = next;
    if (forward) window.dispatchEvent(new Event(FORWARD_EVENT));
  }, true);
  // Closing the tab or reloading with unsaved changes: the browser asks.
  window.addEventListener("beforeunload", (event) => {
    if (hasUnsaved()) {
      event.preventDefault();
      event.returnValue = "";
    }
  });
}

export function useForwardNavigation(onForward) {
  useEffect(() => {
    window.addEventListener(FORWARD_EVENT, onForward);
    return () => window.removeEventListener(FORWARD_EVENT, onForward);
  }, [onForward]);
}

// The current path, updated on navigate() and on Back/Forward.
export function usePath() {
  const [path, setPath] = useState(window.location.pathname);
  useEffect(() => {
    const update = () => setPath(window.location.pathname);
    window.addEventListener("popstate", update);
    window.addEventListener(EVENT, update);
    return () => {
      window.removeEventListener("popstate", update);
      window.removeEventListener(EVENT, update);
    };
  }, []);
  return path;
}

// The query can change without the pathname changing (for example, a link to a filtered list).
export function useSearch() {
  const [search, setSearch] = useState(window.location.search);
  useEffect(() => {
    const update = () => setSearch(window.location.search);
    window.addEventListener("popstate", update);
    window.addEventListener(EVENT, update);
    return () => {
      window.removeEventListener("popstate", update);
      window.removeEventListener(EVENT, update);
    };
  }, []);
  return search;
}

// "/app/settings/team/" -> ["app", "settings", "team"]. A badly encoded part (like "%" or "%E0%A4%A") is kept as
// typed instead of throwing, so the address simply matches no page and shows "Page not found".
const safeDecode = (part) => { try { return decodeURIComponent(part); } catch { return part; } };
export const segments = (path) => String(path ?? "").split("/").filter(Boolean).map(safeDecode);
