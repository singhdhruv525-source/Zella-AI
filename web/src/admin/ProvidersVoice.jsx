// The voice parts of the Providers page, moved from AI and phone, Providers (owner, 16 Dec 2026: one Providers page):
// on Vapi's and Telnyx's pages, the minutes, the Vapi sign in check, the voice costs and price list for the two Zella
// Voice owners (AP10), minutes by business, and each provider's own error log (telephony.manage). Same reads and the same
// rules as before (zella_admin_voice_overview, usage_summary, voice_pricing_list, voice_pricing_add, provider_errors);
// only the layout is the UI Kit's.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { callOwnerFunction } from "../wizard/api";
import { EmptyValue, can, rpc, since } from "./adminOps.jsx";
import { moneyText } from "./aiPhone.js";
import { useRead } from "./aiphone/useRead";
import { GuardConfirm } from "../ui/ConfirmPopup";
import { isDirty } from "../ui/popupLogic.js";
import { fromZoneInput, viewerZone, zoneName } from "../lib/time";
import { formatDateTime } from "../ownerFormat.js";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const RATE_PROVIDERS = [["vapi", "Vapi, the voice provider"], ["telnyx", "Telnyx, the phone carrier"], ["llm", "AI model provider"], ["other", "Other"]];
const nameOf = (k) => RATE_PROVIDERS.find(([x]) => x === k)?.[1] ?? k;
const num = (v) => (v == null || !Number.isFinite(Number(v)) ? null : Number(v).toLocaleString("en-US"));
const day = (d) => new Date(d).toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", year: "numeric" });

function Facts({ rows }) {
  return (
    <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
      {rows.map(([k, v]) => (
        <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0 tw:min-w-0 tw:text-right tw:[overflow-wrap:anywhere]">{v}</dd></div>
      ))}
    </dl>
  );
}

const readWords = (r, what) => (r.status === "loading" ? "Loading" : r.status === "refused" ? "Not for your role" : r.status === "not_installed" ? "Not available yet" : r.data ? null : `${what} couldn't be read`);

