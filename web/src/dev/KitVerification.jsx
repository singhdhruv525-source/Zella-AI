// Mock-up only (/dev/mockups/verification-kit): the Verification queue laid out like the kit's Orders page.
// Static example data. Every field shown is one the real page already reads (documents_queue: business name and status,
// document kind, file name and size, uploaded date, status, rejection note; the counts per status; the Missing documents list).
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const STATS = [
  ["Waiting for review", "3", "Oldest waiting 2 days"],
  ["Rejected", "1", "Waiting for a new upload"],
  ["Verified", "12", "Documents accepted"],
  ["Missing documents", "9", "Businesses still to upload"],
];
const TABS = [["Waiting", "3"], ["Rejected", "1"], ["Verified", "12"], ["All", "16"], ["Missing documents", "9"]];
const ROWS = [
  ["Example Law Office", "Draft", "Owner's photo ID", "id-front.jpg, 1.2 MB", "Dec 11, 2026", "2 days waiting"],
  ["Example Law Office", "Draft", "Business registration", "registration.pdf, 340 KB", "Dec 11, 2026", "2 days waiting"],
  ["Example Smile Dental", "Live", "Professional license", "dental-license.pdf, 820 KB", "Dec 13, 2026", "Today"],
];

export function KitVerification() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Verification</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Check each business's registration and the owner's photo ID before they go live.</p>
      </div>

      <Card className="tw:grid tw:grid-cols-2 tw:gap-0 tw:py-0 tw:md:grid-cols-4">
        {STATS.map(([k, v, n], i) => (
          <div key={k} className={`tw:flex tw:flex-col tw:gap-1 tw:px-5 tw:py-4 ${i ? "tw:border-s" : ""} ${i === 2 ? "tw:max-md:border-s-0 tw:max-md:border-t" : ""} ${i === 3 ? "tw:max-md:border-t" : ""}`}>
            <span className="tw:text-sm tw:text-muted-foreground">{k}</span>
            <strong className="tw:text-2xl tw:font-semibold tw:tabular-nums">{v}</strong>
            <span className="tw:text-xs tw:text-muted-foreground">{n}</span>
          </div>
        ))}
      </Card>

      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:px-4 tw:py-3">
          <div className="tw:max-w-full tw:overflow-x-auto">
            <div role="tablist" aria-label="Documents" className="tw:inline-flex tw:w-max tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-1">
              {TABS.map(([t, n], i) => (
                <button key={t} type="button" role="tab" aria-selected={i === 0}
                  className={`tw:inline-flex tw:h-8 tw:items-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm tw:whitespace-nowrap ${i === 0 ? "tw:bg-card tw:font-semibold tw:text-foreground tw:shadow-sm" : "tw:text-muted-foreground"}`}>
                  {t}<span className="tw:text-xs tw:tabular-nums">{n}</span>
                </button>
              ))}
            </div>
          </div>
          <div className="tw:ms-auto tw:flex tw:min-w-0 tw:flex-[1_1_240px] tw:justify-end tw:gap-2">
            <div className="tw:relative tw:min-w-0 tw:flex-1 tw:sm:max-w-64">
              <Icon name="search" size="sm" className="tw:absolute tw:top-1/2 tw:left-3 tw:-translate-y-1/2 tw:text-muted-foreground" />
              <Input aria-label="Search businesses" placeholder="Search business" className="tw:ps-9" />
            </div>
            <Button variant="outline"><Icon name="filter_list" size="sm" /> Filters</Button>
            <Button variant="outline" size="icon" aria-label="Refresh"><Icon name="refresh" size="sm" /></Button>
          </div>
        </div>
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="tw:ps-5">Business</TableHead>
              <TableHead>Document</TableHead>
              <TableHead className="tw:hidden tw:md:table-cell">Uploaded <Icon name="arrow_upward" size="sm" className="tw:align-middle tw:text-muted-foreground" /></TableHead>
              <TableHead className="tw:hidden tw:sm:table-cell">Status</TableHead>
              <TableHead className="tw:w-14"><span className="tw:sr-only">Actions</span></TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {ROWS.map(([biz, bizStatus, kind, file, when, waiting]) => (
              <TableRow key={biz + kind}>
                <TableCell className="tw:py-3 tw:ps-5 tw:whitespace-normal">
                  <div className="tw:font-medium">{biz}</div>
                  <div className="tw:text-sm tw:text-muted-foreground">{bizStatus}<span className="tw:md:hidden">, uploaded {when}</span></div>
                </TableCell>
                <TableCell className="tw:whitespace-normal">
                  <div className="tw:flex tw:items-center tw:gap-2">
                    <Icon name={kind.includes("ID") ? "badge" : "description"} size="sm" className="tw:text-muted-foreground" />
                    <div><div>{kind}</div><div className="tw:text-sm tw:text-muted-foreground">{file}</div></div>
                  </div>
                </TableCell>
                <TableCell className="tw:hidden tw:md:table-cell"><div>{when}</div><div className="tw:text-sm tw:text-muted-foreground">{waiting}</div></TableCell>
                <TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone="warning">Waiting for review</StatusBadge></TableCell>
                <TableCell className="tw:pe-3 tw:text-end"><Button variant="outline" size="sm">Review</Button></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
        <div className="tw:border-t tw:px-5 tw:py-3 tw:text-sm tw:text-muted-foreground">3 waiting, oldest first</div>
      </Card>
    </div>
  );
}
