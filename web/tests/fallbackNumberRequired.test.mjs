// D-131: the database refuses FALLBACK_NUMBER_REQUIRED when the owner is invited, a business goes live, or a live
// business's fallback number is cleared. Admin screens say what happened and what to do (UX-10). Whether it was saved is
// said once, by the dialog (failureNote), never by these words as well (CodeAnt nitpick on #681).
import { authErrorIs } from "../src/authCodes.js";
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { failureNote } from "../src/copy/secondPerson.js";

const source = readFileSync(new URL("../src/admin/adminOps.jsx", import.meta.url), "utf8");
const start = source.indexOf("const ERRORS = {");
const end = source.indexOf("export async function rpc(");
const context = vm.createContext({});
vm.runInContext(`${source.slice(start, end).replaceAll("export ", "")}; this.friendlyError = friendlyError; this.ERRORS = ERRORS; this.guardErrorText = typeof guardErrorText === "function" ? guardErrorText : undefined; this.rpcError = typeof rpcError === "function" ? rpcError : undefined;`, context);

test("FALLBACK_NUMBER_REQUIRED reads as words, never the code", () => {
  const words = context.friendlyError({ message: "FALLBACK_NUMBER_REQUIRED" });
  assert.equal(words, "This business needs a valid fallback number: the owner can't be invited and the business can't go live without one, and a live business's number can be replaced but not removed.");
  assert.doesNotMatch(words, /FALLBACK_NUMBER_REQUIRED|[—–]/);
});

