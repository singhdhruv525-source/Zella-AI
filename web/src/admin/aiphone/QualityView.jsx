// Quality (design 2.9, 3.5; owner decisions AP9, AP12, AA5, AA9): the weekly call samples, emergencies acknowledged
// within 15 minutes, knowledge gaps across businesses as counts only, and abuse signals. Reads call_samples_summary
// (the owner and the partner), call_samples (calls.content), emergencies_list and knowledge_gaps_overview. Samples are
// masked; opening one asks for a reason and is audited; regulated industries are never sampled (the database).
import { useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import AiTesting from "../../AiTesting";
import { VERDICTS, emergencyAck, emergencyCounts, gapBars, sampleTile } from "../aiPhone.js";
import { useRead, useRegister } from "./useRead";
import { NotBuilt, ReadState, Skel, St, Tile } from "./parts";
import { GuardConfirm } from "../../ui/ConfirmPopup";
import { viewerZone } from "../../lib/time";
import { K } from "./kit.js";

const at = (v) => (v ? new Date(v).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }) : "Not recorded");

export default function QualityView({ ctx }) {
  const approver = Boolean(ctx.viewer);
  const summary = useRead(() => (approver ? callOwnerFunction("call_samples_summary") : callOwnerFunction("call_samples", { limit: 50 })), [approver]);
  const emergencies = useRead(() => callOwnerFunction("emergencies_list", { days: 7 }), []);
  const gaps = useRead(() => callOwnerFunction("knowledge_gaps_overview"), []);
  useRegister(ctx.register, summary.reload);
  useRegister(ctx.register, emergencies.reload);
  useRegister(ctx.register, gaps.reload);
  const s = summary.data ? sampleTile(summary.data) : null;
  const sGrey = { loading: "Loading", refused: "Not for your role", not_installed: "Not available yet" }[summary.status] ?? "Not available";
  const e = emergencies.data ? emergencyCounts(emergencies.data) : null;
  return (
    <>
      <div className={K.vhead}><div><h2 tabIndex={-1}>Quality</h2><p>Call samples, emergencies, knowledge gaps and abuse, this week.</p></div></div>
      <div className={K.nums}>
        <Tile label="Samples reviewed this week" value={s?.value ?? null} grey={sGrey} lines={s?.line ? [s.line] : []} />
        {e ? <Tile label="Emergencies this week" value={e.value} lines={[e.line]} warn={false} need={e.need} />
          : <Tile label="Emergencies this week" value={null} grey={emergencies.status === "loading" ? "Loading" : "Not available"} />}
        {gaps.data ? <Tile label="Knowledge gaps open" value={Number(gaps.data.open_gaps).toLocaleString("en-US")} lines={[`Across ${(gaps.data.by_industry ?? []).length} industries`]} />
          : <Tile label="Knowledge gaps open" value={null} grey={gaps.status === "loading" ? "Loading" : "Not available"} />}
        <Tile label="Abuse signals" value={null} grey="Not built yet" lines={["Prompt injection flags, spam blocked, transfer failures and calls out to one number need a daily summary."]} />
      </div>
      <p className={K.note}><b>Samples are masked.</b> Names and numbers are hidden. Opening a full transcript asks for a reason and is recorded under your name. Regulated industries are never sampled.
        {approver ? " Admins with the content permission review; you see this summary and every wrong fact." : ""}</p>
      {approver ? <WrongFacts r={summary} /> : <Samples r={summary} ctx={ctx} />}
      <div className={K.card}>
        <h3>Emergencies, acknowledged within 15 min</h3>
        <ReadState r={emergencies} what="emergencies">
          {(d) => d.calls?.length ? (
            <div className={K.tablewrap}>
              <table className={K.table}>
                <thead><tr><th>Business</th><th>When</th><th>Alerted again</th><th>Acknowledged</th><th aria-label="Open" /></tr></thead>
                <tbody>{d.calls.map((c) => { const a = emergencyAck(c); return (
                  <tr key={c.call_id}><td>{c.business_name}</td><td>{at(c.escalated_at)}</td><td>{c.times_alerted ? `${c.times_alerted} ${c.times_alerted === 1 ? "time" : "times"}` : "No"}</td>
                    <td><St tone={a.tone}>{a.word}</St></td><td><button type="button" className={K.link} onClick={() => ctx.go("calls", { id: c.call_id })}>Open call</button></td></tr>); })}</tbody>
              </table>
            </div>
          ) : <p className={K.muted} data-state="empty">No emergency calls in the last {d.days} days.</p>}
        </ReadState>
      </div>
      <div className={K.two}>
        <div className={K.card}>
          <h3>Knowledge gaps by industry</h3>
          <p className={K.muted}>Counts only. The questions themselves show only inside each business.</p>
          <ReadState r={gaps} what="knowledge gaps">
            {(g) => gapBars(g.by_industry).length ? (
              <div className={K.bars}>{gapBars(g.by_industry).slice(0, 10).map((b) => (
                <div key={b.label} className={K.brow}><span>{b.label}</span><span className="trk" aria-hidden="true"><i style={{ width: `${Math.round(b.share * 100)}%` }} /></span><span className="v">{b.text}</span></div>
              ))}</div>
            ) : <p className={K.muted} data-state="empty">No open knowledge gaps.</p>}
          </ReadState>
        </div>
        <div className={K.card}>
          <h3>Most gaps, by business</h3>
          <ReadState r={gaps} what="knowledge gaps">
            {(g) => (g.top_businesses ?? []).length ? (
              <div className={K.tablewrap}>
                <table className={K.table}><thead><tr><th>Business</th><th>Industry</th><th className={K.num}>Open</th><th aria-label="Open" /></tr></thead>
                  <tbody>{g.top_businesses.slice(0, 10).map((b) => <tr key={b.business_id}><td>{b.business_name}</td><td>{b.industry ?? "No industry"}</td><td className={K.num}>{b.open_gaps}</td>
                    <td>{ctx.onOpenBusiness && <button type="button" className={K.link} onClick={() => ctx.onOpenBusiness(b.business_id)}>Open</button>}</td></tr>)}</tbody></table>
              </div>
            ) : <p className={K.muted} data-state="empty">No business has open knowledge gaps.</p>}
          </ReadState>
        </div>
      </div>
      <div className={K.card}>
        <h3>Knowledge tests</h3>
        <p className={K.muted}>Each business&apos;s own test questions checked against its knowledge. No call is placed and nothing is sent.</p>
        <AiTesting me={ctx.me} onOpenBusiness={ctx.onOpenBusiness} />
      </div>
      <NotBuilt title="Abuse signals, last 14 days">Prompt injection flags, spam calls blocked, transfer failures and calls out to one number need a daily summary from the database.</NotBuilt>
    </>
  );
}

