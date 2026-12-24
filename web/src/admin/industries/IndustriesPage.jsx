// Industries (sidebar: Industries, page "Industry configuration"), UI Kit build of the owner approved mock-up of
// 20 Dec 2026 (/dev/mockups/industries-v2, industry-v2-*). Every industry as a card, then its own page with tabs:
// /industries, /industries/<slug>, /industries/<slug>/<tab>. The same server actions as the page it replaces
// (industries_list, industry_save, industry_module_usage, industry_set_sensitive, industry_set_active, industry_create),
// plus launch status and safety lines (industry_status_set, industry_safety_get, industry_safety_save). Words: industries.js.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Skeleton } from "@/components/ui/skeleton";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../wizard/api";
import { addLeaveGuard, navigate } from "../../router";
import { friendlyError } from "../adminOps.jsx";
import { readIndustriesAnswer, businessWord } from "../../industryModules";
import { isPlatformOwner } from "../../lib/platformOwner.js";
import { BOOKING_WORDS, FILTERS, filterCounts, filterIndustries, industryPath, readIndustryRoute } from "./industries.js";
import { dashboardOf } from "../../navigation/dashboards.js";
import { IndustryDetail } from "./IndustryDetail.jsx";
import { IndustryMark, IndustryTags } from "./IndustryParts.jsx";
import { NewIndustryDialog } from "./IndustryDialogs.jsx";

function IndustryCard({ industry, onOpen }) {
  const n = industry.businessCount;
  return (
    <Card className="tw:gap-3 tw:py-4">
      <CardContent className="tw:flex tw:h-full tw:flex-col tw:gap-3 tw:px-4">
        <div className="tw:flex tw:items-start tw:gap-3">
          <IndustryMark industry={industry} />
          <div className="tw:min-w-0">
            <div className="tw:truncate tw:font-semibold">{industry.name}</div>
            <div className="tw:text-sm tw:text-muted-foreground">{BOOKING_WORDS[industry.bookingModel] ?? "Booking not set"}</div>
            {dashboardOf(industry.crmDashboard) && <div className="tw:text-sm tw:text-muted-foreground">{dashboardOf(industry.crmDashboard).name} dashboard</div>}
          </div>
        </div>
        <IndustryTags industry={industry} />
        <div className="tw:mt-auto tw:flex tw:items-center tw:justify-between tw:gap-2 tw:text-sm">
          <span className="tw:text-muted-foreground">{n ? businessWord(n) : "No businesses yet"}</span>
          <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" aria-label={`Open ${industry.name}`} onClick={() => onOpen(industry)}>Open</Button>
        </div>
      </CardContent>
    </Card>
  );
}

