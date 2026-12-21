// Businesses, Signups (/signups; owner, 21 Dec 2026, D-348 layout: "there be a new Signups option that should be part of
// Business; whoever tries to signup comes there, then it will automatically show in business list"; mock-ups
// signups2-list and signups2-list-approved). One list of everyone who started signing up, in the Businesses list's
// table style, with status tabs: In progress, Waiting for review, Changes asked, Approved (now in All businesses),
// Declined, Removed and All. Search by name or email; emails masked by the server, never a phone number. The rows come
// from zella_admin_signups (sql/zella_signup_drafts.sql), a page at a time; /signups/<id> opens one signup with the
// business page's look (SignupPage.jsx).
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Empty, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { navigate } from "../../router";
import { EmptyValue } from "../adminOps.jsx";
import { viewerZone } from "../../lib/time";
import { usTime } from "../../signup/signupModel";
import { chatChip } from "./drafts.js";
import { codeOf, planWords, signupRefusal } from "./signups.js";
import { STATUS_TABS, answerFor, bucketBadge, holdWords, listEmpty, pageRange, signupPath, stageWords, statusTabOf, whereWords } from "./signupsList.js";
import { listAllSignups } from "./signupsApi.js";
import { SignupPage } from "./SignupPage.jsx";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";
const PAGE = 25;

export default function SignupsPage({ itemId, tab, onOpenBusiness, onCrumb }) {
  if (itemId) return <SignupPage key={itemId} id={itemId} tab={tab} onOpenBusiness={onOpenBusiness} onCrumb={onCrumb} />;
  return <SignupsList onOpenBusiness={onOpenBusiness} />;
}

function Who({ name, email }) {
  const initials = name ? name.split(/\s+/).slice(0, 2).map((w) => w[0]).join("").toUpperCase() : "?";
  return (
    <div className="tw:flex tw:min-w-0 tw:items-center tw:gap-3">
      <span aria-hidden="true" className="tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:border tw:text-xs tw:text-muted-foreground">{initials}</span>
      <span className="tw:flex tw:min-w-0 tw:flex-col">
        <span className={`tw:truncate tw:font-medium ${name ? "" : "tw:text-muted-foreground"}`}>{name || "Not named yet"}</span>
        <small className="tw:truncate tw:text-sm tw:text-muted-foreground">{email}</small>
      </span>
    </div>
  );
}

