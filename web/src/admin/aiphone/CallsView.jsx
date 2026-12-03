// Calls (design 2.1 to 2.3, 2.8, 3.4): call counts for the chosen period, the call list (server paged, callers masked
// to their last 4 digits) and one call's record in a side panel. Reads zella_admin_voice_overview, zella_admin_calls
// and zella_admin_call_detail; the last 24 hours use the honest numbers of zella_aiphone_today. The daily charts,
// failures by reason, tool latency per tool, calls at once and the step by step call explainer have no server read
// yet, so each says "Not built yet" instead of a made up chart (NN-11).
import { useState } from "react";
import { can, rpc, since } from "../adminOps.jsx";
import { CALL_FILTERS, callFilterArgs, callResult, failureWords, heroTiles, periodWords } from "../aiPhone.js";
import { clock, useRead, useRegister } from "./useRead";
import { Chips, KV, NotBuilt, ReadState, Skel, St, Tile } from "./parts";

const PAGE = 25;
const PERIODS = [[1, "Last 24 hours"], [7, "Last 7 days"], [30, "Last 30 days"]];
const at = (v) => (v ? new Date(v).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }) : "Not recorded");
const secs = (s) => (s == null ? "Not recorded" : `${Math.floor(s / 60)} min ${String(s % 60).padStart(2, "0")} s`);

export default function CallsView({ ctx }) {
  const [days, setDays] = useState(7);
  const [chip, setChip] = useState("all");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [picked, setPicked] = useState(ctx.itemId ?? null);
  const overview = useRead(() => rpc("zella_admin_voice_overview", { p_from: since(days), p_to: null }), [days]);
  const digits = q.replace(/\D/g, "");
  const list = useRead(() => rpc("zella_admin_calls", { p_from: since(days), p_to: null, p_business: null, ...callFilterArgs(chip), p_outcome: null,
    p_q: digits.length >= 4 ? digits : null, p_limit: PAGE, p_offset: offset }), [days, chip, digits.length >= 4 ? digits : "", offset]);
  useRegister(ctx.register, overview.reload);
  useRegister(ctx.register, list.reload);
  const t = ctx.today.data;
  const hero = days === 1 && t ? heroTiles(t.hero, clock(t.as_of)).slice(0, 3) : null;

  return (
    <>
      <div className="ap-vhead">
        <div><h1 tabIndex={-1}>Calls</h1><p>{PERIODS.find(([d]) => d === days)[1]}. Times are in your time zone.</p></div>
        <label className="ap-inp"><span className="ap-sr">Period</span>
          <select value={days} onChange={(e) => { setDays(Number(e.target.value)); setOffset(0); }}>{PERIODS.map(([d, l]) => <option key={d} value={d}>{l}</option>)}</select></label>
      </div>
      <ReadState r={overview} what="call counts" skeleton={<div className="ap-nums">{[0, 1, 2, 3].map((i) => <Skel key={i} h={130} label="Loading a number" />)}</div>}>
        {(o) => (
          <div className="ap-nums ap-apex">
            {hero ? hero.map((h) => <Tile key={h.key} {...h} />) : (
              <>
                <Tile label={`Inbound calls, ${periodWords(days)}`} value={o.inbound.toLocaleString("en-US")} lines={[`${o.completed.toLocaleString("en-US")} completed. ${days === 1 ? "The 24 hour figures aren't available yet." : "A rate shows for the last 24 hours only."}`, `As of ${clock(o.to)}`]} />
                <Tile label={`Calls that failed, ${periodWords(days)}`} value={o.failed.toLocaleString("en-US")} lines={[`${o.missed.toLocaleString("en-US")} missed`, `As of ${clock(o.to)}`]} />
                <Tile label={`Transfers that didn't connect, ${periodWords(days)}`} value={o.transfers_failed.toLocaleString("en-US")} lines={[`As of ${clock(o.to)}`]} />
              </>
            )}
            <Tile label="In progress now" value={o.in_progress.toLocaleString("en-US")} lines={["Calls started in the last 2 hours that haven't ended"]} />
          </div>
        )}
      </ReadState>
      <div className="ap-two">
        <NotBuilt title="Answer rate, daily">Needs a daily call summary from the database, with days under 20 calls shown as gaps.</NotBuilt>
        <NotBuilt title="Failures by reason">Needs one server function that decides each call&apos;s reason, the same one the call explainer uses.</NotBuilt>
        <NotBuilt title="Daily tool response and the slowest tools">Needs a daily tool latency summary per tool against the 800 ms target.</NotBuilt>
        <NotBuilt title="Calls at once and businesses near their limit">Needs the voice provider account&apos;s limit and each business&apos;s peak.</NotBuilt>
      </div>
      <div className="ap-sect"><h3>Call list</h3><span className="ap-muted">Callers show only their last 4 digits</span></div>
      <Chips label="Show calls" items={CALL_FILTERS.map(([key, label]) => ({ key, label }))} value={chip} onChange={(k) => { setChip(k); setOffset(0); }} />
      <div className={`ap-ld ap-apex${picked ? " open" : ""}`}>
        <div className="ap-lcol">
          <label className="ap-inp"><span className="ap-sr">Last 4 digits of the caller</span>
            <input type="search" inputMode="numeric" value={q} onChange={(e) => { setQ(e.target.value); setOffset(0); }} placeholder="Last 4 digits of the caller" maxLength={20} /></label>
          <ReadState r={list} what="calls" skeleton={<>{[0, 1, 2, 3, 4].map((i) => <Skel key={i} h={64} label="Loading a call" />)}</>}>
            {(d) => d.rows.length ? (
              <>
                <ul className="ap-plain">
                  {d.rows.map((c) => {
                    const r = callResult(c);
                    return (
                      <li key={c.id}><button type="button" className="ap-lrow" aria-current={c.id === picked ? "true" : undefined} onClick={() => setPicked(c.id)}>
                        <St tone={r.tone}>{r.word}</St><span className="r">{at(c.created_at)}</span>
                        <b>{c.business_name}</b>
                        <small>{c.direction === "outbound" ? "Outbound call" : "Caller"} {c.caller ? `ending ${String(c.caller).replace(/\D/g, "").slice(-4)}` : "withheld"}.{c.failure_reason ? ` ${failureWords(c.failure_reason)}.` : ""}{c.duration_seconds ? ` ${secs(c.duration_seconds)}.` : ""}</small>
                      </button></li>
                    );
                  })}
                </ul>
                <div className="ap-lfoot">
                  <span>Showing {offset + 1} to {Math.min(offset + PAGE, d.total)} of {d.total.toLocaleString("en-US")}</span>
                  <span className="ap-acts">
                    <button type="button" className="ap-link" disabled={offset === 0} onClick={() => setOffset(offset - PAGE)}>Previous</button>
                    <button type="button" className="ap-link" disabled={offset + PAGE >= d.total} onClick={() => setOffset(offset + PAGE)}>Next</button>
                  </span>
                </div>
              </>
            ) : (
              <div className="ap-nb" data-state="empty"><b>No call reached Zella Voice</b><span className="ap-muted">{chip !== "all" || digits ? "None match these filters in this period." : "No calls in this period."}</span></div>
            )}
          </ReadState>
        </div>
        {picked ? <CallPanel key={picked} id={picked} ctx={ctx} onBack={() => setPicked(null)} /> : (
          <div className="ap-panel"><div className="ap-pbody"><p className="ap-muted">Choose a call to see what was recorded for it.</p></div></div>
        )}
      </div>
    </>
  );
}

