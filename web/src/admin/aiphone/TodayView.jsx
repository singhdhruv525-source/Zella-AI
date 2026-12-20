// Today: what needs you now (design 1.2). Reads zella_aiphone_today (waiting items with who may decide, the four hero
// numbers with honest minimums, needs attention, the switch strip) and zella_admin_voice_overview for provider health
// (the outage banner). Find a call asks zella_aiphone_call_search, which needs a reason and writes the audit row (AA5).
import { navigate } from "../../router";
import { useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { rpc, since } from "../adminOps.jsx";
import { ORDER_STATUS } from "../numberOrders.js";
import { attentionRow, callResult, failureWords, heroTiles, waitingCard } from "../aiPhone.js";
import { clock, useRead, useRegister } from "./useRead";
import { ReadState, Skel, St, Tile } from "./parts";
import { GuardConfirm } from "../../ui/ConfirmPopup";
import { addDays, viewerZone, zoneDay, zoneMidnight } from "../../lib/time";
import { callerWord } from "../../lib/callerNumber.js";
import { K, PROVIDER_NAME, providerWord } from "./kit.js";

const DAY = 86400000;
const WINDOWS = [["today", "Today"], ["yesterday", "Yesterday"], ["week", "Last 7 days"]];

export default function TodayView({ ctx }) {
  const { today, viewer, go, say } = ctx;
  const health = useRead(() => rpc("zella_admin_voice_overview", { p_from: since(1), p_to: null }), []);
  useRegister(ctx.register, health.reload);
  return (
    <>
      <div className={K.vhead}><div><h2 tabIndex={-1}>Today</h2><p>What needs you now.</p></div></div>
      <Outage health={health} go={go} />
      <ReadState r={today} what="today's summary" skeleton={<TodaySkeleton />}>
        {(t) => (
          <>
            <Waiting items={t.waiting?.items ?? []} total={t.waiting?.total ?? 0} viewer={viewer} ctx={ctx} />
            <div className={K.nums}>
              {heroTiles(t.hero, clock(t.as_of)).map((h) => (
                <Tile key={h.key} {...h} onOpen={() => go(h.view)} openLabel={`Open ${h.view}`} />
              ))}
            </div>
            <Attention attention={t.attention} go={go} health={health} asOf={clock(t.as_of)} now={Date.parse(t.as_of) || 0} empty={!(t.waiting?.items ?? []).length} />
            <div className={K.two}>
              <ProvidersCard health={health} />
              <FindCall go={go} say={say} />
            </div>
            <div className={K.done}>
              <span><b>Switches</b> {t.switches ? `${t.switches.listed} switches: ${t.switches.on} on, ${t.switches.listed - t.switches.on} off. ${t.switches.requests_waiting} ${t.switches.requests_waiting === 1 ? "request" : "requests"} waiting${t.switches.stop_asks_open ? `, ${t.switches.stop_asks_open} ${t.switches.stop_asks_open === 1 ? "ask" : "asks"} to stop` : ""}.` : "Not available."}</span>
              <button type="button" className={K.link} onClick={() => go("switches")}>Open switches</button>
            </div>
          </>
        )}
      </ReadState>
    </>
  );
}

function TodaySkeleton() {
  return (
    <>
      <Skel h={130} label="Loading what waits for you" />
      <div className={K.nums}>{[0, 1, 2, 3].map((i) => <Skel key={i} h={150} label="Loading a number" />)}</div>
      <Skel h={320} label="Loading needs attention" />
    </>
  );
}

// Only during an outage: a provider whose check is failing, in words (design 1.2 item 1). Unknown is never red.
function Outage({ health, go }) {
  const o = health.data;
  if (health.status === "failed" || health.status === "refused" || health.status === "not_installed") {
    return (
      <div className={K.stale} role="status" data-state="health-unknown">
        <span>Provider health couldn&apos;t be read, so an outage wouldn&apos;t show here. {health.error}</span>
        <button type="button" className={K.ghost} onClick={health.reload}>Try again</button>
      </div>
    );
  }
  if (health.status === "stale") {
    return (
      <div className={K.stale} role="status" data-state="stale">
        <span>The latest provider health check failed to load. Showing what loaded at {clock(health.okAt)}; it may be out of date.</span>
        <button type="button" className={K.ghost} onClick={health.reload}>Try again</button>
      </div>
    );
  }
  if (!o?.checks_live) return null;
  const down = (o.providers ?? []).filter((p) => p.ok === false);
  if (!down.length) return null;
  return (
    <div className={K.banner} role="alert" data-state="outage">
      <div>
        {down.map((p) => (
          <p key={p.provider}><b>Down</b> {p.provider === "vapi" ? "Vapi, the voice provider" : p.provider === "telnyx" ? "Telnyx, the phone carrier" : p.provider}: {p.failures ? `${p.failures} checks in a row failed` : "the check is failing"}{p.last_ok_at ? `, last healthy ${clock(p.last_ok_at)}` : ""}. {p.detail}</p>
        ))}
      </div>
      <div className={K.acts}><button type="button" className={K.stop} onClick={() => navigate("/providers")}>Open providers</button><button type="button" className={K.btn} onClick={() => go("switches", { stop: true })}>Stop something</button></div>
    </div>
  );
}

// The providers at a glance, from the same provider health read (owner, 20 Dec 2026: the Providers view moved to the
// Providers page; Today keeps a status line that opens it). Named with their role; unknown is never shown as working.
function ProvidersCard({ health }) {
  const o = health.data;
  const rows = o ? (o.providers ?? []).filter((p) => PROVIDER_NAME[p.provider]) : [];
  return (
    <div className={K.card} data-providers>
      <div className={K.sect}><h3>Providers</h3></div>
      <p className={K.muted}>{o && o.checks_live !== true ? "Provider checks are off, so health isn't checked." : "Health from the latest provider checks."}</p>
      {health.status === "loading" ? <Skel h={60} label="Loading provider health" />
        : !o ? <p className={K.muted}>Provider health couldn&apos;t be read just now, so it is unknown.</p>
          : (rows.length ? rows : [{ provider: "vapi" }, { provider: "telnyx" }]).map((p) => {
            const [word, tone] = providerWord(p, o.checks_live);
            return <div key={p.provider} className={K.srow}><span>{PROVIDER_NAME[p.provider]}</span><St tone={tone}>{word}</St></div>;
          })}
      <div><button type="button" className={K.ghost} onClick={() => navigate("/providers")}>Open Providers</button></div>
    </div>
  );
}

function Waiting({ items, total, viewer, ctx }) {
  const [at, setAt] = useState(0);
  const [dialog, setDialog] = useState(null);
  if (!items.length) return null;
  const i = Math.min(at, items.length - 1);
  const card = waitingCard(items[i], { me: viewer, now: Date.parse(ctx.today.data?.as_of) || 0 });
  // the dialog keeps the request it was opened for, so a refresh behind it can't change what is confirmed
  const decide = async (c, approve, { reason, word }) => {
    const body = { id: c.id, approve, reason };
    if (c.decide === "live_switch_decide") body.confirm = word;
    const r = await callOwnerFunction(c.decide, body);
    ctx.say(resultText(c, approve, r));
    ctx.refreshToday();
  };
  return (
    <div className={K.wait} data-waiting>
      <div>
        <div className={K.eyebrow}>Waiting for you, {i + 1} of {total > items.length ? `${items.length} shown, ${total} in all` : items.length}</div>
        <h3>{card.title}</h3>
        <div className={K.acts}><span className={K.tag}>{card.kindLabel}</span><span className={K.muted}>{card.asked}</span></div>
      </div>
      <div className={K.acts}>
        {card.decide && card.canDecide && <>
          <button type="button" className={K.ghost} onClick={() => setDialog({ approve: false, card })}>Decline</button>
          <button type="button" className={K.btn} onClick={() => setDialog({ approve: true, card })}>Approve</button>
        </>}
        {card.open && <button type="button" className={card.canDecide || items[i].can_decide ? K.btn : K.ghost} onClick={() => ctx.go(card.open)}>
          {card.open === "receptionists" ? "Open change" : card.open === "quality" ? "Open quality" : "Open switches"}</button>}
      </div>
      {card.note && <p className={K.why}>{card.note}</p>}
      {card.kind === "number_order" && <p className={K.why}>Approving places the order with the carrier only when the keys for Telnyx, the phone carrier, and Vapi, the voice provider, are added and Number buying is on; otherwise the server refuses and nothing is bought.</p>}
      {card.waitingLong && <p className={K.whyW}>{card.waitingLong}</p>}
      {items.length > 1 && (
        <div className={K.pager}>
          <button type="button" aria-label="Previous request" disabled={i === 0} onClick={() => setAt(i - 1)}>‹</button>
          <span>{i + 1} of {items.length}</span>
          <button type="button" aria-label="Next request" disabled={i === items.length - 1} onClick={() => setAt(i + 1)}>›</button>
        </div>
      )}
      {dialog && (
        <GuardConfirm tint="calm" icon={dialog.approve ? "task_alt" : "block"} title={dialog.approve ? `Approve: ${dialog.card.title}` : `Decline: ${dialog.card.title}`} tone={dialog.approve ? "" : "danger"}
          eyebrow={<span>AI and phone, Today</span>}
          what={[["person", dialog.card.asked], dialog.approve && dialog.card.decide === "live_switch_decide" ? ["group", "Switching on needs the two Zella Voice owners. If the other owner hasn't approved yet, yours is recorded and it stays off until they do"] : null,
            dialog.approve && dialog.card.decide === "number_move_decide" ? ["schedule", "After approval the move waits for the 24 hour hold before anyone can complete it"] : null]}
          word={dialog.approve ? dialog.card.word : ""} reasonRequired={!dialog.approve || dialog.card.decide === "number_move_decide"}
          reasonLabel={dialog.approve ? "Note" : "Why not"}
          confirmLabel={dialog.approve ? "Approve" : "Decline"} onClose={() => setDialog(null)} onConfirm={(v) => decide(dialog.card, dialog.approve, v)}
        />
      )}
    </div>
  );
}

// What the server recorded, in words (UX-2): never more than its answer says.
function resultText(card, approve, r) {
  if (!approve) return "Declined. Nothing was changed.";
  if (card.decide === "number_order_decide") {
    const s = r?.order?.status;
    return `Approved. The order is ${(ORDER_STATUS[s]?.[0] ?? "recorded").toLowerCase()}.`;
  }
  if (card.decide === "number_move_decide") return r?.hold_until ? `Approved. The move waits for its 24 hour hold, until ${new Date(r.hold_until).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" })}.` : "Approved.";
  if (r?.status === "applied") return "Approved and switched on.";
  if (r?.waiting_for) return "Your approval is recorded. It stays off until the other Zella Voice owner approves.";
  return "Approved.";
}

function Attention({ attention, go, health, asOf, now, empty }) {
  const items = attention?.items ?? [];
  const total = attention?.total ?? 0;
  if (!items.length) {
    // "Every check ran" only when provider health was read just now and its checks are on
    const allRan = health.status === "ok" && health.data?.checks_live === true;
    return (
      <div className={K.card} data-state="empty">
        {empty ? <p><b>Nothing needs you.</b> {allRan ? `Every check ran at ${asOf}.` : `Checked at ${asOf}.`}</p> : <p><b>Nothing needs attention.</b> Checked at {asOf}.</p>}
        {health.status === "ok" && health.data?.checks_live === false && <p className={K.muted}>Provider checks are off, so provider health is unknown.</p>}
        {health.status === "loading" && <p className={K.muted}>Checking provider health…</p>}
        {health.status !== "ok" && health.status !== "loading" && <p className={K.muted}>Provider health couldn&apos;t be read just now, so it is unknown.</p>}
      </div>
    );
  }
  return (
    <div className={K.card}>
      <div className={K.sect}><h3>Needs attention <small>{items.length} of {total}</small></h3></div>
      <div role="list">
        {items.map((it) => {
          const a = attentionRow(it, now);
          return (
            <div key={`${it.kind}:${it.id}`} className={K.arow} role="listitem">
              <St tone={a.tone}>{a.word}</St>
              <div><b>{a.title}</b><small>{a.sentence}</small></div>
              <span className="age">{a.age}</span>
              <button type="button" className={K.ghost} onClick={() => go(a.view, { id: a.view === "calls" ? a.id : null, q: a.view === "numbers" ? it.business_name : null })}>{a.action}</button>
            </div>
          );
        })}
      </div>
      {total > items.length && <p className={K.muted}>The first {items.length} are shown. Numbers and Quality list every one.</p>}
    </div>
  );
}

function FindCall({ go }) {
  const [f, setF] = useState({ q: "", when: "today", reason: "" });
  const [res, setRes] = useState({ busy: false, error: "", data: null });
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const find = async (e) => {
    e.preventDefault();
    const q = f.q.trim();
    const last4 = /^\d{4}$/.test(q) ? q : null;
    const end = new Date();
    // today and yesterday are the viewer's own days (AA23), midnight to midnight on their clock (F24)
    const zone = viewerZone(), today = zoneDay(end, zone), midnight = zoneMidnight(today, zone);
    const from = f.when === "today" ? midnight : f.when === "yesterday" ? zoneMidnight(addDays(today, -1), zone) : new Date(end.getTime() - 7 * DAY);
    const to = f.when === "yesterday" ? midnight : end;
    setRes({ busy: true, error: "", data: null });
    try {
      const data = await callOwnerFunction("call_search", { business: last4 ? null : q, last4, from: from.toISOString(), to: to.toISOString(), reason: f.reason.trim(), limit: 10 });
      setRes({ busy: false, error: "", data });
    } catch (err) {
      setRes({ busy: false, error: err.message || "The search didn't work. Nothing was changed.", data: null });
    }
  };
  return (
    <form className={K.card} onSubmit={find} aria-labelledby="ap-find-h">
      <h3 id="ap-find-h">Find a call</h3>
      <p className={K.muted}>Why didn&apos;t the receptionist pick up? Each call shows what was recorded. Searching across businesses asks for a reason and is recorded in the audit log.</p>
      <div className={K.frow}>
        <label className={K.inp}><span>Business name or last 4 digits of the caller</span><span className={K.inp}><input value={f.q} onChange={set("q")} placeholder="Ironworks Fitness or 8812" maxLength={100} /></span></label>
        <label className={K.inp}><span>When</span><span className={K.inp}><select value={f.when} onChange={set("when")}>{WINDOWS.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></span></label>
        <label className={K.inp}><span>Reason or ticket</span><span className={K.inp}><input value={f.reason} onChange={set("reason")} placeholder="Ticket 4821, caller says no one answered" maxLength={300} /></span></label>
        <button type="submit" className={K.btn} disabled={res.busy || f.q.trim().length < 2 || f.reason.trim().length < 3}>{res.busy ? "Finding…" : "Find"}</button>
      </div>
      {res.error && <p className={K.muted} role="alert"><St tone="red">Refused</St> {res.error}</p>}
      {res.data && (res.data.calls?.length ? (
        <div className={K.tablewrap}>
          <table className={K.table}>
            <caption className={K.sr}>Calls found</caption>
            <thead><tr><th>When</th><th>Business</th><th>Caller</th><th>Result</th><th aria-label="Open" /></tr></thead>
            <tbody>
              {res.data.calls.map((c) => (
                <tr key={c.call_id}>
                  <td>{new Date(c.at).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" })}</td>
                  <td>{c.business_name}</td><td>{callerWord(c)}</td>
                  <td><St tone={callResult(c).tone}>{callResult(c).word}</St>{c.failure_reason ? ` ${failureWords(c.failure_reason)}` : ""}</td>
                  <td><button type="button" className={K.link} onClick={() => go("calls", { id: c.call_id })}>Open call</button></td>
                </tr>
              ))}
            </tbody>
          </table>
          {res.data.total > res.data.calls.length && <p className={K.muted}>Showing {res.data.calls.length} of {res.data.total}. Narrow the search to see the rest.</p>}
        </div>
      ) : <p className={K.muted} data-state="empty"><b>No call reached Zella Voice</b> for that search and time. Check the business&apos;s carrier forwarding.</p>)}
    </form>
  );
}
