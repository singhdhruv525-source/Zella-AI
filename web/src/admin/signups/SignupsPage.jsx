// New signups (/signups), the admin's queue of businesses that signed themselves up and paid (ARCHITECTURE §10.21.13
// step 5; the owner approved the mock-up, 21 Dec 2026, KitSignupAdmin), in three tabs (D-348): Waiting for review,
// Drafts (every business still signing up, SignupDrafts.jsx; /signups/draft-<id> opens DraftContinue.jsx) and
// Decided. Built from the shadcn UI Kit's list pattern
// (tables14: status tabs with a select on a phone, a card over the table, stacked rows on a phone) with four count
// cards on top. The rows come from zella_admin_signup_list one page at a time (keyset: "Show more" asks for the next);
// contact details are masked by the server, and risk flags arrive in words. /signups/<id> opens the review.
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Empty, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { navigate } from "../../router";
import { viewerZone } from "../../lib/time";
import { usTime } from "../../signup/signupModel";
import { EMPTY } from "../../lib/format";
import { EmptyValue } from "../adminOps.jsx";
import { AUTO_BADGE, EMPTY_WORDS, FILTERS, filterOf, holdBadge, mergePage, pageState, planWords, riskWords, signupRefusal, statusBadge, waitBadge } from "./signups.js";
import { listSignups } from "./signupsApi.js";
import { SignupReview } from "./SignupReview.jsx";
import { GROUPS, groupOf } from "./drafts.js";
import { SignupDrafts } from "./SignupDrafts.jsx";
import { DraftContinue } from "./DraftContinue.jsx";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";
const signupPath = (id) => (id ? `/signups/${id}` : "/signups");

function Flags({ list }) {
  const words = riskWords(list);
  if (!words.length) return <EmptyValue label="No risk flags" />;
  return <span className="tw:flex tw:flex-wrap tw:gap-1">{words.map((f) => <StatusBadge key={f} tone="warning">{f}</StatusBadge>)}</span>;
}

function Waiting({ minutes }) {
  const w = waitBadge(minutes);
  return w ? <StatusBadge tone={w.tone}>{w.label}</StatusBadge> : <span aria-label="Not waiting">{EMPTY}</span>;
}

function Counts({ counts }) {
  const longest = counts?.longest_wait_minutes;
  const cells = [
    ["Waiting for review", counts?.waiting], ["Longest wait", typeof longest === "number" ? `${longest} min` : null],
    ["Changes asked", counts?.changes], ["Approved this month", counts?.approved_this_month],
  ];
  return (
    <div className="tw:mb-6 tw:grid tw:grid-cols-2 tw:gap-4 tw:sm:grid-cols-4">
      {cells.map(([label, v]) => (
        <Card key={label} className="tw:gap-1 tw:py-4">
          <CardContent>
            <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
            <div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v ?? <span aria-label="Not available">{EMPTY}</span>}</div>
          </CardContent>
        </Card>
      ))}
    </div>
  );
}

export default function SignupsPage({ itemId, onOpenBusiness }) {
  if (itemId && String(itemId).startsWith("draft-")) {
    const id = String(itemId).slice(6);
    return <DraftContinue key={id} id={id} onBack={() => navigate("/signups?show=drafts")} />;
  }
  if (itemId) return <SignupReview key={itemId} id={itemId} onBack={() => navigate(signupPath(null))} onOpenBusiness={onOpenBusiness} />;
  return <SignupsHome />;
}

// the three tabs; the address keeps the tab (?show=drafts, or one of the queue's filters)
function SignupsHome() {
  const show = new URLSearchParams(window.location.search).get("show");
  const [group, setGroup] = useState(() => groupOf(show));
  const pick = (key) => {
    setGroup(key);
    const g = GROUPS.find((x) => x.key === key);
    window.history.replaceState({}, "", key === "drafts" ? "/signups?show=drafts" : `/signups?show=${g?.filters?.[0] ?? "waiting"}`);
  };
  return (
    <section className="zv">
      <PageHeader title="New signups"
        summary="Every business that signs itself up: drafts while they fill it in, then the review. Nothing goes live and no number is bought until a Zella Voice owner approves." />
      <Tabs value={group} onValueChange={pick} className="tw:mb-4">
        <TabsList>{GROUPS.map((g) => <TabsTrigger key={g.key} value={g.key} className={TAP}>{g.label}</TabsTrigger>)}</TabsList>
      </Tabs>
      {group === "drafts" ? <SignupDrafts /> : <SignupQueue key={group} allowed={GROUPS.find((g) => g.key === group)?.filters} />}
    </section>
  );
}

