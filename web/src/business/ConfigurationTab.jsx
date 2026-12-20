// One business's page, Configuration tab. Moved from BusinessDetails.jsx unchanged (BIZ-30); the page shell passes
// what it worked out from business_detail. In the owner's UI Kit (owner-approved mock-up, 20 Dec 2026): the words the
// business's CRM uses, its modules and its industry records, each in a kit card.
import { BusinessModulesCard, BusinessRecordsCard } from "../BusinessAdminControls";
import { Card, Grid, KitTable, Pill, TERM_ROWS } from "./shared";

export default function ConfigurationTab({ data, terms, term, enabledModules, canManage, businessId, load, edit = () => null }) {
  return (
    <Grid>
      <Card title="Terminology" description="How this business's CRM names things." action={edit("crm")}>
        <KitTable rowKey={([singular]) => singular} rows={TERM_ROWS} columns={[
          ["Term", ([, , name]) => name],
          ["Used here", ([singular, plural]) => {
            const custom = terms.overrides?.[singular] || terms.overrides?.[plural];
            return <span className="tw:inline-flex tw:flex-wrap tw:items-center tw:gap-1.5"><strong className="tw:font-medium">{term(singular)} / {term(plural)}</strong>{custom && <Pill tone="info">Custom</Pill>}</span>;
          }],
          ["Industry default", ([singular, plural]) => `${terms.industry?.[singular] || "Not set"} / ${terms.industry?.[plural] || "Not set"}`],
        ]} />
      </Card>
      <Card title="Modules" description={`${enabledModules.length} of ${data.modules.length} switched on. Only modules its industry offers are listed.`}>
        <BusinessModulesCard key={data.modules.map((m) => `${m.id}${m.enabled}`).join()} businessId={businessId} modules={data.modules} onSaved={load} canEdit={canManage} />
      </Card>
      <Card title="Industry records" description="Record types from its industry, such as tables, recalls or vehicles. Switching one off hides it; records are kept." className="tw:lg:col-span-2">
        <BusinessRecordsCard businessId={businessId} canEdit={canManage} />
      </Card>
    </Grid>
  );
}
