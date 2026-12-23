import { useEffect, useRef, useState } from "react";
import { supabase } from "../supabase";
import { Banner, Card, Confirm, Empty, Loading, Pill, useAsync, when } from "./SettingsKit";
import { checkIn, endLabel, endedMessage, loadProblem, mayEnd, openShown, refetchOnReturn, sortGrants, stateLabel, supportAccessError } from "../supportAccess.js";

// Settings > Security and privacy > Audit history: Zella Voice support access to this account (AA32), with "End it now"
// for owners and admins (M14, owner decision D-93). The database decides who may end it and records who did
// (zella_support_access_close); this page shows only what the server answered.
// Phone layout (D-82): each grant is its own block with its state as a word and a full width action, and the confirm
// says what ending it does, studied from UXKIN references TikTok "Turning off 2-step verification" (j_ghspZDcPJ_4S)
// and Tinder "Signing in using device verification" (j_qAU-tqYHroTF). Patterns only, nothing copied.

async function loadGrants(businessId) {
  const { data, error } = await supabase.rpc("zella_support_access_list", { p_business: businessId });
  if (error) throw Object.assign(new Error(loadProblem(error).text), { problem: loadProblem(error) });
  if (!Array.isArray(data)) throw Object.assign(new Error(loadProblem(null).text), { problem: loadProblem(null) });
  return data;
}

const AREAS = { transcripts: "Call transcripts", contact_details: "Customer contact details" };
const areaWords = (areas) => (Array.isArray(areas) && areas.length ? areas.map((a, i) => { const w = AREAS[a] ?? "Other"; return i ? w.toLowerCase() : w; }).join(", ") : "None");   // one sentence: only its first word has a capital

