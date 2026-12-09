// Development preview only (never in a production build): one sample workspace per industry, so every screen can be
// looked at as a dental clinic, an HVAC company, a restaurant or a salon without a database. Words are the industry's
// own, in sentence case and US spelling; capabilities follow sql/zella_capabilities.sql (and sql/zella_tables.sql).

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
    service: w.service, services: w.services, lead: w.lead, leads: w.leads, plan: w.plan, plans: w.plans,
  };
}

function sample({ slug, name, industryName, operationsLabel, location, on, w }) {
  const workspace = { ...BASE, name, industry: industryName, terminology: words(w) };
  const nav = {
    role: "owner", configured: true, industry: { slug, name: industryName }, operations_label: operationsLabel,
    modules: BASE.modules.map((m) => ({ slug: m, enabled: true, available: true })), location, logo_url: null, phone: null,
    capabilities: capabilities(on),
  };
  return { workspace, nav };
}

export const PREVIEW_INDUSTRIES = {
  dental: sample({
    slug: "dental", name: "Bright Smile Dental", industryName: "Dental clinic", operationsLabel: "Clinic operations",
    location: "New York, US", on: ["scheduling", "checkins", "waitlist", "money"],
    w: { customer: "Patient", customers: "Patients", booking: "Appointment", bookings: "Appointments", job: "Treatment",
      jobs: "Treatments", staff: "Provider", staffPlural: "Providers", service: "Treatment", services: "Treatments",
      lead: "New patient", leads: "New patients", plan: "Recall", plans: "Recalls" },
  }),
  hvac: sample({
    slug: "hvac", name: "Northwind Heating and Air", industryName: "HVAC", operationsLabel: "Field operations",
    location: "Denver, US", on: ["scheduling", "dispatch", "money", "access_vault"],
    w: { customer: "Customer", customers: "Customers", booking: "Service call", bookings: "Service calls", job: "HVAC job",
      jobs: "HVAC jobs", staff: "HVAC technician", staffPlural: "HVAC technicians", service: "HVAC service",
      services: "HVAC services", lead: "Lead", leads: "Leads", plan: "Service agreement", plans: "Service agreements" },
  }),
  restaurant: sample({
    slug: "restaurant", name: "Harbor Table", industryName: "Restaurant", operationsLabel: "Restaurant operations",
    location: "Boston, US", on: ["scheduling", "checkins", "waitlist", "money", "tables"],
    w: { customer: "Guest", customers: "Guests", booking: "Reservation", bookings: "Reservations", job: "Reservation",
      jobs: "Reservations", staff: "Team member", staffPlural: "Restaurant staff", service: "Dining service",
      services: "Dining services", lead: "Inquiry", leads: "Inquiries", plan: "Standing reservation",
      plans: "Standing reservations" },
  }),
  "beauty-salon": sample({
    slug: "beauty-salon", name: "Lumen Hair Studio", industryName: "Beauty salon", operationsLabel: "Salon operations",
    location: "Austin, US", on: ["scheduling", "checkins", "waitlist", "money"],
    w: { customer: "Client", customers: "Clients", booking: "Appointment", bookings: "Appointments", job: "Service",
      jobs: "Services", staff: "Stylist", staffPlural: "Stylists", service: "Beauty service", services: "Beauty services",
      lead: "Lead", leads: "Leads", plan: "Standing appointment", plans: "Standing appointments" },
  }),
};

export function previewFor(slug) {
  return PREVIEW_INDUSTRIES[slug] ?? PREVIEW_INDUSTRIES.dental;
}
