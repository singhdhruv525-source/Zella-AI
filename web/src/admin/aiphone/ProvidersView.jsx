// Providers (design 2.4, 2.9, 3.6; owner decision AP10): each provider's health in words (unknown while checks are off,
// never green by default), minutes, the Vapi sign in check, the providers' own error logs, and costs for the owner and
// the partner only. Reads zella_admin_voice_overview, provider_overview, usage_summary (zella_voice_usage: no money
// for other admins) and voice_pricing_list (zella_provider_rates: the owner and the partner only). Keys show only as
// added or not added; they change in Settings.
import { useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { can, rpc, since } from "../adminOps.jsx";
import { ProviderErrors } from "../ProviderOrders";
import { navigate } from "../../router";
import { moneyText, providerCards, usageTile } from "../aiPhone.js";
import { clock, useRead, useRegister } from "./useRead";
import { ReadState, Skel, St, Tile } from "./parts";
import { GuardConfirm } from "../../ui/ConfirmPopup";
import { isDirty } from "../../ui/popupLogic.js";
import { fromZoneInput, viewerZone, zoneName } from "../../lib/time";

const PROVIDERS = [["vapi", "Vapi, the voice provider"], ["telnyx", "Telnyx, the phone carrier"], ["llm", "AI model provider"], ["other", "Other"]];

export default function ProvidersView({ ctx }) {
  const approver = Boolean(ctx.viewer);
  const overview = useRead(() => rpc("zella_admin_voice_overview", { p_from: since(1), p_to: null }), []);
  const keys = useRead(() => callOwnerFunction("provider_overview"), []);
  const day = useRead(() => callOwnerFunction("usage_summary", { from: since(1) }), []);
  const month = useRead(() => callOwnerFunction("usage_summary", { from: since(30) }), []);
  const rates = useRead(() => (approver ? callOwnerFunction("voice_pricing_list") : Promise.resolve(null)), [approver]);
  useRegister(ctx.register, overview.reload);
  useRegister(ctx.register, keys.reload);
  useRegister(ctx.register, day.reload);
  useRegister(ctx.register, month.reload);
  useRegister(ctx.register, rates.reload);
  const [adding, setAdding] = useState(false);
  const cost = month.data?.voice?.can_see_cost === true;

  return (
    <>
      <div className="ap-vhead">
        <div><h1 tabIndex={-1}>Providers</h1><p>Health of the services under every call.{approver ? " Costs below are for the two Zella Voice owners only." : ""}</p></div>
        {approver && <button type="button" className="ap-btn" onClick={() => setAdding(true)}>Add a price</button>}
      </div>
      <ReadState r={overview} what="provider health" skeleton={<div className="ap-nums">{[0, 1, 2, 3].map((i) => <Skel key={i} h={150} label="Loading a provider" />)}</div>}>
        {(o) => (
          <div className="ap-nums">
            {providerCards(o, keys.data ?? {}).map((p, i) => (
              <div key={p.key} className={`ap-tile${i === 0 ? " ap-cust tinted" : ""}`} data-provider={p.key}>
                <span>{p.role}</span>
                <b className="ap-pname">{p.key === "speech" || p.key === "model" ? "Name from settings" : p.name}</b>
                <St tone={p.tone}>{p.word}</St>
                {p.checked_at && <small>Checked {clock(p.checked_at)}. Last healthy {p.last_ok_at ? clock(p.last_ok_at) : "not known"}.</small>}
                {p.detail && <small>{p.detail}</small>}
                <small>{keys.status === "ok" || p.key === "speech" || p.key === "model" ? p.key_state : "Key state not available"}. Keys change in Settings.</small>
              </div>
            ))}
          </div>
        )}
      </ReadState>
      <div className="ap-nums">
        <Tile label="Minutes, last 24 h" {...usageTile({ ...day, asOf: clock(day.okAt) })} />
        <Tile label="Minutes, last 30 days" {...usageTile({ ...month, asOf: clock(month.okAt) })} />
        <Tile label="Vapi sign in check" value={overview.data?.refusals_24h !== null ? String(overview.data.refusals_24h) : null} grey="Not available"
          lines={overview.data?.refusals_24h !== null ? [`Refused in 24 h. ${overview.data.last_refusal_at ? `Last refused ${new Date(overview.data.last_refusal_at).toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric" })}.` : "None refused yet."}`] : ["The sign in check isn't on this server yet."]} />
        <div className="ap-tile"><span>Provider error logs</span>{can(ctx.me, "telephony.manage") ? <small>Read from Telnyx and Vapi when you ask, below.</small> : <small>Reading them needs telephony.manage.</small>}</div>
      </div>
      {cost && (
        <div className="ap-owner" data-owner-only>
          <div className="ohd"><span className="ap-tag o">Owners only</span><b>Costs, last 30 days</b>
            <span className="ap-muted">Estimated from the price list, {month.data.providerReportedAvailable ? "to compare with provider reported usage." : "not checked against provider bills yet."}</span></div>
          {month.status === "stale" && <p className="ap-stale" role="status" data-state="stale">The latest refresh failed. These costs are from {clock(month.okAt)} and may be out of date.</p>}
          <div className="ap-two">
            <div className="ap-card">
              <span className="ap-muted">All voice costs</span>
              {month.data.voice.priced ? <b className="ap-big">{moneyText(month.data.voice.estimated_cost) || "Nothing priced in this period"}</b>
                : <p><b>No prices entered.</b> Costs can&apos;t be estimated until you add the providers&apos; per minute prices.</p>}
              <span className="ap-muted">{month.data.voice.minutes !== null ? `${Number(month.data.voice.minutes).toLocaleString("en-US")} minutes` : "Minutes not available"}. US dollars only.</span>
              {(month.data.voice.by_provider ?? []).length > 0 && (
                <table className="ap-table"><thead><tr><th>Provider</th><th className="n">Estimated</th></tr></thead>
                  <tbody>{month.data.voice.by_provider.map((p) => <tr key={p.provider + p.currency}><td>{PROVIDERS.find(([k]) => k === p.provider)?.[1] ?? p.provider}</td><td className="n">{moneyText({ [p.currency]: p.estimated_cost })}</td></tr>)}</tbody></table>
              )}
            </div>
            <div className="ap-card">
              <h3>Price list</h3>
              <ReadState r={rates} what="the price list">
                {(d) => (d?.rows ?? []).length ? (
                  <div className="ap-tablewrap"><table className="ap-table"><thead><tr><th>Provider</th><th className="n">A minute</th><th>Billed per</th><th>From</th></tr></thead>
                    <tbody>{d.rows.map((x) => <tr key={x.id}><td>{PROVIDERS.find(([k]) => k === x.provider)?.[1] ?? x.provider}</td><td className="n">{moneyText({ [x.currency]: x.unit_cost })}</td>
                      <td>{x.billing_increment_seconds} s</td><td>{new Date(x.effective_from).toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", year: "numeric" })}</td></tr>)}</tbody></table></div>
                ) : <p className="ap-muted" data-state="empty">No prices entered. Earlier calls keep the price that applied then.</p>}
              </ReadState>
            </div>
          </div>
        </div>
      )}
      <div className="ap-card">
        <h3>Minutes by business, last 30 days</h3>
        <ReadState r={month} what="minutes by business">
          {(m) => (m.voice?.by_business ?? []).length ? (
            <div className="ap-tablewrap"><table className="ap-table"><thead><tr><th>Business</th><th className="n">Calls</th><th className="n">Minutes</th></tr></thead>
              <tbody>{[...m.voice.by_business].slice(0, 20).map((b) => <tr key={b.business_id}><td>{b.name}</td><td className="n">{Number(b.calls).toLocaleString("en-US")}</td><td className="n">{Number(b.minutes).toLocaleString("en-US")}</td></tr>)}</tbody></table>
              {m.voice.by_business.length > 20 && <p className="ap-muted">The top 20 of {m.voice.by_business.length} businesses, by minutes.</p>}</div>
          ) : <p className="ap-muted" data-state="empty">No calls answered by AI in the last 30 days.</p>}
        </ReadState>
      </div>
      <ProviderErrors manage={can(ctx.me, "telephony.manage")} />
      <p className="ap-muted">Keys show only as added or not added. <button type="button" className="ap-link" onClick={() => navigate("/settings/ai/keys")}>Open provider keys in Settings</button></p>
      {adding && <AddPrice onClose={() => setAdding(false)} done={(t) => { ctx.say(t); rates.reload(); month.reload(); }} />}
    </>
  );
}

const START = { provider: "vapi", unitCost: "", incrementSeconds: "60", effectiveFrom: "", note: "" };

function AddPrice({ onClose, done }) {
  const [f, setF] = useState(START);
  // the date is on the viewer's own clock (their profile's zone, else the device's; AA23), kept from when this opened
  const [zone] = useState(viewerZone);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  return (
    <GuardConfirm dirty={isDirty(START, f)} tint="cust" icon="sell" title="Add a price" what={[["history", "Each price is a new version from its date"], ["attach_money", "US dollars only"]]} reasonRequired={false} reasonLabel="Note (kept with the price)" confirmLabel="Add the price" onClose={onClose}
      onConfirm={async ({ reason }) => {
        await callOwnerFunction("voice_pricing_add", { provider: f.provider, unitCost: f.unitCost, currency: "USD", incrementSeconds: Number(f.incrementSeconds),
          effectiveFrom: f.effectiveFrom ? fromZoneInput(f.effectiveFrom, zone) : null, note: reason || null });
        done("Price added. Calls from its date use it; earlier calls keep the price that applied then.");
      }}>
      <div className="ap-dlg-fields">
        <label className="owner-field"><span>Provider</span><select value={f.provider} onChange={set("provider")}>{PROVIDERS.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
        <label className="owner-field"><span>Price a minute, in US dollars</span><input inputMode="decimal" value={f.unitCost} onChange={set("unitCost")} placeholder="0.05" /></label>
        <label className="owner-field"><span>Billed in steps of (seconds)</span><input inputMode="numeric" value={f.incrementSeconds} onChange={set("incrementSeconds")} /></label>
        <label className="owner-field"><span>From (empty: now; in your time zone, {zoneName(zone)})</span><input type="datetime-local" value={f.effectiveFrom} onChange={set("effectiveFrom")} /></label>
      </div>
    </GuardConfirm>
  );
}