function SignupsList({ onOpenBusiness }) {
  const [status, setStatus] = useState(() => statusTabOf(new URLSearchParams(window.location.search).get("show")));
  const [search, setSearch] = useState("");
  const [query, setQuery] = useState("");
  const [offset, setOffset] = useState(0);
  const [answer, setAnswer] = useState(null);
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(true);
  const [tick, setTick] = useState(0);
  const request = useRef(0);

  // the search settles a moment after typing stops; a new search or tab starts at the first page
  useEffect(() => { const t = setTimeout(() => { setQuery(search.trim()); setOffset(0); }, 350); return () => clearTimeout(t); }, [search]);
  // one request guard for every read: an answer for an older tab, search or page is dropped, never shown (the 928 review)
  useEffect(() => {
    const mine = ++request.current;
    setLoading(true); setError(null);
    listAllSignups(status, query, PAGE, offset).then((a) => { if (mine === request.current) { setAnswer({ ...a, asked: { status, query, offset } }); setLoading(false); } })
      .catch((e) => { if (mine === request.current) { setError(e); setLoading(false); } });
  }, [status, query, offset, tick]);
  const retry = useCallback(() => setTick((n) => n + 1), []);
  const pick = (key) => {
    setStatus(key); setOffset(0);
    window.history.replaceState({}, "", key === "all" ? "/signups" : `/signups?show=${key}`);
  };

  const denied = codeOf(error) === "NOT_ALLOWED";
  // only the answer for the current tab, search and page is shown (PR 935, thread 5006758393)
  const shown = answerFor(answer, { status, query, offset });
  const rows = shown?.rows ?? [];
  const counts = shown?.counts ?? {};
  const zone = viewerZone();
  const open = (r) => navigate(signupPath(r.id));
  const approvedTab = status === "approved";
  const [emptyTitle, emptyText] = listEmpty(status, Boolean(query));
  const { first, last } = pageRange(shown);

  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <PageHeader title="Signups" summary="Everyone who started signing up. Once approved, a business moves to All businesses." />
      {denied ? (
        <Card><StateView state="denied" title="You can't see signups" detail="Your role doesn't include businesses. Ask a Zella Voice owner if you need it." /></Card>
      ) : (
        <>
          <nav aria-label="Signup status" className="tw:hidden tw:overflow-x-auto tw:md:block">
            <div className="tw:flex tw:w-max tw:gap-1 tw:border-b">
              {STATUS_TABS.map((t) => (
                <button key={t.key} type="button" aria-current={t.key === status ? "page" : undefined} onClick={() => pick(t.key)}
                  className={`tw:inline-flex tw:h-11 tw:items-center tw:gap-1.5 tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset ${t.key === status ? "tw:border-foreground tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground tw:hover:text-foreground"}`}>
                  {t.label}{typeof counts[t.key] === "number" ? <span className="tw:text-xs tw:tabular-nums">{counts[t.key]}</span> : null}
                </button>
              ))}
            </div>
          </nav>
          {/* the phone picker: hidden as a whole on wider screens (hiding only the select left the kit's arrow showing) */}
          <div className="tw:md:hidden" data-slot="signups-status-picker">
            <NativeSelect value={status} onChange={(e) => pick(e.target.value)} aria-label="Show">
              {STATUS_TABS.map((t) => <NativeSelectOption key={t.key} value={t.key}>{t.label}{typeof counts[t.key] === "number" ? ` (${counts[t.key]})` : ""}</NativeSelectOption>)}
            </NativeSelect>
          </div>
          <Card className="zv tw:gap-0 tw:overflow-clip tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
            <CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:px-5 tw:py-4">
              <div className="tw:flex tw:min-w-0 tw:flex-[1_1_200px] tw:flex-col tw:gap-1">
                <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{STATUS_TABS.find((t) => t.key === status)?.label === "All" ? "All signups" : STATUS_TABS.find((t) => t.key === status)?.label}</h2></CardTitle>
                <CardDescription>{approvedTab ? "These are now businesses. Open them from All businesses." : "Waiting for review first, then by last active. Phone numbers are never shown here."}</CardDescription>
              </div>
              <CardAction className="tw:flex tw:min-w-0 tw:flex-[1_1_240px] tw:flex-wrap tw:items-center tw:justify-end tw:gap-2">
                <label className="tw:relative tw:min-w-0 tw:flex-[1_1_160px] tw:sm:max-w-72">
                  <span className="tw:sr-only">Search signups</span>
                  <Icon name="search" size="sm" className="tw:pointer-events-none tw:absolute tw:top-1/2 tw:left-3 tw:-translate-y-1/2 tw:text-muted-foreground" />
                  <Input value={search} onChange={(e) => setSearch(e.target.value.slice(0, 80))} placeholder="Search name or email" className={`tw:ps-9 ${TAP}`} />
                </label>
                <Button variant="outline" className={TAP} onClick={retry} disabled={loading}><Icon name="refresh" size="sm" />Refresh</Button>
              </CardAction>
            </CardHeader>
            {loading && !shown ? (
              <div role="status" aria-label="Loading signups" className="tw:grid tw:gap-3 tw:px-5 tw:pb-5">{[0, 1, 2].map((i) => <Skeleton key={i} className="tw:h-14 tw:w-full" />)}</div>
            ) : error && !shown ? (
              <div className="tw:px-5 tw:pb-5"><StateView state="error" title="We couldn't load signups" detail={signupRefusal(error)} onRetry={retry} retrying={loading} /></div>
            ) : rows.length === 0 ? (
              <Empty>
                <EmptyHeader>
                  <EmptyMedia variant="icon"><Icon name="how_to_reg" /></EmptyMedia>
                  <EmptyTitle>{emptyTitle}</EmptyTitle>
                  <EmptyDescription>{emptyText}</EmptyDescription>
                </EmptyHeader>
              </Empty>
            ) : (
              <>
                {error ? <div className="tw:px-5 tw:pb-3"><StateView state="stale" detail={signupRefusal(error)} onRetry={retry} retrying={loading} /></div> : null}
                <div className="tw:overflow-x-auto">
                  <Table className="tw:text-base" aria-busy={loading}>
                    <TableHeader className="tw:[&_th]:h-11 tw:[&_th]:text-sm tw:[&_th]:font-medium tw:[&_th]:text-muted-foreground">
                      {approvedTab ? (
                        <TableRow><TableHead className="tw:ps-5">Business</TableHead><TableHead className="tw:hidden tw:md:table-cell">Industry and plan</TableHead><TableHead className="tw:hidden tw:md:table-cell">Approved</TableHead><TableHead>Now in Businesses</TableHead><TableHead className="tw:w-14"><span className="tw:sr-only">Open</span></TableHead></TableRow>
                      ) : (
                        <TableRow><TableHead className="tw:ps-5">Business</TableHead><TableHead className="tw:hidden tw:md:table-cell">Industry and plan</TableHead><TableHead>Where they are</TableHead>
                          <TableHead className="tw:hidden tw:lg:table-cell">Card hold</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Last active</TableHead><TableHead className="tw:hidden tw:xl:table-cell">Help chat</TableHead>
                          <TableHead className="tw:w-14"><span className="tw:sr-only">Open</span></TableHead></TableRow>
                      )}
                    </TableHeader>
                    <TableBody>
                      {rows.map((r) => {
                        const st = bucketBadge(r.bucket);
                        const hold = holdWords(r, zone);
                        const chat = chatChip(r.chat);
                        const about = [r.industry, planWords(r.plan)].filter(Boolean).join(", ") || "No industry or plan yet";
                        if (approvedTab) {
                          const stage = stageWords(r.stage);
                          return (
                            <TableRow key={r.id} onClick={() => open(r)} className="tw:cursor-pointer">
                              {/* on a phone the industry, plan and approval fold under the name, like the other tabs (CodeAnt on PR 935, 5006438713) */}
                              <TableCell className="tw:py-3 tw:ps-5 tw:whitespace-normal">
                                <Who name={r.business_name} email={r.email_masked} />
                                <small className="tw:mt-1 tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">{about}. {whereWords(r, zone)}</small>
                              </TableCell>
                              <TableCell className="tw:hidden tw:whitespace-normal tw:md:table-cell">{about}</TableCell>
                              <TableCell className="tw:hidden tw:text-sm tw:whitespace-normal tw:text-muted-foreground tw:md:table-cell">{whereWords(r, zone)}</TableCell>
                              <TableCell onClick={(e) => e.stopPropagation()}>
                                <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                                  {stage ? <StatusBadge tone={stage.tone}>{stage.label}</StatusBadge> : null}
                                  {onOpenBusiness && r.business_id ? <Button variant="outline" size="sm" className={TAP} onClick={() => onOpenBusiness(r.business_id)}>Open in Businesses<Icon name="arrow_forward" size="sm" /></Button> : null}
                                </div>
                              </TableCell>
                              {/* the row opens the signup by click; this is the same for the keyboard (CodeAnt on PR 935, 5006112940) */}
                              <TableCell className="tw:pe-3 tw:text-end" onClick={(e) => e.stopPropagation()}>
                                <Button variant="ghost" size="icon" className={TAP} aria-label={`Open the signup of ${r.business_name || "this business"}`} onClick={() => open(r)}><Icon name="chevron_right" size="sm" /></Button>
                              </TableCell>
                            </TableRow>
                          );
                        }
                        return (
                          <TableRow key={r.id} onClick={() => open(r)} className="tw:cursor-pointer">
                            <TableCell className="tw:py-3 tw:ps-5 tw:whitespace-normal">
                              <Who name={r.business_name} email={r.email_masked} />
                              <small className="tw:mt-1 tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">{about}</small>
                            </TableCell>
                            <TableCell className="tw:hidden tw:whitespace-normal tw:md:table-cell">{about}</TableCell>
                            <TableCell className="tw:whitespace-normal">
                              <div className="tw:flex tw:flex-col tw:items-start tw:gap-1">
                                <StatusBadge tone={st.tone}>{st.label}</StatusBadge>
                                <span className="tw:max-w-56 tw:text-sm tw:text-muted-foreground">{whereWords(r, zone)}</span>
                                {hold ? <span className="tw:lg:hidden"><StatusBadge tone={hold.tone}>{hold.label}</StatusBadge></span> : null}
                              </div>
                            </TableCell>
                            <TableCell className="tw:hidden tw:lg:table-cell">{hold ? <StatusBadge tone={hold.tone}>{hold.label}</StatusBadge> : <EmptyValue label="No card hold" />}</TableCell>
                            <TableCell className="tw:hidden tw:max-w-32 tw:text-sm tw:whitespace-normal tw:text-muted-foreground tw:lg:table-cell">{usTime(r.last_active_at, zone) ?? <EmptyValue label="Not active yet" />}</TableCell>
                            <TableCell className="tw:hidden tw:xl:table-cell">
                              {chat ? <span className="tw:inline-flex tw:max-w-40 tw:items-start tw:gap-1.5 tw:text-sm tw:whitespace-normal"><Icon name="forum" size="sm" className={chat.tone === "danger" ? "tw:text-[var(--zella-warning)]" : "tw:text-muted-foreground"} />{chat.label}</span> : <EmptyValue label="No open chat" />}
                            </TableCell>
                            <TableCell className="tw:pe-3 tw:text-end" onClick={(e) => e.stopPropagation()}>
                              <Button variant="ghost" size="icon" className={TAP} aria-label={`Open ${r.business_name || "this signup"}`} onClick={() => open(r)}><Icon name="chevron_right" size="sm" /></Button>
                            </TableCell>
                          </TableRow>
                        );
                      })}
                    </TableBody>
                  </Table>
                </div>
              </>
            )}
            <div className="tw:mt-auto tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:px-5 tw:py-3">
              <span className="tw:text-sm tw:text-muted-foreground tw:tabular-nums">{rows.length ? `Showing ${first} to ${last}` : loading ? "Loading signups" : "None shown"}</span>
              <div className="tw:flex tw:items-center tw:gap-1">
                <Button type="button" variant="outline" size="icon" disabled={loading || offset === 0} onClick={() => setOffset((o) => Math.max(0, o - PAGE))} aria-label="Previous page"><Icon name="chevron_left" size="sm" /></Button>
                <Button type="button" variant="outline" size="icon" disabled={loading || !shown?.more} onClick={() => setOffset((o) => o + PAGE)} aria-label="Next page"><Icon name="chevron_right" size="sm" /></Button>
              </div>
            </div>
          </Card>
        </>
      )}
    </section>
  );
}