function SignupQueue({ allowed }) {
  const shown = FILTERS.filter((f) => !allowed || allowed.includes(f.key));
  const first = (key) => (shown.some((f) => f.key === key) ? key : shown[0].key);
  const [filter, setFilter] = useState(() => first(filterOf(new URLSearchParams(window.location.search).get("show"))));
  const [answer, setAnswer] = useState(null);
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(true);
  const [more, setMore] = useState(false);
  const [moreError, setMoreError] = useState("");
  const [tick, setTick] = useState(0);
  const request = useRef(0);

  useEffect(() => {
    const mine = ++request.current;
    setLoading(true); setError(null); setMore(false); setMoreError("");
    listSignups(filter).then((a) => { if (mine === request.current) { setAnswer(a); setLoading(false); } })
      .catch((e) => { if (mine === request.current) { setError(e); setLoading(false); } });
  }, [filter, tick]);
  const retry = useCallback(() => setTick((n) => n + 1), []);
  const pick = (key) => { setAnswer(null); setFilter(first(filterOf(key))); };

  // the same request guard as the list: a page that answers after the tab changed or the list was refreshed belongs to
  // the old list, so it is dropped and never merged in (#928 review)
  async function showMore() {
    if (!answer?.next || more || loading) return;
    const mine = request.current;
    setMore(true); setMoreError("");
    try {
      const a = await listSignups(filter, answer.next);
      if (mine === request.current) setAnswer((was) => mergePage(was, a));
    } catch (e) { if (mine === request.current) setMoreError(signupRefusal(e)); } finally { if (mine === request.current) setMore(false); }
  }

  const state = pageState({ answer, error, loading });
  const rows = answer?.rows ?? [];
  const zone = viewerZone();
  const open = (r) => navigate(signupPath(r.id));
  return (
    <>
      {state === "denied" ? (
        <Card><CardContent><StateView state="denied" title="You can't see new signups" detail="Your role doesn't include businesses. Ask a Zella Voice owner if you need it." /></CardContent></Card>
      ) : (
        <>
          <Counts counts={answer?.counts} />
          <Card>
            <CardContent className="tw:grid tw:gap-4">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
                <Tabs value={filter} onValueChange={pick} className="tw:hidden tw:md:flex">
                  <TabsList>{shown.map((f) => <TabsTrigger key={f.key} value={f.key} className={TAP}>{f.label}</TabsTrigger>)}</TabsList>
                </Tabs>
                <NativeSelect value={filter} onChange={(e) => pick(e.target.value)} aria-label="Show" className="tw:md:hidden">
                  {shown.map((f) => <NativeSelectOption key={f.key} value={f.key}>{f.label}</NativeSelectOption>)}
                </NativeSelect>
                <Button variant="outline" className={TAP} onClick={retry} disabled={loading}><Icon name="refresh" size="sm" />Refresh</Button>
              </div>
              {state === "loading" ? (
                <div role="status" aria-label="Loading signups" className="tw:grid tw:gap-3">{[0, 1, 2].map((i) => <Skeleton key={i} className="tw:h-14 tw:w-full" />)}</div>
              ) : state === "error" ? (
                <StateView state="error" title="We couldn't load new signups" detail={signupRefusal(error)} onRetry={retry} retrying={loading} />
              ) : state === "empty" ? (
                <Empty>
                  <EmptyHeader>
                    <EmptyMedia variant="icon"><Icon name="how_to_reg" /></EmptyMedia>
                    <EmptyTitle>{EMPTY_WORDS[filter][0]}</EmptyTitle>
                    <EmptyDescription>{EMPTY_WORDS[filter][1]}</EmptyDescription>
                  </EmptyHeader>
                </Empty>
              ) : (
                <>
                  {state === "stale" ? <StateView state="stale" detail={signupRefusal(error)} onRetry={retry} retrying={loading} /> : null}
                  <div className="tw:hidden tw:md:block">
                    <Table>
                      <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Plan</TableHead><TableHead>Submitted</TableHead><TableHead>Waiting</TableHead><TableHead>Risk flags</TableHead><TableHead>Status</TableHead><TableHead><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
                      <TableBody>
                        {rows.map((r) => {
                          const st = statusBadge(r.status);
                          return (
                            <TableRow key={r.id}>
                              <TableCell><div className="tw:font-medium">{r.business_name}</div><div className="tw:text-sm tw:text-muted-foreground">{r.industry ?? EMPTY}</div></TableCell>
                              <TableCell>{planWords(r.plan) || EMPTY}</TableCell>
                              <TableCell>{usTime(r.submitted_at, zone) ?? EMPTY}</TableCell>
                              <TableCell><Waiting minutes={r.waiting_minutes} /></TableCell>
                              <TableCell><Flags list={r.risk} /></TableCell>
                              <TableCell><span className="tw:flex tw:flex-wrap tw:gap-1"><StatusBadge tone={st.tone}>{st.label}</StatusBadge>{r.automatic ? <StatusBadge tone={AUTO_BADGE.tone}>{AUTO_BADGE.label}</StatusBadge> : null}
                                {holdBadge(r.hold) && ["submitted", "changes_requested"].includes(r.status) ? <StatusBadge tone={holdBadge(r.hold).tone}>{holdBadge(r.hold).label}</StatusBadge> : null}</span></TableCell>
                              <TableCell className="tw:text-right"><Button variant="outline" className={TAP} onClick={() => open(r)} aria-label={`Review ${r.business_name}`}>Review</Button></TableCell>
                            </TableRow>
                          );
                        })}
                      </TableBody>
                    </Table>
                  </div>
                  <ul className="tw:m-0 tw:grid tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:md:hidden">
                    {rows.map((r) => {
                      const st = statusBadge(r.status);
                      return (
                        <li key={r.id} className="tw:grid tw:gap-2 tw:py-3">
                          <div className="tw:flex tw:items-start tw:justify-between tw:gap-2">
                            <div><div className="tw:font-medium">{r.business_name}</div><div className="tw:text-sm tw:text-muted-foreground">{[r.industry, planWords(r.plan)].filter(Boolean).join(", ")}</div></div>
                            <span className="tw:flex tw:flex-wrap tw:justify-end tw:gap-1"><StatusBadge tone={st.tone}>{st.label}</StatusBadge>{r.automatic ? <StatusBadge tone={AUTO_BADGE.tone}>{AUTO_BADGE.label}</StatusBadge> : null}
                              {holdBadge(r.hold) && ["submitted", "changes_requested"].includes(r.status) ? <StatusBadge tone={holdBadge(r.hold).tone}>{holdBadge(r.hold).label}</StatusBadge> : null}</span>
                          </div>
                          <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><span className="tw:text-sm tw:text-muted-foreground">{usTime(r.submitted_at, zone)}</span>{waitBadge(r.waiting_minutes) ? <Waiting minutes={r.waiting_minutes} /> : null}</div>
                          {riskWords(r.risk).length ? <Flags list={r.risk} /> : null}
                          <Button variant="outline" className={TAP} onClick={() => open(r)}>Review</Button>
                        </li>
                      );
                    })}
                  </ul>
                  {answer?.next ? (
                    <div className="tw:grid tw:justify-items-center tw:gap-2">
                      <Button variant="outline" className={TAP} onClick={showMore} disabled={more}>{more ? "Loading" : "Show more"}</Button>
                      {moreError ? <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{moreError}</p> : null}
                    </div>
                  ) : null}
                </>
              )}
            </CardContent>
          </Card>
        </>
      )}
    </>
  );
}
