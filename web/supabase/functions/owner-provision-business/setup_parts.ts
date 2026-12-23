// Create Business step 3 in parts (D-302; owner, 14 Dec 2026: "Divide step three in parts ... Like 4"): which part of
// the Phone number step a save is. The database marks that part saved (sql/zella_setup_parts.sql) and checks it again.
// No part sent is an older screen's save, as before; a part sent that isn't one of the two is refused (400), so it is
// never saved as a save with no part (CodeAnt 4921287773, 4921294370).
type Refuse = (message: string) => Error;

export function integrationsPart(fields: Record<string, unknown>, refuse: Refuse): "phone" | "connections" | null {
  if (!Object.hasOwn(fields, "part")) return null;
  if (fields.part === "phone" || fields.part === "connections") return fields.part;
  throw refuse("The part of the Phone number step to save is not valid");
}

// "Will this business text its customers?" (owner, 14 Dec 2026): sent only as a yes or no; the database checks it again.
// Not sent: the saved answer (or the industry's default) stays. Sent as anything else: refused (400), never replaced by
// the industry's default (CodeAnt 4921294384).
export function textsCustomers(input: Record<string, unknown>, refuse: Refuse): { texts_customers?: boolean } {
  if (!Object.hasOwn(input, "textsCustomers")) return {};
  if (typeof input.textsCustomers === "boolean") return { texts_customers: input.textsCustomers };
  throw refuse("Choose whether this business texts its customers: yes or no");
}
