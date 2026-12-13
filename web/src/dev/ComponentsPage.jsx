// Development only (/dev/components): every Zella Voice building block in every state, in the look set on <html>.
// Never in a production bundle: App.jsx imports it only when import.meta.env.DEV. All data here is example data.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle, SheetTrigger } from "@/components/ui/sheet";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { AppShell } from "@/components/zv/AppShell.jsx";
import { DataTable } from "@/components/zv/DataTable.jsx";
import { FormField } from "@/components/zv/FormField.jsx";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { ADMIN_SECTIONS, SECTION_GROUPS } from "@/navigation/adminSections.js";
import { updateAppearance } from "@/appearance.js";
import { SidebarBrand } from "@/navigation/SidebarBrand.jsx";
import { Icon } from "@/Icon";

// The real admin menu, as data (adminSections.js), so the shell is checked with its true length and labels.
const NAV = SECTION_GROUPS.map((g) => ({
  label: g ?? undefined,
  items: ADMIN_SECTIONS.filter((s) => s.group === g).map((s) => ({ id: s.key, label: s.key, icon: s.icon, onSelect: () => {} })),
}));

const COLUMNS = [
  { key: "name", label: "Business", sortable: true },
  { key: "industry", label: "Industry" },
  { key: "status", label: "Status", render: (r) => <StatusBadge tone={r.tone}>{r.status}</StatusBadge> },
  { key: "calls", label: "Calls this week", align: "end", sortable: true },
];
const ROWS = [
  { id: 1, name: "Example Dental Studio", industry: "Dental", status: "Live", tone: "success", calls: 214 },
  { id: 2, name: "Example Plumbing Co", industry: "Plumbing", status: "Setting up", tone: "info", calls: 0 },
  { id: 3, name: "Example Salon", industry: "Beauty & Salon", status: "Payment overdue", tone: "warning", calls: 87 },
  { id: 4, name: "Example Bistro", industry: "Restaurant", status: "Suspended", tone: "danger", calls: 12 },
];

const LOOKS = [["zella", "Zella Voice"], ["classic", "Classic"], ["glass", "Glass"]];

function Block({ id, title, children }) {
  return (
    <section data-block={id} aria-labelledby={`${id}-title`} className="zv tw:flex tw:flex-col tw:gap-4 tw:border-t tw:border-border tw:py-8">
      <h2 id={`${id}-title`} className="tw:m-0 tw:text-lg tw:font-semibold tw:text-foreground">{title}</h2>
      {children}
    </section>
  );
}

