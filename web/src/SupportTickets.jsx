// The Support page in the UI Kit (owner, 20 Dec 2026, from the approved mock-up): tickets from businesses, one ticket at
// a time with its conversation, internal notes and support access, and a new ticket. A reply to the business waits 10
// seconds with Undo before it is sent; categories are a fixed list.
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { timeAgo } from "./ownerFormat";
import { friendlyError } from "./admin/adminOps";
import { readTickets } from "./admin/ticketsRead";
import { formatTimeZone } from "./lib/format.js";
import { usePhoneUi } from "./navigation/phoneContext";
import { Skeleton, SwipeRow, usePendingViews } from "./navigation/PhoneNav";
import { BottomSheet } from "./navigation/BottomSheet";
import { createKeyedQueue, createPendingStore, deferChange, panelReplacesPending, pendingToastText, undoAll } from "./navigation/phoneHelpers";
import { keepaliveReady, sendKeepalive } from "./navigation/keepalive";
import { CATEGORIES, PRIORITIES, PRIORITY_TONE, STATUSES, STATUS_TONE, label, ticketTopic } from "./supportLabels";
import { REPLY_UNDO_MS, TAP, replyKey, supportHoursText, ticketMatches } from "./admin/supportKit/supportWords.js";
import { ErrorNote, TicketView } from "./admin/supportKit/TicketView.jsx";
import { NewTicket } from "./admin/supportKit/NewTicket.jsx";

const EMPTY_TICKET = { businessId: "", subject: "", description: "", category: "", priority: "normal" };
const FILTERS = [["active", "Open and in progress"], ["overdue", "Waiting too long"], ...STATUSES, ["all", "All"]];