function WrongFacts({ r }) {
  return (
    <div className={K.card}>
      <h3>Wrong facts this week</h3>
      <ReadState r={r} what="the samples summary" skeleton={<Skel h={80} />}>
        {(d) => (d.wrong_facts ?? []).length ? (
          <div className={K.tablewrap}><table className={K.table}><thead><tr><th>Business</th><th>Note</th><th>Reviewed by</th><th>When</th></tr></thead>
            <tbody>{d.wrong_facts.map((w) => <tr key={w.id}><td>{w.business_name}</td><td>{w.note}</td><td>{w.reviewed_by_email ?? "A former admin"}</td><td>{at(w.reviewed_at)}</td></tr>)}</tbody></table></div>
        ) : <p className={K.muted} data-state="empty">No wrong facts found this week.</p>}
      </ReadState>
    </div>
  );
}

function Samples({ r, ctx }) {
  const [dialog, setDialog] = useState(null);
  const [opened, setOpened] = useState({});
  return (
    <div className={K.card}>
      <h3>Samples to review</h3>
      <ReadState r={r} what="call samples" skeleton={<Skel h={160} />}>
        {(d) => (d.samples ?? []).length ? (
          <div role="list">{d.samples.map((s) => (
            <div key={s.id} className={K.srow} role="listitem">
              <span><b>{s.business_name}</b><small>{s.industry ?? "No industry"}, {at(s.at)}</small></span>
              <St tone={s.status === "reviewed" ? "ok" : "amb"}>{s.status === "reviewed" ? VERDICTS.find(([k]) => k === s.verdict)?.[1] ?? "Reviewed" : "Waiting"}</St>
              <span>{opened[s.id] ? <pre className={K.transcript}>{opened[s.id]}</pre> : <button type="button" className={K.link} onClick={() => setDialog({ kind: "open", s })}>Open transcript</button>}</span>
              <span className={K.acts}>{s.status !== "reviewed" && VERDICTS.map(([k, l]) => <button key={k} type="button" className={K.ghost} onClick={() => setDialog({ kind: "verdict", s, verdict: k, label: l })}>{l}</button>)}</span>
            </div>
          ))}</div>
        ) : <p className={K.muted} data-state="empty">No samples this week yet. They are drawn every Monday once the weekly job is on.</p>}
      </ReadState>
      {dialog?.kind === "open" && (
        <GuardConfirm tint="cust" icon="visibility" title={`Open the transcript for ${dialog.s.business_name}`}
          what={[["masks", "Names and numbers stay masked"], ["receipt_long", "Your reason is recorded in the audit log under your name"]]} confirmLabel="Open" onClose={() => setDialog(null)}
          onConfirm={async ({ reason }) => {
            const t = await callOwnerFunction("call_sample_open", { id: dialog.s.id, reason });
            setOpened((o) => ({ ...o, [dialog.s.id]: typeof t?.transcript === "string" ? t.transcript : "No transcript was recorded." }));
          }}>
        </GuardConfirm>
      )}
      {dialog?.kind === "verdict" && (
        <GuardConfirm tint="cust" icon="rule" title={`Mark as ${dialog.label.toLowerCase()}`}
          what={[dialog.verdict === "wrong_fact" ? ["notification_important", "A wrong fact alerts the two Zella Voice owners"] : ["summarize", "The verdict is kept for the weekly summary"]]} reasonRequired={dialog.verdict === "wrong_fact" || dialog.verdict === "other"}
          reasonLabel="Note: what was wrong (names and numbers are masked)" confirmLabel="Save the verdict" onClose={() => setDialog(null)}
          onConfirm={async ({ reason }) => {
            await callOwnerFunction("call_sample_verdict", { id: dialog.s.id, verdict: dialog.verdict, note: reason });
            ctx.say(dialog.verdict === "wrong_fact" ? "Saved. The two Zella Voice owners are alerted to the wrong fact." : "Saved.");
            r.reload();
          }}>
        </GuardConfirm>
      )}
    </div>
  );
}
