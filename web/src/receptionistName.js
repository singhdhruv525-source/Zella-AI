// The AI receptionist's starting name (owner, 23 Dec 2026). The one place to change it in the web app: a business that
// hasn't named its receptionist, and every text about the product's receptionist, use it. A business's own name always
// comes first. The edge functions' copy is supabase/functions/_shared/receptionistName.ts (tests/receptionistName.test.mjs
// keeps the two the same); the database's words are in sql/zella_receptionist_name.sql.
export const RECEPTIONIST = "Siva";

// this business's receptionist: the name it chose, else the starting name
export const receptionistName = (workspace) => String(workspace?.receptionist?.name ?? "").trim() || RECEPTIONIST;