export default function ComponentsPage() {
  const [look, setLook] = useState(() => document.documentElement.dataset.zellaTheme || "zella");
  const [sort, setSort] = useState({ column: "name", dir: "asc" });
  const [page, setPage] = useState(1);
  const [email, setEmail] = useState("owner@example");
  const [notes, setNotes] = useState("");
  const pick = (v) => { updateAppearance({ theme: v }); setLook(v); };

  return (
    <div className="owner-app">
      <AppShell
        nav={NAV}
        current="Overview"
        brand={
          <div className="zv tw:flex tw:flex-col tw:gap-4 tw:px-2 tw:pt-3">
            <SidebarBrand caption="Platform control" />
            <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-3 tw:group-data-[collapsible=icon]:hidden">
              <span aria-hidden="true" className="tw:grid tw:size-10 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-primary tw:font-semibold tw:text-primary-foreground">Z</span>
              <span className="tw:flex tw:min-w-0 tw:flex-col">
                <span className="tw:truncate tw:text-base tw:font-semibold">Zella Voice Platform</span>
                <span className="tw:truncate tw:text-sm tw:text-muted-foreground">Zella Voice owner</span>
              </span>
            </div>
          </div>
        }
        footer={
          <div className="zv tw:flex tw:items-center tw:gap-3 tw:border-t tw:border-border tw:px-3 tw:py-3">
            <span aria-hidden="true" className="tw:size-2.5 tw:rounded-full tw:bg-[var(--zella-success)]" />
            <span className="tw:flex tw:flex-col tw:group-data-[collapsible=icon]:hidden">
              <span className="tw:text-sm tw:font-semibold">Platform status</span>
              <span className="tw:text-sm tw:text-muted-foreground">All systems working (example)</span>
            </span>
          </div>
        }
        header={
          <div className="zv tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
            <nav aria-label="Breadcrumb" className="tw:flex tw:items-center tw:gap-2 tw:text-base">
              <span className="tw:text-muted-foreground">Platform</span>
              <span aria-hidden="true" className="tw:text-muted-foreground">/</span>
              <span aria-current="page" className="tw:font-semibold">Businesses</span>
            </nav>
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
              <label className="tw:hidden tw:h-[var(--zella-tap-min)] tw:w-72 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-card tw:px-4 tw:text-muted-foreground tw:lg:flex">
                <Icon name="search" size="sm" />
                <input aria-label="Search businesses" placeholder="Search businesses" className="tw:min-w-0 tw:flex-1 tw:bg-transparent tw:text-base tw:text-foreground tw:outline-none" />
              </label>
              <Button variant="outline" size="icon" aria-label="Alerts (example)"><Icon name="notifications" size="sm" /></Button>
              <div role="group" aria-label="Look" className="tw:flex tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-card tw:p-1">
                {LOOKS.map(([v, label]) => (
                  <Button key={v} size="sm" variant={look === v ? "secondary" : "ghost"} aria-pressed={look === v} className="tw:min-h-[var(--zella-tap-min)] tw:aria-pressed:bg-[var(--zella-nav-active)]" onClick={() => pick(v)}>
                    {label}
                  </Button>
                ))}
              </div>
            </div>
          </div>
        }
      >
        <p data-check="plain-link-host">Existing page content inside the frame keeps its own look, like <a href="#plain" data-check="plain-link">this plain link</a>.</p>
        <div data-block="app-shell" className="zv tw:mx-auto tw:max-w-[1120px]">
          <div data-block="page-header">
            <PageHeader
              title="Businesses"
              summary="Every business on Zella Voice, with its status and this week's calls. All rows below are examples."
              action={{ label: "Add a business", icon: "add", onClick: () => {} }}
            />
          </div>

          <Block id="status-badges" title="Status">
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              <StatusBadge tone="success">Live</StatusBadge>
              <StatusBadge tone="info">Setting up</StatusBadge>
              <StatusBadge tone="warning">Payment overdue</StatusBadge>
              <span data-check="badge"><StatusBadge tone="danger">Suspended</StatusBadge></span>
              <StatusBadge tone="neutral">Paused</StatusBadge>
            </div>
          </Block>

          <Block id="data-table" title="Table">
            <div data-check-cell-host>
              <DataTable
                label="Example businesses"
                columns={COLUMNS.map((c) => (c.key === "name" ? { ...c, render: (r) => <span data-check={r.id === 1 ? "cell" : undefined}>{r.name}</span> } : c))}
                rows={ROWS}
                total={54}
                page={page}
                pageSize={25}
                onPage={setPage}
                sort={sort}
                onSort={setSort}
                rowActions={() => <Button variant="ghost" size="sm" className="tw:min-h-[var(--zella-tap-min)]">Open</Button>}
              />
            </div>
            <div className="tw:grid tw:gap-4 tw:lg:grid-cols-3">
              <div data-example="loading"><DataTable label="Example while loading" columns={COLUMNS} state="loading" /></div>
              <div data-example="error"><DataTable label="Example after a failed load" columns={COLUMNS} state="error" onRetry={() => {}} /></div>
              <div data-example="empty">
                <DataTable label="Example with no rows" columns={COLUMNS} rows={[]} empty={{ title: "No businesses match these filters", detail: "Clear a filter to see more." }} />
              </div>
            </div>
          </Block>

          <Block id="state-views" title="Page states">
            <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
              {["stale", "denied"].map((s) => (
                <div key={s} className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:shadow-[var(--zella-shadow-md)]">
                  <StateView state={s} onRetry={() => {}} />
                </div>
              ))}
            </div>
          </Block>

          <Block id="form-fields" title="Form">
            <form className="tw:grid tw:max-w-[560px] tw:gap-4" onSubmit={(e) => e.preventDefault()}>
              <FormField id="ex-email" label="Owner email" hint="We send the sign in link here." error={/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ? undefined : "Enter an email address like name@example.com."}>
                <Input type="email" value={email} onChange={(e) => setEmail(e.target.value)} />
              </FormField>
              <FormField id="ex-notes" label="Notes for the receptionist" hint="Optional.">
                <Textarea value={notes} onChange={(e) => setNotes(e.target.value)} />
              </FormField>
              <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3">
                <Switch id="ex-live" aria-describedby="ex-live-hint" />
                <label htmlFor="ex-live" className="tw:text-sm tw:text-foreground">Answer calls with the AI receptionist</label>
                <span id="ex-live-hint" className="tw:sr-only">Example only. Nothing is switched on.</span>
              </div>
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                <Button type="submit" data-check="button">Save changes</Button>
                <Button type="button" variant="outline">Cancel</Button>
                <Button type="button" variant="destructive">Delete business</Button>
              </div>
            </form>

            <Sheet>
              <SheetTrigger asChild>
                <Button variant="outline" data-open="sheet" className="tw:self-start">Open business details</Button>
              </SheetTrigger>
              <SheetContent data-layer="sheet" side="right">
                <SheetHeader>
                  <SheetTitle>Example Dental Studio</SheetTitle>
                  <SheetDescription>Example details in a side panel.</SheetDescription>
                </SheetHeader>
                <div className="tw:px-4">
                  <Dialog>
                    <DialogTrigger asChild>
                      <Button variant="destructive" data-open="dialog">Suspend business</Button>
                    </DialogTrigger>
                    <DialogContent data-layer="dialog">
                      <DialogHeader>
                        <DialogTitle>Suspend Example Dental Studio?</DialogTitle>
                        <DialogDescription>Calls stop being answered until you turn it back on. Nothing is deleted.</DialogDescription>
                      </DialogHeader>
                      <DialogFooter>
                        <Button variant="outline">Keep it running</Button>
                        <Button variant="destructive">Suspend</Button>
                      </DialogFooter>
                    </DialogContent>
                  </Dialog>
                </div>
              </SheetContent>
            </Sheet>
          </Block>
        </div>
      </AppShell>
    </div>
  );
}