function CallPanel({ id, ctx, onBack }) {
  const [content, setContent] = useState(false);
  const r = useRead(() => rpc("zella_admin_call_detail", { p_call_id: id, p_with_content: content }), [id, content]);
  return (
    <div className="ap-panel" aria-label="Call record">
      <ReadState r={r} what="this call" skeleton={<Skel h={360} label="Loading the call" />}>
        {(d) => {
          const c = d.call;
          const res = callResult(c);
          return (
            <>
              <div className="ap-phead">
                <button type="button" className="ap-link ap-back" onClick={onBack}>Back to calls</button>
                <span>{c.business_name}, {at(c.created_at)}, caller {c.from ? `ending ${String(c.from).replace(/\D/g, "").slice(-4)}` : "withheld"}</span>
                <p className="ap-headline">{res.word}{c.failure_reason ? `: ${failureWords(c.failure_reason)}` : ""}.</p>
              </div>
              <div className="ap-pbody">
                <KV rows={[
                  ["Result", <St key="r" tone={res.tone}>{res.word}</St>],
                  ["Direction", c.direction === "outbound" ? "Outbound" : "Inbound"],
                  ["Answered by AI", c.ai_handled ? "Yes" : "No"],
                  ["Length", secs(c.duration_seconds)],
                  ["Outcome", c.outcome ? failureWords(c.outcome) : "Not recorded"],
                  ["Transfer", c.transfer_status ? failureWords(c.transfer_status) : "None"],
                  c.escalation_reason && ["Escalation", `${failureWords(c.escalation_reason)}${c.escalation_resolved_at ? ", resolved" : ""}`],
                ]} />
                {d.tools?.length > 0 && (
                  <div className="ap-tablewrap">
                    <table className="ap-table"><thead><tr><th>Tool</th><th>Result</th><th>When</th></tr></thead>
                      <tbody>{d.tools.map((t, i) => <tr key={i}><td>{failureWords(t.tool)}</td><td><St tone={t.status === "failed" ? "red" : "ok"}>{t.status === "failed" ? "Failed" : "Answered"}</St></td><td>{at(t.at)}</td></tr>)}</tbody></table>
                  </div>
                )}
                <NotBuilt title="The call's path, step by step">Carrier, number, business, receptionist, opening rules, capacity, minutes, voice provider, tools and transfer need one server function that decides each step.</NotBuilt>
                {d.content ? (
                  <>
                    {d.content.summary && <p><b>Summary.</b> {d.content.summary}</p>}
                    {d.content.transcript ? <pre className="ap-transcript">{typeof d.content.transcript === "string" ? d.content.transcript : JSON.stringify(d.content.transcript, null, 2)}</pre> : <p className="ap-muted">No transcript was recorded.</p>}
                  </>
                ) : d.content_allowed && c.has_transcript && can(ctx.me, "telephony.manage") ? (
                  <div><button type="button" className="ap-btn ghost" onClick={() => setContent(true)}>Open transcript</button> <span className="ap-muted">Opening it is recorded in the audit log under your name.</span></div>
                ) : <p className="ap-muted">{c.has_transcript ? "The transcript needs telephony.manage." : "No transcript was recorded."}</p>}
                <p className="ap-muted">Call recording stays off for every business until legal review.</p>
                {ctx.onOpenBusiness && <button type="button" className="ap-link" onClick={() => ctx.onOpenBusiness(c.business_id)}>Open business ›</button>}
              </div>
            </>
          );
        }}
      </ReadState>
    </div>
  );
}
