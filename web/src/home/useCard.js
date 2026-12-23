import { useCallback, useEffect, useRef, useState } from "react";

// One card's own read, so a card that fails never hides another. key names what is asked for (business, days): a new key
// starts from loading, never the old answer. refresh asks again for the same thing: the last answer stays on screen
// meanwhile, and is marked stale if the new read fails.
// Returns { data, status: "loading" | "ready" | "failed" | "stale", retry }.
export function useCard(load, key, refresh = 0) {
  const [state, setState] = useState({ key: null, data: null, failed: false });
  const [attempt, setAttempt] = useState(0);
  const latest = useRef(0);
  useEffect(() => {
    const mine = ++latest.current;
    setState((s) => (s.key === key ? { ...s, retrying: true } : s));
    Promise.resolve().then(load).then(
      (data) => { if (mine === latest.current) setState({ key, data, failed: false }); },
      (error) => { console.error("Home card:", error); if (mine === latest.current) setState((s) => ({ key, data: s.key === key ? s.data : null, failed: true })); },
    );
    return () => { latest.current++; };
    // load reads only what key names
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, refresh, attempt]);
  const retry = useCallback(() => setAttempt((n) => n + 1), []);
  const current = state.key === key ? state : { data: null, failed: false };
  const status = current.failed ? (current.retrying ? "loading" : current.data ? "stale" : "failed") : current.data === null ? "loading" : "ready";
  return { data: current.data, status: status === "loading" && current.data ? "ready" : status, retry };
}

// The rows or the exact count of a Supabase answer; its error is thrown, so the card shows it.
export const rowsOf = async (query) => { const { data, error } = await query; if (error) throw error; return data ?? []; };
export const countOf = async (query) => { const { count, error } = await query; if (error) throw error; return count ?? 0; };
// Every row of a list, a page at a time (the server answers at most 1,000 at once). page(from, to) builds the query.
export async function allRows(page, size = 1000, most = 20000) {
  const rows = [];
  for (let from = 0; from < most; from += size) {
    const part = await rowsOf(page(from, from + size - 1));
    rows.push(...part);
    if (part.length < size) break;
  }
  return rows;
}