// refreshRef: given the page's refresh (a promise that settles when the read has finished), for pull to refresh
// startTicket: { key, businessId, subject, description } opens a new ticket filled in (Live chat's "Create ticket from
// this chat", D-342); a new key opens it again
// openTicket: { id } opens that ticket once the list holds it (Operations, Integrations: a business's integration request, D-387). It is read when the page opens, and
// onTicketTaken tells the dashboard it was, so the next visit to Support opens the list again
export default function SupportTickets({ onOpenBusiness, myEmail, refreshRef, statusReset, startTicket, openTicket, onTicketTaken }) {
  // On a phone the list is rows you can swipe (approved 25 Nov 2026, P19 and P20): Assign to yourself or Resolve, shown
  // at once with Undo, and only sent once the Undo window has passed (navigation/phoneHelpers.js deferChange).
  const ui = usePhoneUi();
  // the app keeps the waiting changes (navigation/PhoneNav.jsx usePendingStore), so leaving Support neither sends them
  // early nor loses their Undo; outside the app (no store given) the page keeps its own
  const [ownStore] = useState(createPendingStore);
  const store = ui.pending ?? ownStore;
  // every ticket_update for a ticket goes out in the order it was chosen, one at a time (the server has no version
  // check): a slow detail save can't land after, and overwrite, a later quick Resolve or Assign
  const [writes] = useState(createKeyedQueue);
  const [rowMenu, setRowMenu] = useState(null);
  useEffect(() => (store === ownStore ? () => { ownStore.flushAll(); } : undefined), [store, ownStore]);
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [filter, setFilter] = useState({ status: "active", reset: statusReset });
  const statusFilter = filter.reset === statusReset ? filter.status : "active";
  const setStatusFilter = useCallback((status) => setFilter({ status, reset: statusReset }), [statusReset]);
  const [category, setCategory] = useState("");
  const [selectedId, setSelectedId] = useState(null);
  const [creating, setCreating] = useState(false);
  const [draft, setDraft] = useState(EMPTY_TICKET);
  const [note, setNote] = useState("");
  // the reply being written, for one ticket: switching tickets (or closing) starts a fresh one
  const [reply, setReplyState] = useState({ ticket: null, text: "" });
  // a ticket just created, opened as soon as a regular list holding it arrives (the overdue tab never holds it)
  const [openWhenListed, setOpenWhenListed] = useState(openTicket?.id ?? null);
  const selectTicket = (id) => { setSelectedId(id); setNote(""); setReplyState({ ticket: id, text: "" }); setOpenWhenListed(null); };

  // only the latest load may show its result, so an older refresh can't replace the list read after a reply
  const request = useRef(0);
  // Waiting too long asks the server for the overdue tickets themselves (every waiting ticket is judged there), not
  // a filter of the newest tickets loaded for the other tabs
  const overdueTab = statusFilter === "overdue";
  // resolves true only when this read put fresh tickets on screen (a failed or overtaken read resolves false)
  const load = useCallback(async () => {
    const mine = ++request.current;
    // quick changes already settled when this read starts: once it puts fresh tickets on screen they are in it, so
    // their shown values give way (any read that works, not only the one after the send; never a change settled later)
    const settledBefore = store.settledSnapshot();
    setLoading(true);
    setError("");
    try {
      // an answer without a ticket list throws here: the catch keeps the earlier list and nothing settled is cleared
      const next = readTickets(await callOwnerFunction("tickets_list", overdueTab ? { overdue: true } : {}));
      if (mine !== request.current) return false;
      setData({ ...next, overdueOnly: overdueTab });
      store.clearSettledSnapshot(settledBefore, "support");
      return true;
    } catch (err) {
      if (mine === request.current) setError(friendlyError(err));
      return false;
    } finally {
      if (mine === request.current) setLoading(false);
    }
  }, [overdueTab, store]);

  useEffect(() => {
    load();
  }, [load]);
  useEffect(() => { refreshRef?.(() => load()); return () => refreshRef?.(undefined); }, [refreshRef, load]);
  // a refresh after a change uses the tab shown when it finishes, not the one shown when the change was sent
  const loadRef = useRef(load);
  const overdueRef = useRef(overdueTab);
  useEffect(() => { loadRef.current = load; overdueRef.current = overdueTab; }, [load, overdueTab]);
  // a quick change sent while this page is open: read the list again, then its shown values give way to the real ones
  // (load clears the settled values itself, only after a read that worked: a failed read keeps them)
  const pendingViews = usePendingViews(store, () => { loadRef.current(); }, "support");
  // Opened when a successful regular list holding it arrives. Switching to Waiting too long while the refresh after
  // creating is still running sends the page back once; after that refresh (or if it fails) tabs switch freely.
  const createRefresh = useRef(false);
  useEffect(() => {
    if (!openWhenListed) return;
    if (overdueTab && createRefresh.current) { createRefresh.current = false; setStatusFilter("active"); return; }
    if (!loading && data && data.overdueOnly === false && (data.tickets ?? []).some((t) => t.id === openWhenListed)) {
      setSelectedId(openWhenListed);
      setOpenWhenListed(null);
    }
  }, [openWhenListed, overdueTab, loading, data, setStatusFilter]);
  // a ticket another page asked for: the effect above opens it as soon as the regular list holds it. The list is the newest tickets only, so one it doesn't hold is said
  const asked = useRef(openTicket?.id ?? null);
  useEffect(() => { if (asked.current) onTicketTaken?.(); }, []);   // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (!asked.current || asked.current !== openWhenListed || loading || error || !data || data.overdueOnly !== false) return;
    const listed = (data.tickets ?? []).some((t) => t.id === asked.current);
    asked.current = null;
    if (!listed) ui.toast("That ticket isn't among the newest tickets listed here.");
  }, [openWhenListed, loading, error, data]);   // eslint-disable-line react-hooks/exhaustive-deps
  // reply times are known only once the server says conversations are available
  const timesKnown = data?.conversations === true;

  // the list shown is only ever the answer for this kind of tab (overdue only, or the regular list); until that answer
  // arrives the table says loading or the error, never "No tickets here"
  const listMatches = Boolean(data) && data.overdueOnly === overdueTab;
  // an empty list is "No tickets here" only when the latest read for this tab succeeded and nothing is loading
  const emptyIsCurrent = listMatches && !loading && !error;
  // without reply times the server can't tell which tickets are overdue
  const overdueUnknown = overdueTab && listMatches && !timesKnown;
  const tickets = (listMatches && !overdueUnknown ? data.tickets ?? [] : []).map((t) => (pendingViews.get(t.id) ? { ...t, ...pendingViews.get(t.id) } : t))
    .filter((t) => ticketMatches(t, statusFilter)).filter((t) => !category || t.category === category);
  const selected = data?.tickets?.find((t) => t.id === selectedId) ?? null;

  async function update(payload) {
    // the admin's last explicit choice wins: a quick change still waiting for this ticket is called off when this sets
    // the same field (a status or an assignee); a note leaves it to go ahead
    // compared with the waiting change's own fields, not the row's merged view: an assignee already sent (settled)
    // must not make an assignee only save call off a waiting Resolve
    if (store.has(selectedId) && panelReplacesPending(store.pendingView(selectedId), payload)) store.change(selectedId)?.undo();
    setBusy(true);
    setError("");
    try {
      const id = selectedId;
      await writes.run(id, () => callOwnerFunction("ticket_update", { ticketId: id, ...payload }));
      // clear only the text that was sent; anything typed since stays
      if (payload.note) setNote((current) => (current === payload.note ? "" : current));
      await loadRef.current();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }

  // A reply waits 10 seconds with Undo (owner, 20 Dec 2026), in the app's store of waiting changes: leaving Support
  // keeps its Undo in the message at the bottom and it is still sent by its own timer, never early; closing the tab
  // sends it with a keepalive request (pagehide), and where that can't be done the browser asks first (beforeunload).
  // Undo, or a failed send, puts the words back in the reply box.
  function sendReply(text) {
    const t = selected;
    const key = replyKey(t.id);
    if (store.has(key)) return;
    const restore = () => setReplyState((cur) => (cur.ticket === t.id && !cur.text.trim() ? { ticket: t.id, text } : cur));
    const change = deferChange({
      ms: REPLY_UNDO_MS,
      commit: async () => {
        await writes.run(t.id, () => callOwnerFunction("ticket_update", { ticketId: t.id, reply: text }));
        store.succeed(key);
      },
      revert: () => { store.rollback(key); restore(); },
      beacon: () => sendKeepalive("function", "owner-provision-business", { action: "ticket_update", ticketId: t.id, reply: text }),
      beaconReady: keepaliveReady,
      onError: (err) => ui.toast(`Your reply to ${t.business_name} wasn't sent. ${friendlyError(err)}`),
    });
    store.add(key, change, { replyText: text, replyDeadline: change.deadline });
    setReplyState((cur) => (cur.ticket === t.id && cur.text === text ? { ticket: t.id, text: "" } : cur));
    ui.toast(pendingToastText(`Reply to ${t.business_name} sending in 10 seconds`, store.waiting()), { undo: () => undoAll(store.changes()) });
  }
  const waitingReply = selected && store.has(replyKey(selected.id)) ? store.pendingView(replyKey(selected.id)) : null;

  // The signed in admin in the list of people a ticket can be assigned to.
  const me = (data?.assignees ?? []).find((a) => a.email && myEmail && a.email.toLowerCase() === myEmail.toLowerCase()) ?? null;
  function quickChange(t, kind) {
    // one quick change per ticket at a time (the others are disabled while it waits); never a silent drop
    if (store.has(t.id)) { ui.toast("A change to this ticket is still being saved. Try again in a moment."); return; }
    const resolve = kind === "resolve";
    const shown = resolve ? { status: "resolved" } : { assigned_to: me.id, assignee: me.email };
    const sent = resolve ? { status: "resolved" } : { assignedTo: me.id };
    const change = deferChange({
      commit: async () => {
        await writes.run(t.id, () => callOwnerFunction("ticket_update", { ticketId: t.id, ...sent }));
        store.succeed(t.id);
      },
      revert: () => store.rollback(t.id),   // this change only: an earlier settled one stays until a read acknowledges it
      beacon: () => sendKeepalive("function", "owner-provision-business", { action: "ticket_update", ticketId: t.id, ...sent }),
      beaconReady: keepaliveReady,
      onError: (err) => ui.toast(`Couldn't save that change, so it's back as it was. ${friendlyError(err)}`),
    });
    store.add(t.id, change, shown);
    // one toast whose Undo calls off every change still waiting, so an earlier one never loses its Undo
    ui.toast(pendingToastText(resolve ? "Ticket resolved" : "Ticket assigned to you", store.waiting()), { undo: () => undoAll(store.changes()) });
  }
  // opening a ticket or the new ticket form shows the top of the page (scrolled up only when it is out of view) and
  // moves focus to that view's heading, so focus isn't lost when the control that opened it goes away
  const top = useRef(null);
  useEffect(() => {
    if (!selectedId && !creating) return;
    top.current?.scrollIntoView?.({ block: "nearest" });
    top.current?.querySelector("[data-view-heading]")?.focus({ preventScroll: true });
  }, [selectedId, creating]);

  async function create(event) {
    event.preventDefault();
    setBusy(true);
    setError("");
    try {
      const result = await callOwnerFunction("ticket_create", draft);
      setCreating(false);
      setDraft(EMPTY_TICKET);
      // a new ticket isn't overdue: decided by the tab shown now (it may have changed while saving). From Waiting too
      // long, show the regular list, which reads it; otherwise read the regular list again. Then open it there.
      setOpenWhenListed(result.ticketId);
      if (overdueRef.current) setStatusFilter("active");
      else { createRefresh.current = true; await loadRef.current(); createRefresh.current = false; }
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }

  const hours = supportHoursText(data?.supportHours, formatTimeZone(data?.supportHours?.timezone));
  const startNew = () => { setCreating(true); selectTicket(null); };
  useEffect(() => {
    if (!startTicket?.key) return;
    setDraft({ ...EMPTY_TICKET, businessId: startTicket.businessId ?? "", subject: startTicket.subject ?? "", description: startTicket.description ?? "" });
    setCreating(true);
    setSelectedId(null);
  }, [startTicket?.key]);   // eslint-disable-line react-hooks/exhaustive-deps
  const ageLine = (t) => [t.business_name, ticketTopic(t), timeAgo(t.created_at)].filter(Boolean).join(". ");
  const emptyText = overdueUnknown ? "Waiting too long starts once reply times are recorded." : statusFilter === "active" && !category ? "No open tickets." : "No tickets here.";

  const listFailed = !creating && !selected && !tickets.length && !loading && !emptyIsCurrent && !overdueUnknown;
  let body;
  if (creating) {
    body = <NewTicket draft={draft} setDraft={setDraft} businesses={data?.businesses ?? []} busy={busy} onSubmit={create} onCancel={() => setCreating(false)} />;
  } else if (selected) {
    body = (
      <TicketView ticket={pendingViews.get(selected.id) ? { ...selected, ...pendingViews.get(selected.id) } : selected} data={data} busy={busy}
        onBack={() => selectTicket(null)} onOpenBusiness={onOpenBusiness} onUpdate={update}
        note={note} setNote={setNote}
        reply={reply.ticket === selected.id ? reply.text : ""} setReply={(text) => setReplyState({ ticket: selected.id, text })}
        pendingReply={waitingReply ? { text: waitingReply.replyText, deadline: waitingReply.replyDeadline } : null}
        onSendReply={sendReply} onUndoReply={() => store.change(replyKey(selected.id))?.undo()} />
    );
  } else {
    body = (
      <>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
            {FILTERS.map(([key, text]) => (
              <Button key={key} size="sm" variant={statusFilter === key ? "secondary" : "ghost"} aria-pressed={statusFilter === key} className={TAP} onClick={() => setStatusFilter(key)}>{text}</Button>
            ))}
          </div>
          <NativeSelect aria-label="Category" value={category} onChange={(e) => setCategory(e.target.value)}>
            <NativeSelectOption value="">Every category</NativeSelectOption>
            {CATEGORIES.map(([k, v]) => <NativeSelectOption key={k} value={k}>{v}</NativeSelectOption>)}
          </NativeSelect>
        </div>
        {!tickets.length ? (
          loading && !listMatches ? (ui.phone ? <Skeleton label="Loading tickets" /> : <StateView state="loading" />)
            : emptyIsCurrent || overdueUnknown ? (
              <Card><CardContent><StateView state="empty" title={emptyText} detail="A ticket shows here when a business asks for help from its dashboard, or when staff open one for a business." /></CardContent></Card>
            ) : loading ? <StateView state="loading" />
              : <Card><CardContent><StateView state="error" title="Tickets didn't load" detail={error || undefined} onRetry={load} retrying={loading} /></CardContent></Card>
        ) : ui.phone ? (
          <section aria-label="Tickets">
            <p className="pn-hint"><Icon name="swipe_left" />Swipe a ticket left to assign it to you or resolve it</p>
            {(
              <ul className="pn-list pn-swipes">
                {tickets.map((t) => {
                  const done = ["resolved", "closed"].includes(t.status);
                  const waiting = store.has(t.id);   // a quick change still waiting: no other one until it is saved
                  const actions = waiting ? [] : [
                    me && t.assigned_to !== me.id && !done && { key: "assign", label: "Assign", icon: "person_add", tone: "call", onClick: () => quickChange(t, "assign") },
                    !done && { key: "resolve", label: "Resolve", icon: "check", tone: "done", onClick: () => quickChange(t, "resolve") },
                  ].filter(Boolean);
                  return (
                    <SwipeRow key={t.id} actions={actions}>
                      <div className="pn-row">
                        <button type="button" className="pn-item" onClick={() => { selectTicket(t.id); setCreating(false); }}>
                          <span className="pn-main"><strong>{t.subject}</strong><small className="wrap">{[t.business_name, ticketTopic(t), t.assignee ?? "Not assigned", timeAgo(t.created_at)].filter(Boolean).join(". ")}</small></span>
                          <span className={`pn-meta ${!waiting && timesKnown && t.overdue === true ? "late" : ""}`}>{waiting ? "Saving" : timesKnown && t.overdue === true ? "No reply yet" : label(STATUSES, t.status)}</span>
                        </button>
                        <button type="button" className="pn-more" aria-label={`More for ${t.subject}`} aria-haspopup="dialog" onClick={() => setRowMenu(t)}><Icon name="more_horiz" /></button>
                      </div>
                    </SwipeRow>
                  );
                })}
              </ul>
            )}
          </section>
        ) : (
          <Card className="tw:py-0"><CardContent className="tw:px-0">
            <Table>
              <TableHeader><TableRow><TableHead>Ticket</TableHead><TableHead>Priority</TableHead><TableHead>Status</TableHead><TableHead>Assigned</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
              <TableBody>
                {tickets.map((t) => {
                  const late = timesKnown && t.overdue === true;
                  return (
                    <TableRow key={t.id}>
                      <TableCell className="tw:whitespace-normal">
                        <div className="tw:font-medium">{t.subject}</div>
                        <div className="tw:text-xs tw:text-muted-foreground">{ageLine(t)}{late && <span className="tw:text-[var(--zella-danger)]">. No reply yet</span>}</div>
                      </TableCell>
                      <TableCell><StatusBadge tone={PRIORITY_TONE[t.priority]}>{label(PRIORITIES, t.priority)}</StatusBadge></TableCell>
                      <TableCell><StatusBadge tone={STATUS_TONE[t.status]}>{label(STATUSES, t.status)}</StatusBadge></TableCell>
                      <TableCell className="tw:max-w-[220px] tw:truncate tw:text-sm" title={t.assignee ?? undefined}>{t.assignee ?? <span className="tw:text-muted-foreground">Not assigned</span>}</TableCell>
                      <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP} aria-label={`Open ${t.subject}`} onClick={() => { selectTicket(t.id); setCreating(false); }}>Open</Button></TableCell>
                    </TableRow>
                  );
                })}
              </TableBody>
            </Table>
          </CardContent></Card>
        )}
      </>
    );
  }

  return (
    <section className="tw:flex tw:flex-col tw:gap-4" ref={top}>
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Support</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Tickets from businesses.{hours ? ` ${hours}` : ""}</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button variant="outline" className={TAP} onClick={load} disabled={loading}><Icon name="refresh" size="sm" /> {loading ? "Loading" : "Refresh"}</Button>
          <Button className={TAP} onClick={startNew}><Icon name="add" size="sm" /> New ticket</Button>
        </div>
      </div>
      {/* the list's own failed read says so in its place (with Try again); anything else is said here */}
      {!listFailed && <ErrorNote error={error} />}
      {body}
      {rowMenu && (
        <BottomSheet title={rowMenu.subject} description={`${rowMenu.business_name}, ${label(STATUSES, rowMenu.status)}`} size="fit" onClose={() => setRowMenu(null)}>
          <div className="pn-menu-list">
            <button type="button" className="pn-row-link" onClick={() => { const t = rowMenu; setRowMenu(null); selectTicket(t.id); setCreating(false); }}><Icon name="open_in_new" /><span>Open ticket</span></button>
            {store.has(rowMenu.id) && <p className="pn-hint" role="status"><Icon name="schedule" />A change to this ticket is about to be saved. Undo it from the message, or wait a moment.</p>}
            {!store.has(rowMenu.id) && me && rowMenu.assigned_to !== me.id && !["resolved", "closed"].includes(rowMenu.status) && (
              <button type="button" className="pn-row-link" onClick={() => { const t = rowMenu; setRowMenu(null); quickChange(t, "assign"); }}><Icon name="person_add" /><span>Assign to me</span></button>
            )}
            {!store.has(rowMenu.id) && !["resolved", "closed"].includes(rowMenu.status) && (
              <button type="button" className="pn-row-link" onClick={() => { const t = rowMenu; setRowMenu(null); quickChange(t, "resolve"); }}><Icon name="check" /><span>Resolve</span></button>
            )}
            <button type="button" className="pn-row-link" onClick={() => { const t = rowMenu; setRowMenu(null); onOpenBusiness(t.business_id); }}><Icon name="storefront" /><span>Open {rowMenu.business_name}</span></button>
          </div>
        </BottomSheet>
      )}
    </section>
  );
}