function IndustryList({ industries, loading, loadFailed, onRetry, canCreate, onCreate }) {
  const [filter, setFilter] = useState("all");
  const [query, setQuery] = useState("");
  const counts = filterCounts(industries);
  const shown = filterIndustries(industries, filter, query);
  const launched = counts.launched, notLaunched = counts.not_launched, pilot = counts.pilot;
  const summary = loading && !industries.length ? "Loading the industries."
    : loadFailed && !industries.length ? "The industries couldn't be read."
      : `${industries.length} industries. ${launched} launched${pilot ? `, ${pilot} in pilot` : ""}${notLaunched ? `, ${notLaunched} not launched` : ""}. Everything a business starts with comes from its industry.`;
  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <PageHeader title="Industries" summary={summary} />
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <InputGroup className="tw:w-60">
            <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
            <InputGroupInput aria-label="Search industries" placeholder="Search industries" value={query} onChange={(e) => setQuery(e.target.value)} />
          </InputGroup>
          {canCreate && <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={onCreate}><Icon name="add" size="sm" /> New industry</Button>}
        </div>
      </div>
      {loadFailed && (
        <Alert variant="destructive"><Icon name="error" size="sm" /><AlertTitle>Industries didn't load.</AlertTitle>
          <AlertDescription><p className="tw:m-0">Nothing was changed.</p><Button variant="outline" size="sm" className="tw:mt-2" onClick={onRetry}>Try again</Button></AlertDescription></Alert>
      )}
      <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
        {FILTERS.filter(([k]) => k !== "inactive" || counts.inactive > 0).map(([k, t]) => (
          <button key={k} type="button" aria-pressed={filter === k} onClick={() => setFilter(k)}
            className={`tw:inline-flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-3 tw:text-sm ${filter === k ? "tw:border-foreground tw:bg-card tw:font-semibold" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {t} <span className="tw:text-xs tw:text-muted-foreground">{counts[k]}</span>
          </button>
        ))}
      </div>
      {loading && !industries.length ? (
        <div role="status" className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4"><span className="tw:sr-only">Loading</span>
          {Array.from({ length: 8 }, (_, i) => <Skeleton key={i} className="tw:h-40 tw:w-full" />)}</div>
      ) : shown.length === 0 && industries.length > 0 ? (
        <Card><CardContent className="tw:py-8 tw:text-center tw:text-muted-foreground">{query.trim() ? `No industry matches "${query.trim()}".` : "No industry in this group."}</CardContent></Card>
      ) : (
        <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
          {shown.map((i) => <IndustryCard key={i.id} industry={i} onOpen={(x) => navigate(industryPath(x.slug))} />)}
        </div>
      )}
    </section>
  );
}

export default function IndustriesPage({ sub, itemId, onOpenIndustryBusinesses }) {
  const [industries, setIndustries] = useState([]);
  const [industryData, setIndustryData] = useState(false);
  const [loading, setLoading] = useState(true);
  const [loadFailed, setLoadFailed] = useState(false);
  const [me, setMe] = useState(null);
  const [creating, setCreating] = useState(false);
  const [notice, setNotice] = useState("");
  const unsavedRef = useRef(false);
  const { slug, tab } = readIndustryRoute(sub, itemId);

  useEffect(() => {
    let live = true;
    callOwnerFunction("me_admin").then((m) => live && setMe(m)).catch(() => live && setMe(null));
    return () => { live = false; };
  }, []);

  // read the list; reload() reads it again and resolves once the answer is in (a save waits for it)
  const [tick, setTick] = useState(0);
  const waiters = useRef([]);
  useEffect(() => {
    let live = true;
    callOwnerFunction("industries_list").then((answer) => {
      const data = readIndustriesAnswer(answer);
      if (!data) throw new Error("EMPTY_ANSWER");
      if (!live) return;
      setIndustries(data.industries);
      setIndustryData(data.industryData);
      setLoadFailed(false);
    }).catch(() => { if (live) setLoadFailed(true); })
      .finally(() => { if (!live) return; setLoading(false); waiters.current.splice(0).forEach((w) => w()); });
    return () => { live = false; };
  }, [tick]);
  const load = useCallback(() => new Promise((resolve) => { waiters.current.push(resolve); setLoading(true); setTick((t) => t + 1); }), []);

  // a change saved on the page leaves the list as the server now has it
  const replaceIndustry = useCallback((id, patch) => setIndustries((list) => list.map((i) => (i.id === id ? { ...i, ...patch } : i))), []);
  // unsaved changes anywhere on an industry's page ask first before the address changes (the router's guard)
  useEffect(() => addLeaveGuard(() => unsavedRef.current), []);

  const canConfigure = Boolean(me?.permissions?.includes("platform.configure"));
  const owner = isPlatformOwner(me);
  const selected = useMemo(() => (slug ? industries.find((i) => i.slug === slug) ?? null : null), [industries, slug]);

  if (!slug) {
    return (
      <>
        {notice && <p role="status" className="tw:m-0 tw:mb-3 tw:text-sm">{notice}</p>}
        <IndustryList industries={industries} loading={loading} loadFailed={loadFailed} onRetry={load} canCreate={canConfigure} onCreate={() => setCreating(true)} />
        {creating && (
          <NewIndustryDialog industries={industries} onClose={() => setCreating(false)}
            onCreated={async (data) => { setCreating(false); setNotice(`${data.name} created${data.modules ? ` with ${data.modules} modules` : ""}.`); await load(); }} />
        )}
      </>
    );
  }
  if (!selected) {
    return (
      <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
        <PageHeader title={loading ? "Loading the industry" : loadFailed ? "Industries didn't load." : "Industry not found"}
          summary={loading ? "" : loadFailed ? "Nothing was changed." : "There's no industry with that address."} />
        {loading ? <Skeleton className="tw:h-40 tw:w-full" /> : (
          <div className="tw:flex tw:gap-2">
            {loadFailed && <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={load}>Try again</Button>}
            <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => navigate(industryPath(null))}>Back to Industries</Button>
          </div>
        )}
      </section>
    );
  }
  return (
    <IndustryDetail key={selected.id} industry={selected} tab={tab} industryData={industryData} owner={owner} canConfigure={canConfigure}
      onReload={load} onPatch={(patch) => replaceIndustry(selected.id, patch)} onUnsaved={(v) => { unsavedRef.current = v; }}
      onOpenBusinesses={onOpenIndustryBusinesses ? () => onOpenIndustryBusinesses(selected.id) : null} saveError={friendlyError} />
  );
}
