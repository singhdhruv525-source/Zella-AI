// A CSS media query as React state, without an effect (useSyncExternalStore), for layouts that change their markup and
// ARIA at a width (the business page's side rail). Server and first render: false.
import { useSyncExternalStore } from "react";

export function useMedia(query) {
  const now = () => (typeof window !== "undefined" && typeof window.matchMedia === "function" ? window.matchMedia(query).matches : false);
  const subscribe = (cb) => {
    if (typeof window === "undefined" || typeof window.matchMedia !== "function") return () => {};
    const m = window.matchMedia(query);
    m.addEventListener("change", cb);
    return () => m.removeEventListener("change", cb);
  };
  return useSyncExternalStore(subscribe, now, () => false);
}
