import { useEffect, useState, useSyncExternalStore } from "react";

// Tiny address-bar router for the admin dashboard and the business app.
// The page lives in the URL, so refresh keeps it, Back and Forward work, and a
// link can open a page directly. The host must send every path to index.html
// (the reschedule, unsubscribe and /app links already rely on that).

const EVENT = "zella:navigate";
const LEAVE_MESSAGE = "You have unsaved changes. Leave this page and lose them?";

// Forms with unsaved changes register a check; every navigation asks first.
const guards = new Set();
let shownPath = typeof window === "undefined" ? "/" : window.location.pathname + window.location.search;

// Returns the function that removes the check (call it when the form goes away).
export function addLeaveGuard(isDirty) {
  guards.add(isDirty);
  return () => guards.delete(isDirty);
}

const hasUnsaved = () => [...guards].some((g) => g());
const mayLeave = () => !hasUnsaved() || window.confirm(LEAVE_MESSAGE);
// the same question for a change of view that isn't a navigation (a business page tab without an address): true to go on
export const confirmLeave = () => mayLeave();

// true when the page is at `to` afterwards, false when the person chose to stay (a tab row keeps focus then)
export function navigate(to, { replace = false, force = false } = {}) {
  if (to === window.location.pathname + window.location.search) return true;
  if (!force && !mayLeave()) return false;
  window.history[replace ? "replaceState" : "pushState"](null, "", to);
  shownPath = to;
  window.dispatchEvent(new Event(EVENT));
  return true;
}

if (typeof window !== "undefined") {
  // Back/Forward cannot be cancelled, so put the address back if the person stays.
  window.addEventListener("popstate", (event) => {
    const next = window.location.pathname + window.location.search;
    if (hasUnsaved() && !window.confirm(LEAVE_MESSAGE)) {
      window.history.pushState(null, "", shownPath);
      event.stopImmediatePropagation();
      return;
    }
    shownPath = next;
  }, true);
  // Closing the tab or reloading with unsaved changes: the browser asks.
  window.addEventListener("beforeunload", (event) => {
    if (hasUnsaved()) {
      event.preventDefault();
      event.returnValue = "";
    }
  });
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

// The current path and query together, for a page that keeps what it shows in the query (an open call: ?call=). usePath
// above stays the path alone.
const onPlace = (fn) => { window.addEventListener("popstate", fn); window.addEventListener(EVENT, fn); return () => { window.removeEventListener("popstate", fn); window.removeEventListener(EVENT, fn); }; };
export function usePlace() {
  const place = useSyncExternalStore(onPlace, () => window.location.pathname + window.location.search, () => "/");
  const at = place.indexOf("?");
  return at < 0 ? { path: place, search: "" } : { path: place.slice(0, at), search: place.slice(at) };
}

// "/app/settings/team/" -> ["app", "settings", "team"]. A badly encoded part (like "%" or "%E0%A4%A") is kept as
// typed instead of throwing, so the address simply matches no page and shows "Page not found".
const safeDecode = (part) => { try { return decodeURIComponent(part); } catch { return part; } };
export const segments = (path) => String(path ?? "").split("/").filter(Boolean).map(safeDecode);
