// Only the owner's photo ID is required (owner, 14 Dec 2026, D-296): finishing Create Business needs no document (the
// owner verifies the photo ID after the invitation, before going live), and Verification's Missing list asks only for
// the photo ID. A business registration is optional.
import { assertEquals } from "jsr:@std/assert@1";
import { documentsReady, missingDocuments, REQUIRED_DOCUMENTS } from "./onboarding.ts";

const rows = (data: unknown[]) => ({
  from: () => ({ select: () => ({ eq: () => ({ neq: () => Promise.resolve({ data, error: null }) }) }) }),
}) as never;

Deno.test("the photo ID is the only required document", () => {
  assertEquals([...REQUIRED_DOCUMENTS], ["owner_identity"]);
  assertEquals(missingDocuments([]), ["owner_identity"]);
  assertEquals(missingDocuments([{ kind: "owner_identity", status: "pending_review" }]), []);
  assertEquals(missingDocuments([{ kind: "business_registration", status: "verified" }]), ["owner_identity"]);
});

Deno.test("finishing Create Business needs no document", async () => {
  assertEquals(await documentsReady(rows([]), "b1"), { ready: true, missing: [], available: true });
  assertEquals(await documentsReady(rows([{ kind: "owner_identity", status: "rejected" }]), "b1"), { ready: true, missing: [], available: true });
});

// CodeAnt on #832: nothing waits for a document now, so a failed read of the documents table must not stop the finish
Deno.test("a failed documents read doesn't stop finishing Create Business", async () => {
  const failing = { from: () => ({ select: () => ({ eq: () => ({ neq: () => Promise.resolve({ data: null, error: { code: "57014", message: "canceling statement due to statement timeout" } }) }) }) }) } as never;
  assertEquals(await documentsReady(failing, "b1"), { ready: true, missing: [], available: false });
});
