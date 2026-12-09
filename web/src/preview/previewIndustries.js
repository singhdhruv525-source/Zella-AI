// Development preview only (never in a production build): one sample workspace per industry, so every screen can be
// looked at as a dental clinic, an HVAC company, a restaurant or a salon without a database. Words are the industry's
// own, in sentence case and US spelling; the identity is the industry's seeded one (sql/zella_industry_identity.sql);
// capabilities follow sql/zella_capabilities.sql (and sql/zella_tables.sql).

const BASE = {
  id: "00000000-0000-0000-0000-000000000000",
  timezone: "America/New_York",
  role: "owner",
  is_active: true,
  onboarding_status: "active",
  suspended_at: null,
  cancel_at: null,
  cancelled_at: null,
  modules: ["ai-receptionist", "automations", "calendar", "calls", "sms", "email"],
  receptionist: { name: "Ava", status: "active" },
  phone_connected: true,
  voice_connected: true,
};

const CAPABILITY_LABELS = {
  scheduling: "Appointment booking", checkins: "Front desk check ins", waitlist: "Waitlist for openings",
  dispatch: "Jobs and dispatch", classes: "Classes and attendance", orders: "Orders", money: "Estimates, invoices and deposits",
  access_vault: "Access notes", tables: "Tables and seating",
};

function capabilities(on) {
  return Object.fromEntries(Object.entries(CAPABILITY_LABELS).map(([key, label]) => [key, { label, enabled: on.includes(key) }]));
}

function words(w) {
  return {
    customer: w.customer, customers: w.customers, appointment: w.booking, appointments: w.bookings,
    booking: w.booking, bookings: w.bookings, job: w.job, jobs: w.jobs, staff: w.staff, staff_plural: w.staffPlural,
    service: w.service, services: w.services, lead: w.lead, leads: w.leads, ...(w.plan ? { plan: w.plan, plans: w.plans } : {}),
  };
}

function sample({ slug, name, industryName, operationsLabel, location, on, w, identity }) {
  const workspace = { ...BASE, name, industry: industryName, industry_identity: identity, terminology: words(w) };
  const nav = {
    role: "owner", configured: true, industry: { slug, name: industryName }, operations_label: operationsLabel,
    modules: BASE.modules.map((m) => ({ slug: m, enabled: true, available: true })), location, logo_url: null, phone: null,
    capabilities: capabilities(on),
  };
  return { workspace, nav };
}

export const PREVIEW_INDUSTRIES = {
  dental: /* @__PURE__ */ sample({
    slug: "dental", identity: { tint: "#E3F7F2", deep: "#8BD0BF", ink: "#1F5C4C", art: "dental" }, name: "Bright Smile Dental", industryName: "Dental clinic", operationsLabel: "Clinic operations",
    location: "New York, US", on: ["scheduling", "checkins", "waitlist", "money"],
    w: { customer: "Patient", customers: "Patients", booking: "Appointment", bookings: "Appointments", job: "Treatment",
      jobs: "Treatments", staff: "Provider", staffPlural: "Providers", service: "Treatment", services: "Treatments",
      lead: "New patient", leads: "New patients" },
  }),
  hvac: /* @__PURE__ */ sample({
    slug: "hvac", identity: { tint: "#E3F0F7", deep: "#8BB9D0", ink: "#1F475C", art: "hvac" }, name: "Northwind Heating and Air", industryName: "HVAC", operationsLabel: "Field operations",
    location: "Denver, US", on: ["scheduling", "dispatch", "money", "access_vault"],
    w: { customer: "Customer", customers: "Customers", booking: "Service call", bookings: "Service calls", job: "HVAC job",
      jobs: "HVAC jobs", staff: "HVAC technician", staffPlural: "HVAC technicians", service: "HVAC service",
      services: "HVAC services", lead: "Lead", leads: "Leads", plan: "Service agreement", plans: "Service agreements" },
  }),
  restaurant: /* @__PURE__ */ sample({
    slug: "restaurant", identity: { tint: "#F7E5E3", deep: "#D0918B", ink: "#5C241F", art: "restaurant" }, name: "Harbor Table", industryName: "Restaurant", operationsLabel: "Restaurant operations",
    location: "Boston, US", on: ["scheduling", "checkins", "waitlist", "money", "tables"],
    w: { customer: "Guest", customers: "Guests", booking: "Reservation", bookings: "Reservations", job: "Reservation",
      jobs: "Reservations", staff: "Team member", staffPlural: "Restaurant staff", service: "Dining service",
      services: "Dining services", lead: "Inquiry", leads: "Inquiries" },
  }),
  "beauty-salon": /* @__PURE__ */ sample({
    slug: "beauty-salon", identity: { tint: "#F7E7E3", deep: "#D0998B", ink: "#5C2B1F", art: "salon" }, name: "Lumen Hair Studio", industryName: "Beauty salon", operationsLabel: "Salon operations",
    location: "Austin, US", on: ["scheduling", "checkins", "waitlist", "money"],
    w: { customer: "Client", customers: "Clients", booking: "Appointment", bookings: "Appointments", job: "Service",
      jobs: "Services", staff: "Stylist", staffPlural: "Stylists", service: "Beauty service", services: "Beauty services",
      lead: "Lead", leads: "Leads" },
  }),
  legal: /* @__PURE__ */ sample({
    slug: "legal", identity: { tint: "#EDE3F7", deep: "#AD8BD0", ink: "#3D1F5C", art: "legal" }, name: "Calder and Finch Law", industryName: "Legal", operationsLabel: "Practice operations",
    location: "Chicago, US", on: ["scheduling", "money"],
    w: { customer: "Client", customers: "Clients", booking: "Consultation", bookings: "Consultations", job: "Matter",
      jobs: "Matters", staff: "Attorney", staffPlural: "Attorneys", service: "Legal service", services: "Legal services",
      lead: "Lead", leads: "Leads" },
  }),
};

export function previewFor(slug) {
  return PREVIEW_INDUSTRIES[slug] ?? PREVIEW_INDUSTRIES.dental;
}
