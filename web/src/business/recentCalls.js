// The Overview's Recent calls card on a live business's page: the newest calls from the same read as the Calls tab
// (zella_admin_calls, which masks callers in the database), shown as time, what happened and length only. A caller's
// number, masked or not, never reaches this card. Pure: web/tests/businessPageKit.test.mjs.
import { humanize } from "../copy/labels.js";
import { formatDateTime } from "../ownerFormat.js";
import { formatDuration } from "../lib/format.js";

export const RECENT_CALLS = 5;
const CALL_DAYS = 365;   // the Calls tab's window (CallsTab.jsx)

// the Calls tab's arguments, first page, five rows
export function recentCallsArgs(businessId, now = new Date()) {
  return {
    p_from: new Date(now.getTime() - CALL_DAYS * 864e5).toISOString(), p_to: null, p_business: businessId, p_direction: null,
    p_status: null, p_outcome: null, p_failed_only: false, p_q: null, p_limit: RECENT_CALLS, p_offset: 0,
  };
}

// only the three facts the card shows (and the time for <time dateTime>); everything else in the row is dropped here
export function recentCallRows(rows) {
  return (Array.isArray(rows) ? rows : []).slice(0, RECENT_CALLS).map((r) => {
    const at = r?.started_at ?? r?.created_at ?? null;
    return {
      id: String(r?.id ?? at),
      when: at ? formatDateTime(at) : "Not recorded",
      whenIso: at ? new Date(at).toISOString() : null,
      what: r?.outcome ? humanize(r.outcome) : r?.status ? humanize(r.status) : "Not recorded",
      length: formatDuration(r?.duration_seconds) || "Not recorded",
    };
  });
}

// the card's state from the read (useLoad): an answer without a rows list is a failed read, never "no calls" (UX-1)
export function recentCallsState(read) {
  if (read?.loading) return "loading";
  if (read?.error || !Array.isArray(read?.data?.rows)) return "error";
  return read.data.rows.length ? "ready" : "empty";
}
