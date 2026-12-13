// One business's page, Configuration tab, in the kit's Settings layout (owner-approved mock-up KitBusinessTabs2.jsx,
// Configuration): a section menu on the left, then Modules and Industry records (switched here, saved and audited by the
// server) and Terminology (changed in setup). The page shell passes what it worked out from business_detail. Before
// live a strip says what the server's go live checks still want here.
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { BusinessModulesCard, BusinessRecordsCard } from "../BusinessAdminControls";
import { TERM_ROWS } from "./shared";
import { Section, SettingsLayout, ToDo } from "./kit";
import { sectionTodo, wentLive } from "./sectionKit.js";

const SECTIONS = [
  { id: "bd-config-modules", icon: "toggle_on", label: "Modules" },
  { id: "bd-config-records", icon: "folder", label: "Industry records" },
  { id: "bd-config-terms", icon: "translate", label: "Terminology" },
];

export default function ConfigurationTab({ data, b, terms, term, enabledModules, canManage, businessId, load, checks, edit = () => null }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {!wentLive(b) && <ToDo todo={sectionTodo(checks, "configuration")} />}
      <SettingsLayout sections={SECTIONS} label="Configuration sections">
        <Section id="bd-config-modules" title="Modules"
          description={`${enabledModules.length} of ${data.modules.length} switched on. Only modules its industry offers are listed.`}>
          <BusinessModulesCard key={data.modules.map((m) => `${m.id}${m.enabled}`).join()} businessId={businessId} modules={data.modules} onSaved={load} canEdit={canManage} />
        </Section>

        <Section id="bd-config-records" title="Industry records"
          description="Record types from its industry, such as tables, recalls or vehicles. Switching one off hides it; records are kept.">
          <BusinessRecordsCard businessId={businessId} canEdit={canManage} />
        </Section>

        <Section id="bd-config-terms" flush title="Terminology" description="How this business's CRM names things." action={edit("crm", "Edit in setup", true)}>
          <Table>
            <TableHeader>
              <TableRow><TableHead className="tw:ps-6">Term</TableHead><TableHead>Used here</TableHead><TableHead className="tw:pe-6">Industry default</TableHead></TableRow>
            </TableHeader>
            <TableBody>
              {TERM_ROWS.map(([singular, plural, name]) => {
                const custom = terms.overrides?.[singular] || terms.overrides?.[plural];
                return (
                  <TableRow key={singular}>
                    <TableCell className="tw:ps-6 tw:text-muted-foreground">{name}</TableCell>
                    <TableCell>
                      <span className="tw:inline-flex tw:flex-wrap tw:items-center tw:gap-2">
                        <span className="tw:font-medium">{term(singular)}, {term(plural)}</span>
                        {custom && <StatusBadge tone="info">Custom</StatusBadge>}
                      </span>
                    </TableCell>
                    <TableCell className="tw:pe-6 tw:text-muted-foreground">{terms.industry?.[singular] || "Not set"}, {terms.industry?.[plural] || "Not set"}</TableCell>
                  </TableRow>
                );
              })}
            </TableBody>
          </Table>
        </Section>
      </SettingsLayout>
    </div>
  );
}
