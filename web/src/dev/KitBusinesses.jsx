// Mock-up only (/dev/mockups/businesses-kit): the Businesses page laid out like the kit's Users list.
// Static example rows; the real page keeps its server-paged reads.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Icon } from "@/Icon";

const ROWS = [
  ["Example Law Office", "owner@lawoffice.example.com", "Legal", "No plan", "Draft", "No calls yet", "Dec 13, 2026"],
  ["Example Pipe Pros", "owner@pipepros.example.com", "Plumbing", "Starter", "Live", "No calls yet", "Dec 13, 2026"],
  ["Example Bistro", "owner@bistro.example.com", "Restaurant", "No plan", "Draft", "No calls yet", "Dec 13, 2026"],
  ["Example Smile Dental", "owner@smile.example.com", "Dental", "Growth", "Live", "No calls yet", "Dec 12, 2026"],
  ["Example Dental Studio", "owner@studio.example.com", "Dental", "Starter", "Live", "No calls yet", "Dec 12, 2026"],
  ["Example Plumbing Co", "owner@plumbingco.example.com", "Plumbing", "No plan", "Draft", "No calls yet", "Dec 11, 2026"],
  ["Example Fitness Club", "owner@fitness.example.com", "Fitness", "No plan", "Draft", "No calls yet", "Dec 11, 2026"],
  ["Example HVAC Pros", "owner@hvac.example.com", "HVAC", "Starter", "Live", "No calls yet", "Dec 10, 2026"],
  ["Example Salon", "owner@salon.example.com", "Beauty & Salon", "Growth", "Live", "No calls yet", "Dec 10, 2026"],
];

const initials = (n) => n.replace(/^Example /, "").split(" ").slice(0, 2).map((w) => w[0]).join("");

function Stage({ stage }) {
  const live = stage === "Live";
  return (
    <span className="tw:inline-flex tw:items-center tw:gap-2 tw:text-sm">
      <span aria-hidden="true" className={`tw:size-2 tw:rounded-full ${live ? "tw:bg-[var(--zella-success)]" : "tw:bg-[var(--zella-warning)]"}`} />
      {live ? "Live" : "Setting up"}
    </span>
  );
}

export function KitBusinesses() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Businesses</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Find a business, see how it's doing and open it.</p>
        </div>
        <Button><Icon name="add" size="sm" /> Create business</Button>
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-4">
          <div>
            <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">All businesses</h2></CardTitle>
            <CardDescription>9 businesses, 5 live, 4 setting up</CardDescription>
          </div>
          <CardAction className="tw:flex tw:flex-wrap tw:gap-2">
            <div className="tw:relative">
              <Icon name="search" size="sm" className="tw:absolute tw:left-3 tw:top-1/2 tw:-translate-y-1/2 tw:text-muted-foreground" />
              <Input aria-label="Search businesses" placeholder="Search name or email" className="tw:w-56 tw:pl-9" />
            </div>
            <Button variant="outline"><Icon name="filter_list" size="sm" /> Filters</Button>
          </CardAction>
        </CardHeader>
        <Table>
          <TableHeader>
            <TableRow>
              {["Business", "Industry", "Plan", "Stage", "Last call", "Added"].map((h) => (
                <TableHead key={h} className="tw:px-4">{h}{h === "Business" || h === "Added" ? <> <Icon name={h === "Added" ? "arrow_downward" : "unfold_more"} size="sm" className="tw:align-middle tw:text-muted-foreground" /></> : null}</TableHead>
              ))}
              <TableHead className="tw:w-12"><span className="tw:sr-only">Actions</span></TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {ROWS.map(([name, email, industry, plan, stage, call, added]) => (
              <TableRow key={name}>
                <TableCell className="tw:px-4 tw:py-3">
                  <div className="tw:flex tw:items-center tw:gap-3">
                    <span className="tw:flex tw:size-9 tw:items-center tw:justify-center tw:rounded-full tw:border tw:text-xs tw:text-muted-foreground">{initials(name)}</span>
                    <div>
                      <div className="tw:font-medium">{name}</div>
                      <div className="tw:text-sm tw:text-muted-foreground">{email}</div>
                    </div>
                  </div>
                </TableCell>
                <TableCell className="tw:px-4">{industry}</TableCell>
                <TableCell className="tw:px-4">{plan}</TableCell>
                <TableCell className="tw:px-4"><Stage stage={stage} /></TableCell>
                <TableCell className="tw:px-4 tw:text-muted-foreground">{call}</TableCell>
                <TableCell className="tw:px-4">{added}</TableCell>
                <TableCell><Button variant="ghost" size="icon" aria-label={`Actions for ${name}`}><Icon name="more_horiz" size="sm" /></Button></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
        <div className="tw:flex tw:items-center tw:justify-between tw:border-t tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground">
          <span>Showing 1 to 9 of 9</span>
          <div className="tw:flex tw:gap-2">
            <Button variant="outline" size="icon" aria-label="Previous page" disabled><Icon name="chevron_left" size="sm" /></Button>
            <Button variant="outline" size="icon" aria-label="Next page" disabled><Icon name="chevron_right" size="sm" /></Button>
          </div>
        </div>
      </Card>
    </div>
  );
}
