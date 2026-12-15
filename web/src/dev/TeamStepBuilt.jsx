// Development only (/dev/mockups/create-team-built?industry=beauty-salon): the real Create a business wizard opened on
// the team step, for screenshots beside the approved mock-up (create-team). Its server answers are invented by the
// screenshot script in the browser (nothing reaches a database); every name here is made up.
import CreateBusinessWizard from "@/CreateBusinessWizard.jsx";

const INDUSTRIES = [
  { id: "10000000-0000-4000-8000-000000000001", name: "Beauty & Salon", slug: "beauty-salon" },
  { id: "10000000-0000-4000-8000-000000000002", name: "HVAC", slug: "hvac" },
  { id: "10000000-0000-4000-8000-000000000003", name: "Legal", slug: "legal" },
];

export function TeamStepBuilt() {
  return (
    <CreateBusinessWizard businessId="20000000-0000-4000-8000-000000000001" startStep="team" industries={INDUSTRIES}
      industryError="" onRetryIndustries={() => {}} loadingIndustries={false} onClose={() => {}} />
  );
}