// Minutes and the Vapi sign in check (every admin who may open the page).
export function VoiceUse({ provider }) {
  const overview = useRead(() => rpc("zella_admin_voice_overview", { p_from: since(1), p_to: null }), []);
  const dayUse = useRead(() => callOwnerFunction("usage_summary", { from: since(1) }), []);
  const month = useRead(() => callOwnerFunction("usage_summary", { from: since(30) }), []);
  const minutes = (r) => readWords(r, "Minutes") ?? (num(r.data?.voice?.minutes) != null ? `${num(r.data.voice.minutes)} minutes, ${num(r.data.voice.calls) ?? "?"} calls` : "Not available");
  const o = overview.data;
  const refusals = readWords(overview, "The check") ?? (o?.refusals_24h != null
    ? `${num(o.refusals_24h)} refused in 24 hours${o.last_refusal_at ? `, last on ${day(o.last_refusal_at)}` : ""}` : "Not available");
  const byBusiness = month.data?.voice?.by_business ?? [];
  return (
    <Card>
      <CardHeader><H2>Calls answered by AI</H2><CardDescription>Minutes come from Zella Voice's own call records.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        <Facts rows={[["Last 24 hours", minutes(dayUse)], ["Last 30 days", minutes(month)], ...(provider === "vapi" ? [["Vapi sign in check", refusals]] : [])]} />
        {month.data && (byBusiness.length ? (
          <div className="tw:overflow-x-auto">
            <Table>
              <TableHeader><TableRow><TableHead>Business, last 30 days</TableHead><TableHead className="tw:text-right">Calls</TableHead><TableHead className="tw:text-right">Minutes</TableHead></TableRow></TableHeader>
              <TableBody>{[...byBusiness].slice(0, 20).map((b) => (
                <TableRow key={b.business_id}><TableCell>{b.name}</TableCell><TableCell className="tw:text-right tw:tabular-nums">{num(b.calls)}</TableCell><TableCell className="tw:text-right tw:tabular-nums">{num(b.minutes)}</TableCell></TableRow>
              ))}</TableBody>
            </Table>
            {byBusiness.length > 20 && <p className="tw:m-0 tw:mt-2 tw:text-sm tw:text-muted-foreground">The top 20 of {byBusiness.length} businesses, by minutes.</p>}
          </div>
        ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No calls answered by AI in the last 30 days.</p>)}
      </CardContent>
    </Card>
  );
}

// Voice costs and the price list: the two Zella Voice owners only (the server refuses everyone else; the card then hides).
export function VoicePrices({ onSaid }) {
  const month = useRead(() => callOwnerFunction("usage_summary", { from: since(30) }), []);
  const rates = useRead(() => callOwnerFunction("voice_pricing_list"), []);
  const [adding, setAdding] = useState(false);
  const v = month.data?.voice;
  if (rates.status === "refused" || (month.data && v?.can_see_cost !== true)) return null;
  return (
    <Card data-owner-only>
      <CardHeader>
        <H2>Voice costs and prices</H2>
        <CardDescription>Owners only. Estimated from the price list{month.data?.providerReportedAvailable ? ", to compare with what the providers report" : ", not checked against the providers' bills yet"}.</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {month.status === "loading" ? <Skeleton className="tw:h-10 tw:w-full" /> : !v ? <p className="tw:m-0 tw:text-sm">Costs couldn't be read just now.</p> : (
          <>
            {month.status === "stale" && <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">The latest refresh failed. These costs may be out of date.</p>}
            <Facts rows={[["All voice costs, last 30 days", v.priced ? moneyText(v.estimated_cost) || "Nothing priced in this period" : "No prices entered yet"],
              ...(v.by_provider ?? []).map((p) => [nameOf(p.provider), moneyText({ [p.currency]: p.estimated_cost })])]} />
          </>
        )}
        <div className="tw:flex tw:flex-col tw:gap-2">
          <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Price list</h3>
            <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => setAdding(true)}>Add a price</Button></div>
          {rates.status === "loading" ? <Skeleton className="tw:h-10 tw:w-full" /> : !rates.data ? <p className="tw:m-0 tw:text-sm">The price list couldn't be read just now.</p>
            : (rates.data.rows ?? []).length ? (
              <div className="tw:overflow-x-auto"><Table>
                <TableHeader><TableRow><TableHead>Provider</TableHead><TableHead className="tw:text-right">A minute</TableHead><TableHead>Billed per</TableHead><TableHead>From</TableHead></TableRow></TableHeader>
                <TableBody>{rates.data.rows.map((x) => (
                  <TableRow key={x.id}><TableCell>{nameOf(x.provider)}</TableCell><TableCell className="tw:text-right tw:tabular-nums">{moneyText({ [x.currency]: x.unit_cost })}</TableCell>
                    <TableCell>{x.billing_increment_seconds} seconds</TableCell><TableCell>{day(x.effective_from)}</TableCell></TableRow>
                ))}</TableBody>
              </Table></div>
            ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No prices entered. Earlier calls keep the price that applied then.</p>}
        </div>
      </CardContent>
      {adding && <AddPrice onClose={() => setAdding(false)} done={(t) => { onSaid?.(t); rates.reload(); month.reload(); }} />}
    </Card>
  );
}

const START = { provider: "vapi", unitCost: "", incrementSeconds: "60", effectiveFrom: "", note: "" };

function AddPrice({ onClose, done }) {
  const [f, setF] = useState(START);
  // the date is on the viewer's own clock (their profile's zone, else the device's; AA23), kept from when this opened
  const [zone] = useState(viewerZone);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  return (
    <GuardConfirm dirty={isDirty(START, f)} tint="cust" icon="sell" title="Add a price" what={[["history", "Each price is a new version from its date"], ["attach_money", "US dollars only"]]}
      reasonRequired={false} reasonLabel="Note (kept with the price)" confirmLabel="Add the price" onClose={onClose}
      onConfirm={async ({ reason }) => {
        await callOwnerFunction("voice_pricing_add", { provider: f.provider, unitCost: f.unitCost, currency: "USD", incrementSeconds: Number(f.incrementSeconds),
          effectiveFrom: f.effectiveFrom ? fromZoneInput(f.effectiveFrom, zone) : null, note: reason || null });
        done("Price added. Calls from its date use it; earlier calls keep the price that applied then.");
      }}>
      <div className="zv tw:flex tw:flex-col tw:gap-3">
        <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="price-provider">Provider</Label>
          <NativeSelect id="price-provider" value={f.provider} onChange={set("provider")}>{RATE_PROVIDERS.map(([k, l]) => <NativeSelectOption key={k} value={k}>{l}</NativeSelectOption>)}</NativeSelect></div>
        <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="price-cost">Price a minute, in US dollars</Label>
          <Input id="price-cost" inputMode="decimal" value={f.unitCost} onChange={set("unitCost")} placeholder="0.05" /></div>
        <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="price-step">Billed in steps of (seconds)</Label>
          <Input id="price-step" inputMode="numeric" value={f.incrementSeconds} onChange={set("incrementSeconds")} /></div>
        <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="price-from">From (empty: now; in your time zone, {zoneName(zone)})</Label>
          <Input id="price-from" type="datetime-local" value={f.effectiveFrom} onChange={set("effectiveFrom")} /></div>
      </div>
    </GuardConfirm>
  );
}

// One provider's own error log, read from the provider when asked (nothing stored; caller numbers shortened).
export function ErrorLog({ provider, me }) {
  const manage = can(me, "telephony.manage");
  const [state, setState] = useState(null);
  const load = async () => {
    setState({ loading: true });
    try { setState({ data: await callOwnerFunction("provider_errors") }); } catch (e) { setState({ error: e?.message || "The error log couldn't be read. Nothing was changed." }); }
  };
  const part = state?.data?.[provider];
  const name = provider === "vapi" ? "Vapi" : "Telnyx";
  return (
    <Card>
      <CardHeader>
        <H2>{name}'s error log</H2>
        <CardDescription>Read from {name} when you ask; nothing is stored. Caller numbers are shortened.</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
        {!manage ? <p className="tw:m-0 tw:text-muted-foreground">Reading it needs the telephony permission.</p> : (
          <div><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={state?.loading} onClick={load}>{state?.loading ? "Loading" : state?.data ? "Read again" : "Read errors"}</Button></div>
        )}
        {state?.error && <p role="alert" className="tw:m-0 tw:text-destructive">{state.error}</p>}
        {state?.data?.off && <p className="tw:m-0">Number orders are switched off, so no provider was asked. The log is read once a Zella Voice owner switches them on.</p>}
        {state?.data && !state.data.off && part && (!part.connected ? <p className="tw:m-0">{name} isn't connected yet: its key isn't added on the server.</p> : (
          <>
            {part.error && <p role="alert" className="tw:m-0 tw:text-destructive">{part.error}</p>}
            {(part.rows ?? []).length ? (
              <div className="tw:overflow-x-auto"><Table>
                <TableHeader><TableRow><TableHead>When</TableHead><TableHead>What</TableHead><TableHead>Detail</TableHead><TableHead>Reference</TableHead></TableRow></TableHeader>
                <TableBody>{part.rows.map((r) => (
                  <TableRow key={r.ref ?? r.at}><TableCell>{formatDateTime(r.at)}</TableCell><TableCell>{r.code ?? "Unknown"}</TableCell><TableCell>{r.detail ?? r.number ?? <EmptyValue label="None" />}</TableCell><TableCell>{r.ref ? <code>{r.ref}</code> : <EmptyValue label="None" />}</TableCell></TableRow>
                ))}</TableBody>
              </Table></div>
            ) : !part.error && <p className="tw:m-0 tw:text-muted-foreground">No recent errors at {name}.</p>}
          </>
        ))}
      </CardContent>
    </Card>
  );
}
