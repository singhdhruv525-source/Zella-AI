// Support access from a ticket (owner, 20 Dec 2026): read only, for 2 hours, for this ticket's business. Call transcripts
// and customer contact details only; recordings are never opened this way. A reason of 10 to 300 characters and the
// admin's two step sign in; the business's owners are emailed, every view is recorded, and they can end it
// (sql/zella_support_access.sql). The page shows what zella_support_access_read returns, 50 at a time;
// a customer's phone number shows only its last 4 digits: the page masks it (phoneLast4) and so does the database
// (sql/zella_support_access_mask.sql, owner 20 Dec 2026), so neither depends on the other's release.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { formatInstant, viewerZone } from "../../lib/time.js";
import { ACCESS_AREAS, ACCESS_PAGE, TAP, accessRefusal, areaText, grantOpen, phoneLast4, reasonProblem } from "./supportWords.js";
import { closeAccess, openAccess, readAccess } from "./io.js";
import { EmptyValue } from "../adminOps.jsx";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const timeText = (iso) => formatInstant(iso, viewerZone(), { style: "time" });
const whenText = (iso) => formatInstant(iso, viewerZone(), { label: true });

// The grants opened in this browser tab, by ticket: leaving the ticket and coming back shows the same access until it
// ends (the database's list of grants is for the business's own owners, so a reload starts without it).
const GRANTS = new Map();

export function SupportAccess({ ticket }) {
  const [grant, setGrantState] = useState(() => GRANTS.get(ticket.id) ?? null);
  const setGrant = (g) => { if (g) GRANTS.set(ticket.id, g); else GRANTS.delete(ticket.id); setGrantState(g); };
  const [, setTick] = useState(0);
  // the end time is checked every 15 seconds, so an access past its end is shown as ended without a reload
  useEffect(() => { const t = setInterval(() => setTick((n) => n + 1), 15000); return () => clearInterval(t); }, []);
  const open = grantOpen(grant);
  const ticketOpen = ["open", "in_progress"].includes(ticket.status);

  if (open) return <AccessViewer key={grant.id} grant={grant} onEnded={(closed) => setGrant({ ...grant, closed: true, closedByMe: closed })} />;
  return <AccessStart ticket={ticket} ticketOpen={ticketOpen} ended={grant} onOpened={setGrant} />;
}

