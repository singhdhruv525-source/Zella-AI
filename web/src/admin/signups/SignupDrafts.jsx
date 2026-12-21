// The Signups page's Drafts tab (D-348; the owner approved the mock-up, KitSignupDrafts chat-drafts-list): every
// business that has started signing up and not sent it for review yet, open chats first. Built from the shadcn UI Kit's
// list pattern (filter tabs with a select on a phone, a card over the table, stacked rows on a phone). The server masks
// the email and sends no phone number; /signups/draft-<id> opens "Continue this signup".
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Empty, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { navigate } from "../../router";
import { viewerZone } from "../../lib/time";
import { usTime } from "../../signup/signupModel";
import { EMPTY } from "../../lib/format";
import { DRAFT_EMPTY, DRAFT_FILTERS, chatChip, draftChips, draftFilterOf, draftPath, draftRefusal, stepWords } from "./drafts.js";
import { pageState } from "./signups.js";
import { listDrafts } from "./draftsApi.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";


function StepProgress({ step }) {
  const words = stepWords(step);
  if (!words) return <span aria-label="Not started">{EMPTY}</span>;
  return (
    <div className="tw:grid tw:min-w-[160px] tw:gap-1">
      <span className="tw:text-sm">{words}</span>
      <Progress value={(Number(step.n) / Number(step.of || 9)) * 100} aria-label={words} className="tw:h-1.5" />
    </div>
  );
}

function Chips({ row, zone }) {
  const chat = chatChip(row.chat);
  const chips = draftChips(row, zone);
  if (!chat && !chips.length) return <span aria-label="No status">{EMPTY}</span>;
  return (
    <div className="tw:flex tw:flex-wrap tw:gap-1">
      {chat ? <StatusBadge tone={chat.tone}><Icon name="chat" size="sm" />{chat.label}</StatusBadge> : null}
      {chips.map((c) => <StatusBadge key={c.label} tone={c.tone}>{c.label}</StatusBadge>)}
    </div>
  );
}

function Counts({ counts }) {
  const cells = [["Drafts", counts?.all], ["Open chats", counts?.chat], ["Card held, not submitted", counts?.held], ["Not paid", counts?.not_paid, "Removed 30 days after the last change"]];
  return (
    <div className="tw:mb-4 tw:grid tw:grid-cols-2 tw:gap-4 tw:sm:grid-cols-4">
      {cells.map(([label, v, sub]) => (
        <Card key={label} className="tw:gap-1 tw:py-4">
          <CardContent>
            <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
            <div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v ?? <span aria-label="Not available">{EMPTY}</span>}</div>
            {sub ? <div className="tw:text-xs tw:text-muted-foreground">{sub}</div> : null}
          </CardContent>
        </Card>
      ))}
    </div>
  );
}

