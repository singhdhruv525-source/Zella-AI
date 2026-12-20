// Modules & features, UI Kit build of the owner approved mock-up of 20 Dec 2026 (/dev/mockups/modules-v2): every CRM
// module on Zella Voice, which industries offer it, what it needs, and how many businesses have it on (modules_overview,
// read only). Modules are changed on each industry's page.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../wizard/api";
import { navigate } from "../../router";
import { useRead } from "../aiphone/useRead";
import { businessWord } from "../../industryModules";
import { industryPath } from "./industries.js";
import { offeredWords, moduleTiles } from "./modules.js";

function Tile({ label, value }) {
  return <Card className="tw:gap-1 tw:px-4 tw:py-4 tw:sm:px-6"><div className="tw:text-sm tw:text-muted-foreground">{label}</div><div className="tw:text-2xl tw:font-semibold tw:tabular-nums">{value}</div></Card>;
}

export default function ModulesKit() {
  const r = useRead(() => callOwnerFunction("modules_overview"), []);
  const [open, setOpen] = useState(null);
  const data = r.data;
  const mods = Array.isArray(data?.modules) ? data.modules : null;
  const tiles = moduleTiles(data);
  const nameFor = (slug) => mods?.find((m) => m.slug === slug)?.name ?? slug;
  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <PageHeader title="Modules & features" summary="Every module on Zella Voice: which industries offer it and how many businesses have it on. Modules are changed on each industry's page." />
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={r.loading} onClick={r.reload}><Icon name="refresh" size="sm" /> {r.loading ? "Loading" : "Refresh"}</Button>
          <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => navigate(industryPath(null))}>Open Industries</Button>
        </div>
      </div>
      {(r.status === "failed" || r.status === "refused" || r.status === "not_installed") && (
        <Alert variant="destructive"><Icon name="error" size="sm" /><AlertTitle>The modules couldn't be read</AlertTitle>
          <AlertDescription><p className="tw:m-0">{r.status === "refused" ? "Your role can't read them." : "Nothing was changed."}</p>
            {r.status !== "refused" && <Button variant="outline" size="sm" className="tw:mt-2" onClick={r.reload}>Try again</Button>}</AlertDescription></Alert>
      )}
      {r.status === "stale" && <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">The latest refresh failed. These numbers may be out of date.</p>}
      <div className="tw:grid tw:grid-cols-3 tw:gap-2 tw:sm:gap-4">
        {tiles.map(([k, v]) => <Tile key={k} label={k} value={r.loading && !data ? "Loading" : v} />)}
      </div>
      <Card className="tw:gap-0 tw:py-0">
        {r.loading && !data ? <div role="status" className="tw:flex tw:flex-col tw:gap-2 tw:p-4"><span className="tw:sr-only">Loading</span>{[0, 1, 2, 3].map((i) => <Skeleton key={i} className="tw:h-12 tw:w-full" />)}</div>
          : !mods ? <p className="tw:m-0 tw:p-6 tw:text-sm tw:text-muted-foreground">Not available.</p>
          : mods.length === 0 ? <p className="tw:m-0 tw:p-6 tw:text-sm tw:text-muted-foreground">No modules configured yet.</p> : (
            <div className="tw:overflow-x-auto">
              <Table>
                <TableHeader><TableRow><TableHead>Module</TableHead><TableHead>Offered in</TableHead><TableHead>Needs</TableHead>
                  <TableHead className="tw:text-right">Businesses with it on</TableHead><TableHead><span className="tw:sr-only">Details</span></TableHead></TableRow></TableHeader>
                <TableBody>{mods.map((m) => [
                  <TableRow key={m.slug}>
                    <TableCell><div className="tw:font-medium">{m.name}</div><div className="tw:text-sm tw:text-muted-foreground">{m.description || m.slug}</div></TableCell>
                    <TableCell>{offeredWords(m, data.industries)}</TableCell>
                    <TableCell>{m.requires?.length ? m.requires.map(nameFor).join(", ") : "Nothing"}</TableCell>
                    <TableCell className="tw:text-right tw:tabular-nums">{Number.isFinite(m.businesses) ? businessWord(m.businesses) : "Not available"}</TableCell>
                    <TableCell className="tw:text-right">
                      <Button variant="outline" size="sm" className="tw:min-h-[var(--zella-tap-min)]" aria-expanded={open === m.slug} aria-label={`Where ${m.name} is offered`}
                        onClick={() => setOpen(open === m.slug ? null : m.slug)}>{open === m.slug ? "Hide" : "Where it's offered"}</Button>
                    </TableCell>
                  </TableRow>,
                  open === m.slug && (
                    <TableRow key={`${m.slug}-where`}>
                      <TableCell colSpan={5} className="tw:whitespace-normal tw:bg-[var(--zella-subtle)] tw:text-sm">
                        <p className="tw:m-0"><span className="tw:font-medium">Offered in:</span> {m.offeredIn?.length ? m.offeredIn.join(", ") : "No industry"}.</p>
                        {m.hiddenIn?.length > 0 && <p className="tw:m-0 tw:mt-1"><span className="tw:font-medium">Switched off in:</span> {m.hiddenIn.join(", ")}.</p>}
                      </TableCell>
                    </TableRow>
                  ),
                ])}</TableBody>
              </Table>
            </div>
          )}
      </Card>
    </section>
  );
}
