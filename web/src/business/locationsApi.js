// The Locations screens' only way to the server: the database functions of sql/zella_locations.sql,
// zella_location_lifecycle.sql, zella_location_go_live.sql and zella_location_pilot.sql, called as the signed in admin.
// Each one authorizes the caller first (businesses.view to read, businesses.manage and a reason to change, a two step
// sign in) and decides everything (NN-6, ARC-2). A refusal is thrown with its stable code (DB-12); the screens put it
// into words with errorWords (locations.js).
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase } from "../supabase";
import { collectPages, historyArgs, itemsOrNull, readChecked } from "./locations.js";

export async function locRpc(name, args = {}) {
  let res;
  try { res = await supabase.rpc(name, args); } catch { throw Object.assign(new Error("network"), { code: "network" }); }
  if (res.error) {
    const msg = String(res.error.message ?? "");
    const code = /^[A-Z][A-Z0-9_]{2,}$/.test(msg.trim()) ? msg.trim() : res.error.code === "PGRST202" ? "PGRST202" : /fetch|network/i.test(msg) ? "network" : msg;
    throw Object.assign(new Error(code), { code, detail: res.error.details ?? "" });
  }
  return res.data;
}

export const api = {
  allowance: (b) => locRpc("zella_location_allowance", { p_business: b }),
  // every page (the server returns at most 100 a call); a missing answer is a failed read (collectPages, locations.js)
  list: (b) => collectPages((limit, offset) => locRpc("zella_locations_list", { p_business: b, p_limit: limit, p_offset: offset })),
  settings: (l) => locRpc("zella_location_settings", { p_location: l }),
  goLive: (l) => locRpc("zella_location_go_live_state", { p_location: l }),
  holds: (b) => locRpc("zella_location_number_holds", { p_business: b }),
  requests: (b) => locRpc("zella_location_requests", { p_business: b }),
  members: (b) => locRpc("zella_member_locations", { p_business: b }),
  pilot: () => locRpc("zella_location_pilot_state"),
  add: (b, name, tz, address, copyFrom, reason) => locRpc("zella_location_add", { p_business: b, p_name: name, p_time_zone: tz, p_address: address, p_copy_from: copyFrom, p_reason: reason }),
  rename: (l, name, reason) => locRpc("zella_location_rename", { p_location: l, p_name: name, p_reason: reason }),
  pause: (l, until, reason) => locRpc("zella_location_pause", { p_location: l, p_until: until, p_reason: reason }),
  resume: (l, reason) => locRpc("zella_location_resume", { p_location: l, p_reason: reason }),
  makeMain: (l, reason) => locRpc("zella_location_make_main", { p_location: l, p_reason: reason }),
  close: (l, typed, reason) => locRpc("zella_location_close", { p_location: l, p_confirm_name: typed, p_reason: reason }),
  setSetting: (l, key, value, reason) => locRpc("zella_location_setting_set", { p_location: l, p_key: key, p_value: value, p_reason: reason }),
  resetSetting: (l, key, reason) => locRpc("zella_location_setting_reset", { p_location: l, p_key: key, p_reason: reason }),
  memberSet: (m, ids, reason) => locRpc("zella_member_locations_set", { p_member: m, p_locations: ids, p_reason: reason }),
  testCall: (l, reason) => locRpc("zella_location_test_call_request", { p_location: l, p_reason: reason }),
  goLiveNow: (l, reason) => locRpc("zella_location_go_live", { p_location: l, p_reason: reason }),
  cancelRequest: (r, reason) => locRpc("zella_location_request_cancel", { p_request: r, p_reason: reason }),
  decideNumber: (h, choice, target, reason) => locRpc("zella_location_number_decide", { p_hold: h, p_choice: choice, p_target: target, p_reason: reason }),
  card: (l) => locRpc("zella_location_card", { p_location: l }),
  cards: (b) => locRpc("zella_location_cards", { p_business: b, p_limit: 50, p_offset: 0 }),
  // cursor: { before, beforeId } from historyCursor (locations.js), or null for the newest page
  history: (l, cursor) => locRpc("zella_location_history", historyArgs(l, cursor)),
  staffSet: (s, ids, reason) => locRpc("zella_staff_locations_set", { p_staff: s, p_locations: ids, p_reason: reason }),
  closePreview: (l, target) => locRpc("zella_location_close_preview", { p_location: l, p_target: target }),
  // clashes: the ids of the clashes the preview showed, sent when cancelling them (the server cancels none if they changed)
  closeMove: (l, target, cancelClashes, reason, clashes) => locRpc("zella_location_close_move", { p_location: l, p_target: target, p_cancel_clashes: cancelClashes, p_reason: reason, p_clashes: clashes }),
  addWithNumber: (b, name, tz, address, copyFrom, mode, forward, reason) => locRpc("zella_location_add_with_number", { p_business: b, p_name: name, p_time_zone: tz, p_address: address, p_copy_from: copyFrom, p_number_mode: mode, p_forward_number: forward, p_reason: reason }),
  numberChoose: (l, mode, forward, reason) => locRpc("zella_location_number_choose", { p_location: l, p_mode: mode, p_forward_number: forward, p_reason: reason }),
  numberOrder: (l, number, reason, key) => locRpc("zella_location_number_order", { p_location: l, p_number: number, p_reason: reason, p_key: key }),
};