export function SignupDrafts() {
  const [filter, setFilter] = useState(() => draftFilterOf(new URLSearchParams(window.location.search).get("draft")));
  const [search, setSearch] = useState("");
  const [query, setQuery] = useState("");
  const [answer, setAnswer] = useState(null);
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(true);
  const [tick, setTick] = useState(0);
  const request = useRef(0);

  useEffect(() => { const t = setTimeout(() => setQuery(search.trim()), 300); return () => clearTimeout(t); }, [search]);
  useEffect(() => {
    const mine = ++request.current;
    setLoading(true); setError(null);
    listDrafts(filter, query).then((a) => { if (mine === request.current) { setAnswer(a); setLoading(false); } })
      .catch((e) => { if (mine === request.current) { setError(e); setLoading(false); } });
  }, [filter, query, tick]);
  const retry = useCallback(() => setTick((n) => n + 1), []);
  const pick = (key) => { setAnswer(null); setFilter(draftFilterOf(key)); };

  const state = pageState({ answer, error, loading });
  const rows = answer?.rows ?? [];
  const zone = viewerZone();
  const open = (r) => navigate(draftPath(r.id));
  if (state === "denied") {
    return <Card><CardContent><StateView state="denied" title="You can't see signup drafts" detail="Drafts are for Zella Voice owners and support staff. Ask a Zella Voice owner if you need it." /></CardContent></Card>;
  }
  return (
    <>
      <Counts counts={answer?.counts} />
      <Card>
        <CardContent className="tw:grid tw:gap-4">
          <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
            <Tabs value={filter} onValueChange={pick} className="tw:hidden tw:md:flex">
              <TabsList>{DRAFT_FILTERS.map((f) => <TabsTrigger key={f.key} value={f.key} className={TAP}>{f.label}</TabsTrigger>)}</TabsList>
            </Tabs>
            <NativeSelect value={filter} onChange={(e) => pick(e.target.value)} aria-label="Show" className="tw:md:hidden">
              {DRAFT_FILTERS.map((f) => <NativeSelectOption key={f.key} value={f.key}>{f.label}</NativeSelectOption>)}
            </NativeSelect>
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              <Input aria-label="Search drafts by business name" placeholder="Search by business name" maxLength={80} value={search} onChange={(e) => setSearch(e.target.value)} className="tw:h-11 tw:w-full tw:sm:w-[240px]" />
              <Button variant="outline" className={TAP} onClick={retry} disabled={loading}><Icon name="refresh" size="sm" />Refresh</Button>
            </div>
          </div>
          {state === "loading" ? (
            <div role="status" aria-label="Loading drafts" className="tw:grid tw:gap-3">{[0, 1, 2].map((i) => <Skeleton key={i} className="tw:h-14 tw:w-full" />)}</div>
          ) : state === "error" ? (
            <StateView state="error" title="We couldn't load the drafts" detail={draftRefusal(error)} onRetry={retry} retrying={loading} />
          ) : state === "empty" ? (
            <Empty>
              <EmptyHeader>
                <EmptyMedia variant="icon"><Icon name="edit_note" /></EmptyMedia>
                <EmptyTitle>{query ? "No drafts match" : DRAFT_EMPTY[filter][0]}</EmptyTitle>
                <EmptyDescription>{query ? "Try another business name." : DRAFT_EMPTY[filter][1]}</EmptyDescription>
              </EmptyHeader>
            </Empty>
          ) : (
            <>
              {state === "stale" ? <StateView state="stale" detail={draftRefusal(error)} onRetry={retry} retrying={loading} /> : null}
              <div className="tw:hidden tw:md:block">
                <Table>
                  <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Email</TableHead><TableHead>Reached</TableHead><TableHead>Last active</TableHead><TableHead>Status</TableHead><TableHead><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
                  <TableBody>
                    {rows.map((r) => (
                      <TableRow key={r.id}>
                        <TableCell><div className="tw:font-medium">{r.business_name ?? <span className="tw:text-muted-foreground">Not named yet</span>}</div><div className="tw:text-sm tw:text-muted-foreground">{r.industry ?? EMPTY}</div></TableCell>
                        <TableCell>{r.email_masked ?? EMPTY}</TableCell>
                        <TableCell><StepProgress step={r.step} /></TableCell>
                        <TableCell>{usTime(r.last_active_at, zone) ?? EMPTY}</TableCell>
                        <TableCell><Chips row={r} zone={zone} /></TableCell>
                        <TableCell className="tw:text-right"><Button variant={r.chat?.status === "waiting" ? "default" : "outline"} className={TAP} onClick={() => open(r)} aria-label={`Continue ${r.business_name ?? "this signup"}`}>Continue</Button></TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              </div>
              <ul className="tw:m-0 tw:grid tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:md:hidden">
                {rows.map((r) => (
                  <li key={r.id} className="tw:grid tw:gap-2 tw:py-3">
                    <div><div className="tw:font-medium">{r.business_name ?? "Not named yet"}</div><div className="tw:text-sm tw:text-muted-foreground">{[r.email_masked, usTime(r.last_active_at, zone)].filter(Boolean).join(", ")}</div></div>
                    <StepProgress step={r.step} />
                    <Chips row={r} zone={zone} />
                    <Button variant={r.chat?.status === "waiting" ? "default" : "outline"} className={TAP} onClick={() => open(r)}>Continue</Button>
                  </li>
                ))}
              </ul>
              {answer?.more ? <p className="tw:m-0 tw:text-center tw:text-sm tw:text-muted-foreground">Showing the first {rows.length}. Search by business name to find another.</p> : null}
            </>
          )}
        </CardContent>
      </Card>
    </>
  );
}