// CodeAnt nitpicks on #681: the routing dialog (GuardConfirm) adds failureNote to these words, and the words never say
// whether it was saved themselves. The database's refusal is a confirmed no-write: the raised exception rolls the save
// back, PostgREST answers it with 400 (P0001), and rpc() keeps that status (rpcError), so the dialog says "Nothing was
// changed." once. Only when no answer came (no status, or a 5xx) does it say it couldn't confirm, never both.
test("the routing dialog's refusal says once that nothing was changed (the 400 rpc() keeps)", () => {
  const thrown = context.rpcError({ message: "FALLBACK_NUMBER_REQUIRED", details: "A live business's fallback number must be valid." }, 400);
  const words = context.friendlyError({ message: "FALLBACK_NUMBER_REQUIRED" });
  const shown = context.guardErrorText(thrown, failureNote);                                  // as GuardConfirm shows it
  assert.equal(shown, `${words} Nothing was changed.`);
  assert.doesNotMatch(shown, /couldn't confirm|Nothing was saved/);
});
test("with no answer from the server, the dialog says only that it couldn't confirm", () => {
  const thrown = new Error(context.friendlyError({ message: "FALLBACK_NUMBER_REQUIRED" }));   // as rpc() throws it
  const shown = `${context.friendlyError(thrown)} ${failureNote(thrown)}`;                    // as GuardConfirm shows it
  assert.match(shown, /couldn't confirm whether it was saved/);
  assert.doesNotMatch(shown, /Nothing was saved|Nothing was changed/);
  assert.equal((shown.match(/saved/g) ?? []).length, 1);
});

// CodeAnt nitpick on #681 (5238a5ac): the same contradiction on the neighbouring codes. Every message in ERRORS can reach
// a guarded dialog (GuardConfirm shows friendlyError plus failureNote, src/ui/ConfirmPopup.jsx), which already says
// whether it was saved: no message there may also say "Nothing was saved".
test("no message the routing dialog can show says 'Nothing was saved'", () => {
  const codes = Object.keys(context.ERRORS);
  assert.ok(codes.includes("INVALID_TRANSFER_NUMBER") && codes.includes("INVALID_FALLBACK_NUMBER"));
  for (const code of codes) {
    for (const status of [undefined, 400, 500]) {
      const thrown = Object.assign(new Error(code), status ? { status } : {});
      const shown = `${context.friendlyError(thrown)} ${failureNote(thrown)}`;
      assert.doesNotMatch(shown, /Nothing was saved/, `${code} (${status}): ${shown}`);
    }
  }
});

// CodeAnt-style follow-up on #681: NO_CHANGE is the server's own refusal (raise exception 'NO_CHANGE', nothing written),
// so the dialog must not follow "Nothing changed." with "We couldn't confirm whether it was saved". No message the
// guarded dialog shows (guardErrorText, used by GuardConfirm) may both state an outcome and say it couldn't confirm one,
// whether the error comes straight from the server or as rpc() throws it.
const OUTCOME = /Nothing (was )?(saved|changed)|already|didn't change/i;
test("no guarded dialog message both claims an outcome and says it couldn't confirm it", () => {
  assert.equal(typeof context.guardErrorText, "function", "guardErrorText is what GuardConfirm shows");
  for (const code of Object.keys(context.ERRORS)) {
    for (const status of [undefined, 400, 500]) {
      const raw = Object.assign(new Error(code), status ? { status } : {});
      const thrown = Object.assign(new Error(context.friendlyError({ message: code })), { serverCode: code }, status ? { status } : {});   // as rpc() throws it
      for (const e of [raw, thrown]) {
        const shown = context.guardErrorText(e, failureNote);
        if (/couldn't confirm/i.test(shown)) assert.doesNotMatch(shown, OUTCOME, `${code} (${status}): ${shown}`);
        assert.doesNotMatch(shown, /Nothing was saved/, `${code} (${status}): ${shown}`);
      }
    }
  }
  assert.equal(context.guardErrorText(Object.assign(new Error("Nothing changed."), { serverCode: "NO_CHANGE" }), failureNote), "Nothing changed.");
  assert.equal(context.guardErrorText(new Error("NO_CHANGE"), failureNote), "Nothing changed.");
  // a failure the page can't be sure of still says so
  assert.match(context.guardErrorText(new Error("Failed to fetch"), failureNote), /couldn't confirm whether it was saved/);
  const handled = Object.assign(new Error("Asked for A. Not asked yet: B."), { handled: true });
  assert.equal(context.guardErrorText(handled, failureNote), "Asked for A. Not asked yet: B.");
});

// CodeAnt nitpick on #681 (903d3e47): rpc() dropped the HTTP status, so a definite refusal (the database raised it and
// rolled back: PostgREST answers 400) read as uncertain ("We couldn't confirm whether it was saved", refresh first).
// rpc() keeps the status (rpcError), so a 4xx says "Nothing was changed." and a 5xx or a lost connection stays uncertain.
test("a refusal the server answered with a 4xx reads as definite in the guarded dialog", () => {
  assert.equal(typeof context.rpcError, "function", "rpc() builds its error with rpcError");
  const refused = context.rpcError({ message: "FALLBACK_NUMBER_REQUIRED", code: "P0001" }, 400);
  assert.equal(refused.status, 400); assert.equal(refused.serverCode, "FALLBACK_NUMBER_REQUIRED"); assert.equal(refused.code, "P0001");
  assert.equal(context.guardErrorText(refused, failureNote),
    "This business needs a valid fallback number: the owner can't be invited and the business can't go live without one, and a live business's number can be replaced but not removed. Nothing was changed.");
  for (const code of ["INVALID_FALLBACK_NUMBER", "TRANSFER_NUMBER_NOT_ALLOWED", "NOT_ALLOWED"]) {
    assert.match(context.guardErrorText(context.rpcError({ message: code }, 400), failureNote), /Nothing was changed\.$/, code);
  }
  // only a 4xx is kept on the error; an answer without a known code stays unknown whatever its status. A known code is
  // definite whatever its status (CodeAnt round 3: the next test), so it is no longer asserted uncertain here
  for (const status of [500, 503]) assert.equal(context.rpcError({ message: "X" }, status).status, undefined);
  for (const status of [500, 503, 0, undefined]) {
    assert.match(context.guardErrorText(context.rpcError({ message: "something broke" }, status), failureNote), /couldn't confirm whether it was saved/, String(status));
  }
  assert.match(source, /const \{ data, error, status \} = await supabase\.rpc\(name, args\);\s*if \(error\) throw rpcError\(error, status\);/);
});

// CodeAnt round 3 on #681 (adminOps.jsx:34, repeated): the dialog must be unambiguous. A refusal the server named with
// one of its own codes (ERRORS) is a confirmed no write (the raised exception rolled the change back), whatever status
// came with it, so the dialog says "Nothing was changed." and never appends the generic "couldn't confirm" note. Only an
// answer without a known code (no answer, a lost connection, an unknown error) stays uncertain.
test("a refusal with a known code never gets the generic couldn't confirm note, whatever its status", () => {
  for (const status of [undefined, 500, 502, 503]) {
    for (const code of ["FALLBACK_NUMBER_REQUIRED", "INVALID_FALLBACK_NUMBER", "NOT_ALLOWED"]) {
      const thrown = context.rpcError({ message: code }, status);
      const shown = context.guardErrorText(thrown, failureNote);
      assert.equal(shown, `${context.friendlyError({ message: code })} Nothing was changed.`, `${code} (${status})`);
      assert.doesNotMatch(shown, /couldn't confirm/, `${code} (${status})`);
    }
  }
  // no known code: still uncertain, said once
  assert.match(context.guardErrorText(context.rpcError({ message: "something broke" }, 500), failureNote), /couldn't confirm whether it was saved/);
  assert.match(context.guardErrorText(new Error("Failed to fetch"), failureNote), /couldn't confirm whether it was saved/);
});

// D-273 (owner, 9 Dec 2026, "Same number cant use"): a Zella Voice number of any business (suspended, frozen for
// deletion or paused too) is never saved as a fallback number; the database refuses FALLBACK_LOOPS. The admin's call
// routing and the owner's screens say why and what to use instead, never the code
const ownerSource = readFileSync(new URL("../src/BusinessShared.jsx", import.meta.url), "utf8");
const ownerStart = ownerSource.indexOf("const NEEDS_UPDATE");
const ownerEnd = ownerSource.indexOf("return message;\n};", ownerStart) + "return message;\n};".length;
const owner = vm.createContext({ authErrorIs });
vm.runInContext(`${ownerSource.slice(ownerStart, ownerEnd).replaceAll("export ", "")}; this.friendly = friendly;`, owner);
test("D-273: FALLBACK_LOOPS reads as words for the admin and for the owner", () => {
  const admin = context.friendlyError({ message: "FALLBACK_LOOPS" });
  assert.equal(admin, "That number is a Zella Voice number (this business's or another's, even one that is paused or belongs to a suspended business), so it can't be a fallback number: calls sent there would come straight back. Use a phone a person answers.");
  const words = owner.friendly({ message: "FALLBACK_LOOPS" });
  assert.match(owner.friendly({ message: "FALLBACK_NUMBER_REQUIRED" }), /^Your business needs a fallback number.*Nothing was changed\.$/);   // Go live without one
  assert.equal(words, "That's a Zella Voice number, so it can't be your fallback number: calls sent there would come straight back. Use a phone a person answers, like your mobile or the front desk. Nothing was saved.");
  for (const w of [admin, words]) assert.doesNotMatch(w, /FALLBACK_LOOPS|[—–]/);
  assert.equal(context.guardErrorText(context.rpcError({ message: "FALLBACK_LOOPS" }, 400), failureNote), `${admin} Nothing was changed.`);
});