// The business's allowance and locations, read together. A reload that fails keeps what was shown with a "stale" note
// (UX-1): status is loading, ready, error (nothing to show) or stale (last data plus the time it failed). reload()
// settles to true only when the list and the paid location requests were both read (readChecked), else false, so a caller
// can say whether the list was checked.
export function useLocations(businessId) {
  const [s, setS] = useState({ status: "loading", allowance: null, list: null, holds: null, requests: null, at: null, failedAt: null, error: "" });
  const live = useRef(true);
  // set again on every mount: StrictMode mounts, unmounts and mounts once more in development
  useEffect(() => { live.current = true; return () => { live.current = false; }; }, []);
  // each load has a generation; only the newest may publish, so an older load that finishes late never replaces it
  const gen = useRef(0);
  const load = useCallback(async () => {
    const mine = ++gen.current;
    const current = () => live.current && mine === gen.current;
    try {
      const [allowance, list] = await Promise.all([api.allowance(businessId), api.list(businessId)]);
      // a missing allowance is a failed read, never "ready" with nothing in it (UX-1)
      if (!allowance || typeof allowance !== "object") throw Object.assign(new Error("BAD_RESPONSE"), { code: "BAD_RESPONSE" });
      // holds and requests are owner and admin reads; a refusal leaves them unread (null), never empty
      // an answer without an items list counts as unread too (itemsOrNull, PR #184)
      const [holds, requests] = (await Promise.all([api.holds(businessId).catch(() => null), api.requests(businessId).catch(() => null)])).map(itemsOrNull);
      if (current()) setS({ status: "ready", allowance, list, holds, requests, at: Date.now(), failedAt: null, error: "" });
      return readChecked({ list, requests });   // false when the requests read failed: a paid add can't be checked
    } catch (e) {
      if (current()) setS((x) => (x.list ? { ...x, status: "stale", failedAt: Date.now(), error: e.code } : { ...x, status: "error", error: e.code }));
      return false;
    }
  }, [businessId]);
  useEffect(() => { const t = setTimeout(load, 0); return () => clearTimeout(t); }, [load]);
  // Add location's gate after an unknown outcome (addGate), kept with the page's read so closing and opening the panel
  // again keeps it until the list has been checked
  const [addCheck, setAddCheck] = useState(null);
  return { ...s, reload: load, addCheck, setAddCheck };
}

// Per location reads for the cards and the detail: go-live state and settings, each with its own failure (a card whose
// read failed says so; the others still show).
export function useLocationReads(ids, tick = 0) {
  const [reads, setReads] = useState({});
  const key = (ids ?? []).join(",");
  useEffect(() => {
    let on = true;
    (ids ?? []).forEach((id) => {
      Promise.allSettled([api.goLive(id), api.settings(id), api.card(id)]).then(([g, st, c]) => {
        if (!on) return;
        setReads((r) => ({ ...r, [id]: { at: tick,
          goLive: g.status === "fulfilled" ? g.value : null, goLiveError: g.status === "rejected" ? g.reason?.code || "error" : "",
          settings: st.status === "fulfilled" ? st.value : null, settingsError: st.status === "rejected" ? st.reason?.code || "error" : "",
          card: c.status === "fulfilled" ? c.value : null, cardError: c.status === "rejected" ? c.reason?.code || "error" : "" } }));
      });
    });
    return () => { on = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, tick]);
  // only answers to this refresh: after Refresh a location reads as loading, never its last answer as current (UX-1)
  return useMemo(() => Object.fromEntries(Object.entries(reads).filter(([, r]) => r.at === tick)), [reads, tick]);
}

// The Locations pilot (LO14): only the pilot business can have more than one location, so the Businesses desk and the
// platform Overview read its list. Not on this server, not allowed or switched off: pilot is null (nothing shown).
// When the pilot state itself can't be read on the first load, unknown is true (shown as not available with Try again,
// never as no pilot); a successful answer that there is no pilot is the only one that hides Locations.
// When the pilot exists but its list can't be read, error is set (UX-1): list stays null on a first failure (shown as
// not available, never as no locations) or keeps the last good list on a failed refresh (shown as possibly out of
// date). reload reads both again and settles when done.
export function usePilotLocations() {
  const [s, setS] = useState(null);
  // true while a read runs (the first one starts on mount); only the newest read clears it
  const [loading, setLoading] = useState(true);
  const gen = useRef(0);
  const live = useRef(true);
  useEffect(() => { live.current = true; return () => { live.current = false; }; }, []);
  const reload = useCallback(async () => {
    const mine = ++gen.current;
    const current = () => live.current && mine === gen.current;
    setLoading(true);
    try {
      let p;
      // a pilot that can't be read at all is unknown: nothing shown at first, the last list marked out of date after
      try { p = await api.pilot(); } catch (e) { if (current()) setS((x) => (x?.pilot ? { ...x, error: e?.code || "error" } : { pilot: null, list: null, error: e?.code || "error", unknown: true })); return; }
      // switched off: nothing shown, the named pilot business included (owner, 13 Dec 2026)
      if (!p?.business_id || p.switch_on === false) { if (current()) setS(null); return; }
      try {
        const list = await api.list(p.business_id);
        if (current()) setS({ pilot: p, list, error: "", at: Date.now() });
      } catch (e) {
        if (current()) setS((x) => (x?.pilot?.business_id === p.business_id ? { ...x, pilot: p, error: e?.code || "error" } : { pilot: p, list: null, error: e?.code || "error" }));
      }
    } finally { if (current()) setLoading(false); }
  }, []);
  useEffect(() => { const t = setTimeout(reload, 0); return () => clearTimeout(t); }, [reload]);
  return { pilot: s?.pilot ?? null, list: s?.list ?? null, error: s?.error ?? "", unknown: s?.unknown === true, at: s?.at, loading, reload };
}
