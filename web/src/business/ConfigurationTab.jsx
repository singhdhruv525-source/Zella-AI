// One business's page, Configuration tab, in the kit's Settings layout (owner-approved mock-up KitBusinessTabs2.jsx,
// Configuration): a section menu on the left, then Modules and Industry records (switched here, saved and audited by the
// server) and Terminology (from its industry; CRM setup was removed, 16 Dec 2026). The page shell passes what it worked out from business_detail.
import { BusinessModulesCard, BusinessRecordsCard } from "../BusinessAdminControls";
import { TERM_ROWS } from "./shared";
import { Facts, Section, SettingsLayout } from "./kit";

// "Visits" and "Appointments" name the same thing on this page; one row is enough (owner-approved density)
const TERMS = TERM_ROWS.filter(([singular]) => singular !== "visit");

const SECTIONS = [
  { id: "bd-config-modules", icon: "toggle_on", label: "Modules" },
  { id: "bd-config-records", icon: "folder", label: "Industry records" },
  { id: "bd-config-terms", icon: "translate", label: "Terminology" },
];

export default function ConfigurationTab({ data, terms, term, enabledModules, canManage, businessId, load }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <SettingsLayout sections={SECTIONS} label="Configuration sections">
        <Section id="bd-config-modules" title="Modules"
          description={`${enabledModules.length} of ${data.modules.length} switched on. Only modules its industry offers are listed.`}>
          <BusinessModulesCard key={data.modules.map((m) => `${m.id}${m.enabled}`).join()} businessId={businessId} modules={data.modules} onSaved={load} canEdit={canManage} />
        </Section>

        <Section id="bd-config-records" title="Industry records"
          description="Record types from its industry, such as tables, recalls or vehicles. Switching one off hides it; records are kept.">
          <BusinessRecordsCard businessId={businessId} canEdit={canManage} />
        </Section>

        {/* no Edit: the wizard's CRM setup step was removed (owner, 16 Dec 2026); the words come from the industry */}
        <Section id="bd-config-terms" title="Terminology" description="How this business's CRM names things. The words come from its industry.">
          <Facts rows={TERMS.map(([singular, plural, name]) => {
            const custom = terms.overrides?.[singular] || terms.overrides?.[plural];
            // the saved word: the plural when it was changed, else the singular when only that was
            const used = terms.overrides?.[plural] || !terms.overrides?.[singular] ? term(plural) : term(singular);
            const def = terms.industry?.[plural] || "not set";
            // the industry's own word only where this business changed it
            return [name, custom ? `${used}, industry default ${def}` : used];
          })} />
        </Section>
      </SettingsLayout>
    </div>
  );
}