export default function SupportAccessPanel({ w }) {
  const state = useAsync(() => loadGrants(w.id), [w.id]);
  const [ending, setEnding] = useState(null);
  const [done, setDone] = useState("");
  const [closeRefused, setCloseRefused] = useState(false);
  const [visibility, setVisibility] = useState(() => (typeof document === "undefined" ? "visible" : document.visibilityState));
  // the role this page was opened with can be stale: a refusal from the server takes End it now away (CodeAnt on #274)
  const may = mayEnd(w.role, { listError: state.error, closeRefused });
  // the server's state stands (UX-1): when an open grant should end by itself, the page asks the server again, so it
  // never keeps saying "Open now" after the database ended it, and this device's clock never ends it early. A failed
  // refresh keeps the last rows, so the check is armed again when the error changes too (CodeAnt, PR #274)
  const { data, error, reload } = state;
  // and every minute while the page is visible even with nothing open, so access support opens meanwhile shows without
  // a reload; nothing while the tab is hidden (CodeAnt design review on #274)
  useEffect(() => {
    const wait = checkIn(data, visibility);
    if (wait === null) return undefined;
    const t = setTimeout(() => reload(), Math.min(wait, 2_147_000_000));
    return () => clearTimeout(t);
  }, [data, error, reload, visibility]);
  // access ended elsewhere (another owner, another tab, support) shows when the person comes back to the page: asked
  // again when the tab is visible again or the window gets focus, at most once every few seconds (CodeAnt on #274)
  const lastAsk = useRef(0);
  useEffect(() => {
    const back = () => {
      setVisibility(document.visibilityState);
      const now = Date.now();
      if (!refetchOnReturn(document.visibilityState, lastAsk.current, now)) return;
      lastAsk.current = now;
      reload();
    };
    document.addEventListener("visibilitychange", back);
    window.addEventListener("focus", back);
    return () => { document.removeEventListener("visibilitychange", back); window.removeEventListener("focus", back); };
  }, [reload]);
  const grants = sortGrants(state.data ?? []);
  const open = grants.filter((g) => g.state === "open");
  const ended = grants.filter((g) => g.state !== "open");
  const page = openShown(open);
  return (
    <Card title="Support access" sub="When you ask Zella Voice support for help, they may open parts of your account for 2 hours. Everything they open is recorded.">
      {done && <Banner tone="success">{done}</Banner>}
      {/* a failed refresh keeps the last rows and their actions, marked as possibly out of date (design review on #274) */}
      {state.error && state.data ? (
        <Banner tone="error">We couldn't refresh support access. This shows what we last loaded, which may be out of date. <button type="button" className="zs-link" onClick={() => { setDone(""); state.reload(); }}>Try again</button></Banner>
      ) : null}
      {state.error && !state.data ? (
        <Banner tone="error">{state.error} <button type="button" className="zs-link" onClick={() => { setDone(""); state.reload(); }}>Try again</button></Banner>
      ) : state.loading && !state.data ? <Loading /> : !grants.length ? (
        <Empty title="Zella Voice support has no access to your account.">If support opens part of your account for a ticket, it shows here and the owners get an email.</Empty>
      ) : (
        <>
          {open.length > 0 && <Banner tone="warn">{open.length === 1 ? "Zella Voice support can see part of your account right now." : `Zella Voice support can see parts of your account right now, through ${page.more ? `more than ${page.shown.length}` : open.length} open accesses.`}</Banner>}
          {open.length > 0 && (
            <ul className="zs-access-list">
              {page.shown.map((g) => (
                <li key={g.id} className="zs-access is-open">
                  <div className="zs-access-head">
                    <strong>Ticket {g.ticket}</strong>
                    <Pill tone="warning">{stateLabel(g.state)}</Pill>
                  </div>
                  <dl className="zs-facts">
                    <div><dt>What they can see</dt><dd>{areaWords(g.areas)}</dd></div>
                    <div><dt>Reason</dt><dd>{g.reason || "None"}</dd></div>
                    <div><dt>Opened</dt><dd>{when(g.opened_at)}</dd></div>
                    <div><dt>Ends by itself</dt><dd>{when(g.expires_at)}</dd></div>
                    <div><dt>Pages viewed</dt><dd>{Number(g.views ?? 0)}</dd></div>
                  </dl>
                  {may
                    ? <button type="button" className="zs-btn danger zs-access-action" aria-label={endLabel(g.ticket)} onClick={() => { setDone(""); setEnding(g); }}>End it now</button>
                    : <p className="zs-muted">Only an owner or admin can end support access.</p>}
                </li>
              ))}
            </ul>
          )}
          {page.more && <p className="zs-muted">{page.note}</p>}
          {open.length === 0 && <p className="zs-muted">Zella Voice support has no open access to your account now.</p>}
          {ended.length > 0 && (
            <details className="zs-access-earlier">
              <summary>Earlier support access ({ended.length})</summary>
              <ul className="zs-rows">
                {ended.map((g) => (
                  <li key={g.id}>
                    <div><strong>Ticket {g.ticket}</strong><small>{areaWords(g.areas)}. {g.state === "closed" ? "Ended" : "Ended by itself"} {when(g.state === "closed" ? g.closed_at : g.expires_at)}. Pages viewed: {Number(g.views ?? 0)}.</small></div>
                    <Pill>{stateLabel(g.state)}</Pill>
                  </li>
                ))}
              </ul>
            </details>
          )}
        </>
      )}
      {ending && (
        <Confirm danger title="End support access now?" confirmLabel="End it now" onClose={() => setEnding(null)}
          onConfirm={async () => {
            const { data, error } = await supabase.rpc("zella_support_access_close", { p_grant: ending.id, p_reason: null });
            if (error) {
              if (/NOT_ALLOWED/.test(`${error?.code ?? ""} ${error?.message ?? ""}`)) setCloseRefused(true);
              throw new Error(supportAccessError(error));
            }
            setDone(endedMessage(data, ending.ticket));
            state.reload();
          }}>
          <p>From now on, Zella Voice support can no longer use this access for ticket {ending.ticket}. A page they were already loading may still finish. Your ticket stays open. If support needs access again, it will show here and the owners will get an email.</p>
        </Confirm>
      )}
    </Card>
  );
}