function AccessStart({ ticket, ticketOpen, ended, onOpened }) {
  // the form's "Ends at" time, worked out when the form opens (the database sets the real end when access opens)
  const [form, setForm] = useState(null);
  const [areas, setAreas] = useState(["transcripts"]);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const problem = reasonProblem(reason);
  const toggle = (k, on) => setAreas((list) => (on ? [...new Set([...list, k])] : list.filter((a) => a !== k)));
  async function submit(e) {
    e.preventDefault();
    if (problem || !areas.length) return;
    setBusy(true); setError("");
    try {
      const g = await openAccess(ticket, areas, reason);
      onOpened({ id: g.id, areas: g.areas, opened_at: g.opened_at, expires_at: g.expires_at, closed: false });
    } catch (err) {
      setError(accessRefusal(err));
    } finally {
      setBusy(false);
    }
  }

  if (!form) {
    return (
      <Card>
        <CardHeader><H2>Look at this business's account</H2>
          <CardDescription>Read only, for 2 hours, for this ticket. The business's owners are emailed, every view is recorded, and they can end it.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-2">
          {ended && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">{ended.closedByMe ? "You closed support access." : `Support access ended at ${timeText(ended.expires_at)}.`}</p>}
          <Button className={`${TAP} tw:self-start`} disabled={!ticketOpen} onClick={() => setForm({ until: new Date(Date.now() + 2 * 3600 * 1000).toISOString() })}><Icon name="visibility" size="sm" /> Open support access</Button>
          {!ticketOpen && <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Opens only from an open ticket.</p>}
        </CardContent>
      </Card>
    );
  }
  const until = timeText(form.until);
  return (
    <Card>
      <CardHeader><H2>Open support access</H2><CardDescription>{ticket.business_name}, for the ticket "{ticket.subject}".</CardDescription></CardHeader>
      <CardContent>
        <form className="tw:flex tw:flex-col tw:gap-3" onSubmit={submit}>
          <fieldset className="tw:m-0 tw:grid tw:gap-1 tw:border-0 tw:p-0">
            <legend className="tw:mb-1 tw:text-sm tw:font-medium">What you need to see</legend>
            {ACCESS_AREAS.map(([k, words]) => (
              <Label key={k} htmlFor={`access-area-${ticket.id}-${k}`} className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}>
                <Checkbox id={`access-area-${ticket.id}-${k}`} checked={areas.includes(k)} onCheckedChange={(v) => toggle(k, v === true)} /> {words}
              </Label>
            ))}
            <span className="tw:text-xs tw:text-muted-foreground">Recordings are never opened this way.</span>
            {!areas.length && <span className="tw:text-xs tw:text-[var(--zella-danger)]">Choose at least one.</span>}
          </fieldset>
          <div className="tw:grid tw:gap-2">
            <Label htmlFor={`access-why-${ticket.id}`}>Reason</Label>
            <Textarea id={`access-why-${ticket.id}`} rows={2} maxLength={400} value={reason} onChange={(e) => setReason(e.target.value)} aria-describedby={`access-why-help-${ticket.id}`} />
            <span id={`access-why-help-${ticket.id}`} className={`tw:text-xs ${reason && problem ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>
              {reason && problem ? problem : "10 to 300 characters. The business's owners see it in their email."} {reason.trim().length}/300
            </span>
          </div>
          <Alert><Icon name="info" size="sm" /><AlertDescription>Needs your two step sign in. Ends at {until}, or sooner if you or the business close it.</AlertDescription></Alert>
          {error && <Alert variant="destructive" role="alert"><Icon name="error" size="sm" /><AlertDescription>{error}</AlertDescription></Alert>}
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button type="submit" className={TAP} disabled={busy || Boolean(problem) || !areas.length}>{busy ? "Opening" : "Open for 2 hours"}</Button>
            <Button type="button" variant="ghost" className={TAP} disabled={busy} onClick={() => { setForm(null); setError(""); }}>Cancel</Button>
          </div>
        </form>
      </CardContent>
    </Card>
  );
}

function AccessViewer({ grant, onEnded }) {
  const [area, setArea] = useState(grant.areas[0]);
  const [offset, setOffset] = useState(0);
  const [page, setPage] = useState({ state: "loading", rows: [] });
  const [shown, setShown] = useState(() => new Set());
  const [closing, setClosing] = useState(false);
  const [error, setError] = useState("");
  // each page read is one recorded view: read again only when the area or the page changes (never on a redraw), and
  // only the latest read may show its rows
  const ended = useRef(onEnded);
  useEffect(() => { ended.current = onEnded; });
  useEffect(() => {
    let live = true;
    readAccess(grant.id, area, offset).then(
      (r) => { if (live) setPage({ state: "ready", rows: Array.isArray(r?.rows) ? r.rows : [] }); },
      (err) => {
        if (!live) return;
        if (/^ACCESS_ENDED/.test(String(err?.message))) { ended.current(false); return; }
        setPage({ state: "error", rows: [], error: accessRefusal(err) });
      },
    );
    return () => { live = false; };
  }, [grant.id, area, offset]);
  const choose = (a) => { if (a === area) return; setPage({ state: "loading", rows: [] }); setArea(a); setOffset(0); setShown(new Set()); };
  const turn = (to) => { setPage({ state: "loading", rows: [] }); setOffset(to); setShown(new Set()); };
  async function close() {
    setClosing(true); setError("");
    try { await closeAccess(grant.id); onEnded(true); } catch (err) { setError(accessRefusal(err)); setClosing(false); }
  }
  const rows = page.rows;
  return (
    <Card>
      <CardHeader>
        <H2>{areaText(area)}</H2>
        <CardDescription>Support access open until {timeText(grant.expires_at)}. Read only. Each page you view is recorded.</CardDescription>
        <CardAction><Button variant="outline" size="sm" className={TAP} disabled={closing} onClick={close}>{closing ? "Closing" : "Close access"}</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        {grant.areas.length > 1 && (
          <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
            {grant.areas.map((a) => <Button key={a} size="sm" variant={a === area ? "secondary" : "ghost"} aria-pressed={a === area} className={TAP} onClick={() => choose(a)}>{areaText(a)}</Button>)}
          </div>
        )}
        {error && <Alert variant="destructive" role="alert"><Icon name="error" size="sm" /><AlertDescription>{error}</AlertDescription></Alert>}
        {page.state === "loading" ? <p className="tw:m-0 tw:text-muted-foreground" role="status">Loading</p>
          : page.state === "error" ? <Alert variant="destructive" role="alert"><Icon name="error" size="sm" /><AlertDescription>{page.error}</AlertDescription></Alert>
          : !rows.length ? <p className="tw:m-0 tw:text-muted-foreground">{offset ? "No more here." : area === "transcripts" ? "This business has no call transcripts yet." : "This business has no customers yet."}</p>
          : area === "transcripts" ? rows.map((r, i) => {
            const key = r.call_id ?? i;
            const on = shown.has(key);
            return (
              <div key={key} className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3">
                <div className="tw:text-xs tw:text-muted-foreground">{r.at ? whenText(r.at) : "Time not recorded"}</div>
                <div>{r.summary || "No summary for this call."}</div>
                <Button variant="link" className={`${TAP} tw:h-auto tw:p-0`} aria-expanded={on}
                  onClick={() => setShown((s) => { const n = new Set(s); if (on) n.delete(key); else n.add(key); return n; })}>{on ? "Hide transcript" : "Show transcript"}</Button>
                {on && <p className="tw:m-0 tw:mt-1 tw:whitespace-pre-wrap tw:break-words">{String(r.transcript ?? "")}</p>}
              </div>
            );
          }) : (
            <div className="tw:overflow-x-auto">
              <Table>
                <TableHeader><TableRow><TableHead>Name</TableHead><TableHead>Phone</TableHead><TableHead>Email</TableHead></TableRow></TableHeader>
                <TableBody>{rows.map((r, i) => (
                  <TableRow key={r.customer_id ?? i}>
                    <TableCell className="tw:whitespace-normal">{r.name || "No name"}</TableCell>
                    <TableCell>{phoneLast4(r.phone) || <EmptyValue label="None" />}</TableCell>
                    <TableCell className="tw:whitespace-normal tw:break-all">{r.email || <EmptyValue label="None" />}</TableCell>
                  </TableRow>))}</TableBody>
              </Table>
              <p className="tw:m-0 tw:mt-2 tw:text-xs tw:text-muted-foreground">Phone numbers show only their last 4 digits.</p>
            </div>
          )}
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <span className="tw:text-xs tw:text-muted-foreground">At most {ACCESS_PAGE} at a time.</span>
          {offset > 0 && <Button variant="outline" size="sm" className={TAP} onClick={() => turn(Math.max(0, offset - ACCESS_PAGE))}>Previous {ACCESS_PAGE}</Button>}
          {page.state === "ready" && rows.length === ACCESS_PAGE && <Button variant="outline" size="sm" className={TAP} onClick={() => turn(offset + ACCESS_PAGE)}>Next {ACCESS_PAGE}</Button>}
        </div>
      </CardContent>
    </Card>
  );
}
