// Tasks: one page with one title and tabs (D-352, ARCHITECTURE 18.4b). Mine, Due today, All and Done are lists of /app/tasks;
// Follow through keeps /app/follow. Staff finish their own tasks and those nobody has, never someone else's (D-231, D-361).
import { useEffect, useRef, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { useRoster } from "../BusinessLeads";
import { PAGE_SIZE, explain, loadPeople, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { receptionistName as receptionistOf } from "../receptionistName";
import { PageRow } from "../calls/parts";
const CARD = "tw:gap-4";
import { mayWorkOn } from "../crm/assignee";
import { taskTitle } from "../crm/taskTitle";
import { allRows } from "../home/useCard";
import { keepaliveReady, sendKeepalive } from "../navigation/keepalive";
import { SwipeRow, usePendingViews } from "../navigation/PhoneNav";
import { usePhoneUi } from "../navigation/phoneContext";
import { createPendingStore, deferChange, pendingToastText, undoAll } from "../navigation/phoneHelpers";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { navigate, usePlace } from "../router";
import { supabase } from "../supabase";
import { FollowThrough } from "./FollowThrough";
import { DuplicateDetails, NewTaskModal, TaskDetails, incomingName } from "./TaskPanel";
import { TABS, listOf, startTab, tabHref, tabIn, taskBadge, taskDue, taskLine } from "./tasksModel";

const EMPTY = {
  mine: ["Nothing is assigned to you", "Tasks someone gives you show here."],
  today: ["Nothing is due today", "Tasks due today, and any that are late, show here."],
  all: ["All caught up", "Zella Voice adds tasks when a lead needs contacting, a quote is open or a booking needs rearranging."],
  done: ["Nothing done yet", "Finished tasks are kept here."],
};

export function TasksSection({ page, workspace, base, can, types, refreshKey, onNotice, onOpenPerson, onChanged, onGo }) {
  const tz = workspace.timezone;
  const { search } = usePlace();
  const stopped = useStopped();   // the failed payment stop: no task can be added or changed (R12b)
  const canWrite = workspace.role !== "viewer" && !stopped;
  const mine = (t) => mayWorkOn(workspace, t.assigned_to, { nobody: true });   // staff: never someone else's task (D-231)
  const receptionist = receptionistOf(workspace);
  const roster = useRoster(workspace);
  const ui = usePhoneUi();
  const [adding, setAdding] = useState(false);
  const [open, setOpen] = useState(null);
  const [review, setReview] = useState(null);
  const [at, setAt] = useState({ tab: null, page: 0 });
  const box = useRef(null);
  // the app keeps the waiting changes (navigation/PhoneNav.jsx usePendingStore): leaving Tasks neither sends them early
  // nor loses their Undo; a page outside the app (no store given) keeps its own
  const [ownStore] = useState(createPendingStore);
  const store = ui.pending ?? ownStore;

  // every open task, so no list is cut short and the counts are whole
  const todo = useLoad(async () => {
    // every read notes the quick changes already settled when it starts; once its data is on screen (the effect below),
    // exactly those give way
    const settledBefore = store.settledSnapshot();
    const rows = await allRows((from, to) => supabase.from("crm_tasks").select("*").eq("business_id", workspace.id).eq("status", "open").order("due_at", { ascending: true, nullsFirst: false }).order("id").range(from, to));
    return { rows, settledBefore, start: startTab(rows, workspace) };
  }, [workspace.id, refreshKey]);
  // a task sent while this page is open stays hidden until the list has been read fresh: a failed refresh would
  // otherwise bring the completed or dismissed task back next to the error
  const views = usePendingViews(store, () => { todo.reload(); }, "tasks");
  useEffect(() => { if (todo.data?.settledBefore) store.clearSettledSnapshot(todo.data.settledBefore, "tasks"); }, [todo.data, store]);
  useEffect(() => (store === ownStore ? () => { ownStore.flushAll(); } : undefined), [store, ownStore]);
  // which list opens first is decided once, by the first read that works
  const [start, setStart] = useState(null);
  if (start === null && todo.data) setStart(todo.data.start);

  const tab = tabIn(page, search, start ?? "all");
  const wanted = at.tab === tab ? at.page : 0;
  const done = useLoad(async () => {
    if (tab !== "done") return null;
    const { data, count, error } = await supabase.from("crm_tasks").select("*", { count: "exact" }).eq("business_id", workspace.id).neq("status", "open")
      .order("completed_at", { ascending: false, nullsFirst: false }).order("id").range(wanted * PAGE_SIZE, (wanted + 1) * PAGE_SIZE - 1);
    if (error) throw error;
    return { page: wanted, rows: data, total: count ?? data.length };
  }, [workspace.id, refreshKey, tab === "done", wanted, todo.data]);
  const dups = useLoad(async () => {
    const { data, count, error } = await supabase.from("duplicate_reviews").select("*", { count: "exact" }).eq("business_id", workspace.id).eq("status", "open").order("created_at", { ascending: false }).limit(50);
    if (error) throw error;
    return { rows: data, total: count ?? data.length, people: await loadPeople(data.map((d) => d.customer_id)) };
  }, [workspace.id, refreshKey]);

  const counted = Boolean(todo.data);
  // on a phone the open tab is brought into view, again once the counts have made the row wider
  useEffect(() => { box.current?.querySelector('[role="tab"][aria-selected="true"]')?.scrollIntoView({ block: "nearest", inline: "center" }); }, [tab, counted]);

  const openTasks = (todo.data?.rows ?? []).filter((t) => !views.get(t.id)?.hidden);
  const lists = Object.fromEntries(["mine", "today", "all"].map((k) => [k, listOf(k, openTasks, { me: workspace.user_id, tz })]));
  const source = tab === "done" ? done : todo;
  const ready = tab === "done" ? done.data?.page === wanted : Boolean(todo.data);
  const list = lists[tab] ?? [];
  const pageNo = tab === "done" ? wanted : Math.min(wanted, Math.max(0, Math.ceil(list.length / PAGE_SIZE) - 1));
  const shown = !ready ? [] : tab === "done" ? done.data.rows : list.slice(pageNo * PAGE_SIZE, (pageNo + 1) * PAGE_SIZE);
  const total = tab === "done" ? done.data?.total ?? 0 : list.length;
  const ids = [...new Set(shown.map((t) => t.customer_id).filter(Boolean))].sort();
  const people = useLoad(() => loadPeople(ids), [ids.join(",")]);
  const personOf = (t) => people.data?.[t.customer_id];
  const turn = (n) => setAt({ tab, page: n });
  const reload = () => { todo.reload(); dups.reload(); };
  const saved = (message) => { onNotice(message); reload(); onChanged?.(); };

  // done, or dismissed (cancel): both leave the list at once with Undo and are sent once the Undo window has passed, so Undo
  // never needs to reopen anything; if sending fails the task comes back (approved for phones 25 Nov 2026, P19)
  function quickDone(t, cancel = false) {
    if (store.has(t.id)) return;
    const args = cancel ? { p_task_id: t.id, p_cancel: true } : { p_task_id: t.id };
    const change = deferChange({
      commit: async () => {
        const { error: failure } = await supabase.rpc("zella_complete_task", args);
        if (failure) throw failure;
        store.succeed(t.id);
        onChanged?.();
      },
      revert: () => store.rollback(t.id),   // this change only: an earlier settled one stays until a read acknowledges it
      beacon: () => sendKeepalive("rpc", "zella_complete_task", args),
      beaconReady: keepaliveReady,
      onError: (err) => ui.toast(`Couldn't ${cancel ? "dismiss it" : "mark it done"}, so it's back on the list. ${explain(err)}`),
    });
    // the keyboard goes on with the next task, not back to the top of the page
    const next = shown[shown.findIndex((x) => x.id === t.id) + 1]?.id ?? shown[shown.findIndex((x) => x.id === t.id) - 1]?.id;
    store.add(t.id, change, { hidden: true });
    ui.toast(pendingToastText(cancel ? "Task dismissed" : "Task marked done", store.waiting()), { undo: () => undoAll(store.changes()) });
    setTimeout(() => { if (document.activeElement === document.body) (box.current?.querySelector(`[data-task="${next}"]`) ?? box.current?.querySelector('[role="tab"][aria-selected="true"]'))?.focus({ preventScroll: true }); }, 0);
  }

  const [emptyTitle, emptyText] = EMPTY[tab] ?? [];
  const others = tab === "mine" ? lists.all.filter((t) => !t.assigned_to).length : 0;
  const count = { mine: lists.mine.length, today: lists.today.length, all: lists.all.length };
  return (
    <div ref={box}>
      <Tabs value={tab} onValueChange={(id) => navigate(tabHref(base, id))} activationMode="manual" className="zv tw:gap-6">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
          <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Tasks</h1><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Follow ups, to dos and what holds work up</p></div>
          {canWrite && <Button data-pn-page-action onClick={() => setAdding(true)}><Icon name="add" size="sm" />Add task</Button>}
        </div>
        <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
          <div className="tw:overflow-x-auto tw:p-4">
            <TabsList aria-label="Tasks" className="tw:h-auto!">
              {TABS.filter(([id]) => can(id === "follow" ? "follow" : "tasks")).map(([id, label]) => (
                <TabsTrigger key={id} value={id} className="tw:min-h-9 tw:pointer-coarse:min-h-[var(--zella-tap-min)]">{label}{todo.data && count[id] > 0 && <Badge variant="secondary" className="tw:tabular-nums">{count[id]}</Badge>}</TabsTrigger>
              ))}
            </TabsList>
          </div>
          <TabsContent value={tab} className="tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset">
            {tab === "follow" ? <FollowThrough workspace={workspace} types={types} refreshKey={refreshKey} can={can} onGo={onGo} /> : (
              <>
                {(source.error && ready) || people.error || (stopped && workspace.role !== "viewer") ? (
                  <div className="tw:flex tw:flex-col tw:gap-3 tw:px-4 tw:pb-4">
                    {stopped && workspace.role !== "viewer" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{PAYMENT_STOP_READ_ONLY}</p>}
                    {source.error && ready && <Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={source.reload}>Try again</Button>}>{source.error}</Notice>}
                    {people.error && <Notice tone="warning" icon="person" role="alert" title="The names didn't load" action={<Button variant="outline" onClick={people.reload}>Try again</Button>}>The tasks below are right; who they are about is missing.</Notice>}
                  </div>
                ) : null}
                <div className="tw:border-t tw:border-border" aria-busy={source.loading}>
                  {!ready ? (source.error ? <StateView state="error" title="The tasks didn't load" detail={source.error} onRetry={source.reload} retrying={source.loading} /> : <div className="tw:px-4"><StateView state="loading" rows={5} /></div>)
                    : !shown.length ? (
                      <div className="tw:flex tw:flex-col tw:items-center tw:pb-8"><StateView state="empty" title={emptyTitle} detail={emptyText} />
                        {others > 0 && <Button variant="outline" onClick={() => navigate(tabHref(base, "all"))}>See {others === 1 ? "1 task" : `${others} tasks`} nobody has yet</Button>}</div>
                    ) : (
                      <>
                        {ui.phone && tab !== "done" && canWrite && <p className="pn-hint tw:px-4 tw:pt-3"><Icon name="swipe_left" />Swipe a task left to call back or mark it done</p>}
                        <ul className={ui.phone ? "pn-swipes tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0" : "tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0"}>
                          {shown.map((t) => {
                            const isOpen = t.status === "open", person = personOf(t), title = taskTitle(t.title), badge = taskBadge(t, tz);
                            const writable = isOpen && canWrite && mine(t);
                            const row = (
                              <div className="tw:relative tw:flex tw:min-h-16 tw:items-center tw:gap-3 tw:bg-card tw:px-4 tw:py-3">
                                {writable ? <Checkbox checked={false} onCheckedChange={() => quickDone(t)} aria-label={`Mark "${title}" done`} className="tw:z-10 tw:size-5" /> : <span aria-hidden="true" className="tw:grid tw:size-5 tw:shrink-0 tw:place-items-center tw:text-muted-foreground">{t.status === "done" && <Icon name="check" size="sm" />}</span>}
                                <span className="tw:min-w-0 tw:flex-1">
                                  <button type="button" data-task={t.id} aria-haspopup="dialog" onClick={() => setOpen(t)} className="tw:block tw:w-full tw:scroll-mb-24 tw:bg-transparent tw:p-0 tw:text-left tw:text-sm tw:font-medium tw:break-words tw:outline-none tw:after:absolute tw:after:inset-0 tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring tw:focus-visible:after:ring-inset">{title}</button>
                                  <span className="tw:block tw:text-sm tw:text-muted-foreground">{taskLine(t, { person: personName(person), receptionist, nameOf: roster.nameOf })}</span>
                                </span>
                                <span className="tw:flex tw:shrink-0 tw:flex-col tw:items-end tw:gap-1"><StatusBadge tone={badge.tone}>{badge.label}</StatusBadge><span className="tw:text-xs tw:text-muted-foreground">{taskDue(t, tz)}</span></span>
                              </div>
                            );
                            if (!ui.phone) return <li key={t.id}>{row}</li>;
                            const callable = isOpen && person?.phone && !person.do_not_call && !person.do_not_contact;
                            return (
                              <SwipeRow key={t.id} className="tw:relative" actions={[
                                callable && { key: "call", label: "Call back", icon: "phone_callback", tone: "call", href: `tel:${person.phone}` },
                                writable && { key: "done", label: "Done", icon: "check", tone: "done", onClick: () => quickDone(t) },
                              ].filter(Boolean)}>{row}</SwipeRow>
                            );
                          })}
                        </ul>
                        <PageRow page={pageNo} total={total} shown={shown.length} size={PAGE_SIZE} hasNext={(pageNo + 1) * PAGE_SIZE < total} busy={source.loading} onPrev={() => turn(pageNo - 1)} onNext={() => turn(pageNo + 1)} noun="task" />
                      </>
                    )}
                </div>
              </>
            )}
          </TabsContent>
        </Card>
        {["mine", "today", "all"].includes(tab) && dups.error && <Notice tone="warning" icon="group" role="alert" title="Possible duplicates didn't load" action={<Button variant="outline" onClick={dups.reload}>Try again</Button>}>{dups.error}</Notice>}
        {["mine", "today", "all"].includes(tab) && dups.data?.rows.length > 0 && (
          <Card className={CARD}>
            <CardHeader><CardTitle>Possible duplicates</CardTitle><CardDescription>{receptionist} found {dups.data.total === 1 ? "a match" : `${dups.data.total} matches`} that may be the same person. You decide.{dups.data.total > dups.data.rows.length ? ` The newest ${dups.data.rows.length} are here.` : ""}</CardDescription></CardHeader>
            <CardContent>
              <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">
                {dups.data.rows.map((d) => {
                  const known = personName(dups.data.people[d.customer_id]) ?? "Unnamed", fresh = incomingName(d) ?? "Unnamed";
                  return <li key={d.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3"><p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:basis-48 tw:text-sm"><span className="tw:font-medium">{taskTitle(fresh)}</span> may be <span className="tw:font-medium">{taskTitle(known)}</span></p><Button variant="outline" aria-haspopup="dialog" aria-label={`Compare ${taskTitle(fresh)} and ${taskTitle(known)}`} onClick={() => setReview(d)}>Compare</Button></li>;
                })}
              </ul>
            </CardContent>
          </Card>
        )}
      </Tabs>
      {adding && <NewTaskModal workspace={workspace} onClose={() => setAdding(false)} onSaved={(m) => { setAdding(false); saved(m); }} />}
      {open && <TaskDetails task={open} person={personOf(open)} tz={tz} receptionist={receptionist} nameOf={roster.nameOf} role={workspace.role} stopped={stopped} mayChange={open.status === "open" && canWrite && mine(open)} onDone={quickDone} onOpenPerson={onOpenPerson} onClose={() => setOpen(null)} />}
      {review && <DuplicateDetails review={review} existing={dups.data?.people[review.customer_id]} mayChange={canWrite} onClose={() => setReview(null)} onSaved={(m) => { setReview(null); saved(m); }} />}
    </div>
  );
}
