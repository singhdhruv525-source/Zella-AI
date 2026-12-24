// The nine UI Kit dashboards an industry's CRM can use (D-354, ARCHITECTURE 18.4a.4; stored on the industry,
// industry_configurations.crm_dashboard, and given to the CRM by zella_workspace_navigation as crm_dashboard).
// `built` turns true in the pull request that builds a family's own pages; until then its businesses keep today's Home and
// the admin page says so (UX-1). `rows` is the shape of its small picture: wide and narrow blocks, row by row.
// The keys are the database check's list (web/tests/industryCrm.test.mjs compares them).
export const CRM_DASHBOARDS = [
  { key: "crm", name: "CRM", words: "Clients, bookings and leads", rows: [[3], [2, 1], [1, 1]], built: false },
  { key: "real-estate", name: "Real Estate", words: "Listings, showings and deals", rows: [[3], [1, 2], [2, 1]], built: false },
  { key: "hotel", name: "Hotel", words: "Stays, arrivals and guest requests", rows: [[4], [1, 1], [2, 1]], built: false },
  { key: "hospital", name: "Hospital Management", words: "Patients, visits and recalls", rows: [[4], [2, 1], [1, 2]], built: false },
  { key: "school", name: "Academy / School", words: "Classes, members and attendance", rows: [[1, 2], [3], [1, 1]], built: false },
  { key: "logistics", name: "Logistics", words: "Jobs, dispatch and technicians", rows: [[5], [2, 1], [3]], built: false },
  { key: "pos", name: "Tables", words: "Tables, reservations and waitlist", rows: [[1, 3], [1, 3]], built: false },
  { key: "ecommerce", name: "E-commerce", words: "Orders, returns and support cases", rows: [[4], [2, 1], [1, 1, 1]], built: false },
  { key: "projects", name: "Sales and Projects", words: "Matters, policies and deadlines", rows: [[4], [1, 1], [3]], built: false },
];
// null for a key this version doesn't know, or none: said as not known, never guessed
export const dashboardOf = (key) => CRM_DASHBOARDS.find((d) => d.key === key) ?? null;
