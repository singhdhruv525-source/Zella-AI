import { useCallback, useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { friendlyError } from "./admin/adminOps";
import { ListFooter, ListMessage } from "./admin/VerificationKit.jsx";
import { kindLabel, matchesMissing, missingFooter, stageWord } from "./admin/verification.js";
import { documentRequestNotice, nextRedrawMs, requestWaitHours } from "./businessLifecycle";
import { formatInstant, viewerZone } from "./lib/time";

// Verification > Missing documents (UI-11): businesses that haven't sent a required document yet, including ones
// already live ("Live without documents"), and Request documents. The request is audited; the email to the owner (S4)
// is queued in the platform outbox when it is installed and goes out only once email sending is live.
// Laid out as the Verification page's table (admin/VerificationKit.jsx, the kit's Orders page). query and kind: the
// page's search and document kind filter, applied to this list (it is loaded whole, so they search all of it).

const when = (v) => (v ? formatInstant(v, viewerZone(), { label: true }) : "Never");   // the viewer's zone, labelled (AA23)

export default function MissingDocuments({ onOpenBusiness, refreshKey = 0, query = "", kind = "", onClear }) {
  const [data, setData] = useState(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  const [notice, setNotice] = useState("");
  const [busy, setBusy] = useState("");
  const inFlight = useRef(false);
  const [now, setNow] = useState(() => Date.now());
  // only the latest load is applied: an older one that answers after a newer one (or after leaving) is dropped
  const loads = useRef(0);
  useEffect(() => () => { loads.current += 1; }, []);
  const load = useCallback(async () => {
    const ticket = ++loads.current;
    setError(""); setLoading(true);
    try {
      const fresh = await callOwnerFunction("documents_missing");
      if (ticket === loads.current) { setData(fresh); setNow(Date.now()); }   // waits read against the time of the load
    } catch (err) { if (ticket === loads.current) { setData(null); setError(friendlyError(err)); } }
    finally { if (ticket === loads.current) setLoading(false); }
  }, []);
  useEffect(() => { load(); }, [load, refreshKey]);   // the page's Refresh reloads this list too
  // the wait shown on a row ends on its own: the page redraws when the earliest wait is over
  useEffect(() => {
    const ms = nextRedrawMs(data?.rows, data?.cooldownHours ?? 24, now);
    if (ms === null) return undefined;
    const t = setTimeout(() => setNow(Date.now()), ms);
    return () => clearTimeout(t);
  }, [data, now]);

  async function ask(b) {
    if (inFlight.current) return;
    inFlight.current = true; setBusy(b.id); setError(""); setNotice("");
    try {
      const r = await callOwnerFunction("document_request", { businessId: b.id });
      setNotice(documentRequestNotice(r));
      await load();
    } catch (err) { setError(friendlyError(err)); }
    finally { inFlight.current = false; setBusy(""); }
  }

  const rows = data?.rows ?? [];
  const filtering = Boolean(String(query).trim() || kind);
  const visible = rows.filter((b) => matchesMissing(b, { query, kind }));
  return (
    <>
      {/* a request that failed, or what a request did, above the list it changed */}
      {((error && data) || notice) && (
        <div className="tw:flex tw:flex-col tw:gap-3 tw:px-5 tw:py-4">
          {error && data && <Notice tone="warning" icon="error" role="alert">{error}</Notice>}
          {notice && <Notice icon="mail">{notice}</Notice>}
        </div>
      )}
      {!data ? (error ? <StateView state="error" title="Missing documents didn't load" detail={error} onRetry={load} retrying={loading} /> : <StateView state="loading" rows={5} />)
        : data.available === false ? <ListMessage icon="cloud_off" title="Document storage isn't set up yet" detail="Businesses that still need a document appear here once it is." />
        : !rows.length ? <ListMessage icon="task_alt" title="Every business has its required documents" detail="A business still missing its registration or the owner's photo ID appears here." />
        : !visible.length ? (
          <ListMessage icon="search_off" title="No businesses match" detail="Try another search or document kind, or clear them."
            action={onClear ? <Button type="button" variant="outline" className="tw:mt-2" onClick={onClear}>Clear search and filters</Button> : null} />
        ) : (
          <Table className="tw:table-fixed tw:text-base">
            <TableHeader className="tw:[&_th]:h-11 tw:[&_th]:text-sm tw:[&_th]:font-medium tw:[&_th]:text-muted-foreground">
              <TableRow className="tw:hover:bg-transparent">
                <TableHead className="tw:ps-5">Business</TableHead>
                <TableHead>Still needed</TableHead>
                <TableHead className="tw:hidden tw:w-[200px] tw:md:table-cell">Last requested</TableHead>
                <TableHead className="tw:w-[112px] tw:pe-3 tw:sm:w-[190px]"><span className="tw:sr-only">Actions</span></TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {visible.map((b) => {
                const wait = requestWaitHours(b.last_requested_at, data.cooldownHours, now);
                return (
                  <TableRow key={b.id} data-business={b.id}>
                    <TableCell className="tw:py-3 tw:ps-5 tw:align-top tw:whitespace-normal">
                      <button type="button" className="tw:rounded-[var(--zella-radius-control)] tw:text-left tw:font-medium tw:underline-offset-4 tw:outline-none tw:[overflow-wrap:anywhere] tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:pointer-coarse:min-h-[var(--zella-tap-min)]"
                        onClick={() => onOpenBusiness(b.id)}>{b.name}</button>
                      <div className="tw:text-sm tw:text-muted-foreground">
                        {b.live ? <StatusBadge tone="danger" className="tw:max-w-full tw:whitespace-normal">Live without documents</StatusBadge> : stageWord(b.onboarding_status) || "Stage not known"}
                      </div>
                      {/* on a phone, Last requested folds under the business */}
                      <div className="tw:mt-1 tw:text-sm tw:text-muted-foreground tw:md:hidden">{b.last_requested_at ? `Last asked ${when(b.last_requested_at)}` : "Not asked yet"}</div>
                    </TableCell>
                    <TableCell className="tw:py-3 tw:align-top tw:whitespace-normal">{(b.missing ?? []).map(kindLabel).join(", ")}</TableCell>
                    <TableCell className="tw:hidden tw:py-3 tw:align-top tw:whitespace-normal tw:md:table-cell">{when(b.last_requested_at)}</TableCell>
                    <TableCell className="tw:py-3 tw:pe-3 tw:text-end tw:align-top tw:whitespace-normal">
                      {/* once a day per business: the server refuses sooner, and the row says when it can be asked again */}
                      {wait > 0 ? (
                        <span className="tw:text-sm tw:text-muted-foreground">Asked recently. {`You can ask again in ${wait} ${wait === 1 ? "hour" : "hours"}.`}</span>
                      ) : (
                        <Button type="button" variant="outline" size="sm" disabled={Boolean(busy)} onClick={() => ask(b)} aria-label={busy === b.id ? undefined : `Request documents from ${b.name}`}>
                          {busy === b.id ? "Requesting…" : <><span className="tw:sm:hidden">Request</span><span className="tw:hidden tw:sm:inline">Request documents</span></>}
                        </Button>
                      )}
                    </TableCell>
                  </TableRow>
                );
              })}
            </TableBody>
          </Table>
        )}
      {data && rows.length > 0 && visible.length > 0 && <ListFooter text={missingFooter({ count: rows.length, shown: visible.length, filtering })} />}
    </>
  );
}
