// Closed days in Create Business (owner, 14 Dec 2026, step 5; the approved mock-up create-hours): holidays and days off,
// closed all day or with special hours. Each one saves (and is removed) right away through owner-provision-business,
// which asks the audited admin functions (sql/zella_setup_closures.sql); the server decides who may and checks every
// rule again (UX-3). Every state is shown as it is (UX-1): checking, couldn't check, none yet, saving, saved.
import { useEffect, useState } from "react";
import { callOwnerFunction } from "./api";
import { timeLabel } from "./hoursRanges.js";
import { Icon } from "@/Icon";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";

const dateLabel = (d) => {
  const [y, m, day] = String(d ?? "").split("-").map(Number);
  if (!y) return "";
  // a calendar date, not an instant: shown as written, never moved by the viewer's time zone (DB-10)
  return new Date(Date.UTC(y, m - 1, day)).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
};
const when = (c) => (c.starts_on === c.ends_on ? dateLabel(c.starts_on) : `${dateLabel(c.starts_on)} to ${dateLabel(c.ends_on)}`);
const hoursOf = (c) => (c.opens ? `Open ${timeLabel(c.opens)} to ${timeLabel(c.closes)}` : "Closed all day");
const EMPTY = { label: "", startsOn: "", endsOn: "", special: false, opens: "", closes: "" };

export function ClosedDays({ businessId }) {
  const [load, setLoad] = useState({ loading: true });
  const [tick, setTick] = useState(0);
  const [adding, setAdding] = useState(false);
  const [form, setForm] = useState(EMPTY);
  const [busy, setBusy] = useState("");
  const [said, setSaid] = useState({ text: "", tone: "" });

  useEffect(() => {
    if (!businessId) return undefined;
    let off = false;
    callOwnerFunction("setup_closures", { businessId }).then(
      (d) => { if (!off) setLoad({ rows: d?.closures ?? [] }); },
      (e) => { if (!off) setLoad({ error: e.message }); });
    return () => { off = true; };
  }, [businessId, tick]);
  const reload = () => { setLoad((l) => ({ ...l, loading: true })); setTick((t) => t + 1); };

  if (!businessId) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Save step 1 first. Then closed days can be added here.</p>;
  if (load.loading && !load.rows) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Checking this business's closed days…</p>;
  if (load.error) {
    return (
      <p className="tw:m-0 tw:text-sm tw:text-destructive" role="alert">
        The closed days couldn't be checked: {load.error}{" "}
        <Button type="button" variant="outline" size="sm" onClick={reload}>Try again</Button>
      </p>
    );
  }

  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e.target.value }));
  const ready = form.startsOn && (!form.special || (form.opens && form.closes));
  async function add() {
    setBusy("add"); setSaid({ text: "", tone: "" });
    try {
      await callOwnerFunction("setup_closure_add", {
        businessId, label: form.label.trim() || "Closed", startsOn: form.startsOn, endsOn: form.endsOn || form.startsOn,
        opens: form.special ? form.opens : "", closes: form.special ? form.closes : "",
      });
      setSaid({ text: `${form.label.trim() || "Closed day"} saved.`, tone: "ok" });
      setForm(EMPTY); setAdding(false); reload();
    } catch (e) {
      setSaid({ text: e.message, tone: "error" });
    } finally { setBusy(""); }
  }
  async function remove(c) {
    setBusy(c.id); setSaid({ text: "", tone: "" });
    try {
      await callOwnerFunction("setup_closure_delete", { businessId, closureId: c.id });
      setSaid({ text: `${c.label} removed.`, tone: "ok" });
      reload();
    } catch (e) {
      setSaid({ text: e.message, tone: "error" });
    } finally { setBusy(""); }
  }

  return (
    <div className="tw:flex tw:flex-col tw:gap-2">
      {load.rows.length ? (
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
          {load.rows.map((c) => (
            <li key={c.id} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:rounded-md tw:border tw:px-3 tw:py-2 tw:text-sm">
              <span><span className="tw:font-medium">{c.label}</span> <span className="tw:text-muted-foreground">{when(c)} · {hoursOf(c)}</span></span>
              <Button type="button" variant="ghost" size="icon" aria-label={`Remove ${c.label}`} disabled={Boolean(busy)} onClick={() => remove(c)}>
                <Icon name="close" size="sm" />
              </Button>
            </li>
          ))}
        </ul>
      ) : !adding && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No closed days yet. The AI receptionist uses the opening hours every day.</p>}

      {adding ? (
        <div className="tw:grid tw:gap-3 tw:rounded-md tw:border tw:p-3">
          <div className="tw:grid tw:gap-1.5"><Label htmlFor="cd-label">Name</Label>
            <Input id="cd-label" value={form.label} onChange={set("label")} maxLength={80} placeholder="Christmas Day" /></div>
          <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <div className="tw:grid tw:gap-1.5"><Label htmlFor="cd-from">From</Label><Input id="cd-from" type="date" value={form.startsOn} onChange={set("startsOn")} /></div>
            <div className="tw:grid tw:gap-1.5"><Label htmlFor="cd-to">To (optional)</Label><Input id="cd-to" type="date" value={form.endsOn} min={form.startsOn || undefined} onChange={set("endsOn")} /></div>
          </div>
          <label htmlFor="cd-special" className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:text-sm">
            <Switch id="cd-special" checked={form.special} onCheckedChange={(on) => setForm((f) => ({ ...f, special: on }))} />
            Open with special hours instead of closed all day
          </label>
          {form.special && (
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm">
              <Input type="time" aria-label="Special hours open" value={form.opens} onChange={set("opens")} className="tw:w-36" />
              <span className="tw:text-muted-foreground">to</span>
              <Input type="time" aria-label="Special hours close" value={form.closes} onChange={set("closes")} className="tw:w-36" />
            </div>
          )}
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button type="button" size="sm" disabled={!ready || busy === "add"} onClick={add}>{busy === "add" ? "Saving…" : "Save closed day"}</Button>
            <Button type="button" variant="outline" size="sm" disabled={busy === "add"} onClick={() => { setAdding(false); setForm(EMPTY); }}>Cancel</Button>
          </div>
          <span className="tw:text-sm tw:text-muted-foreground">Saved right away, on its own: Save and continue doesn't need it.</span>
        </div>
      ) : (
        <Button type="button" variant="outline" size="sm" className="tw:self-start" onClick={() => { setAdding(true); setSaid({ text: "", tone: "" }); }}>
          <Icon name="add" size="sm" />Add a closed day
        </Button>
      )}
      {said.text && <p className={`tw:m-0 tw:text-sm ${said.tone === "error" ? "tw:text-destructive" : "tw:text-muted-foreground"}`} role={said.tone === "error" ? "alert" : "status"}>{said.text}</p>}
    </div>
  );
}
