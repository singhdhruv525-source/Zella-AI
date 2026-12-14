// Create Business step 3 in parts (D-302; owner, 14 Dec 2026: "Divide step three in parts ... Like 4"): which part of
// the Phone number step a save is. The database marks that part saved (sql/zella_setup_parts.sql) and checks it again.
export function integrationsPart(fields: Record<string, unknown>): "phone" | "connections" | null {
  return fields.part === "phone" || fields.part === "connections" ? fields.part : null;
}

// "Will this business text its customers?" (owner, 14 Dec 2026): sent only as a yes or no; the database checks it again
export function textsCustomers(input: Record<string, unknown>): { texts_customers?: boolean } {
  return typeof input.textsCustomers === "boolean" ? { texts_customers: input.textsCustomers } : {};
}
