import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { latestOnly } from "../src/crm/workspaceScreen.js";
import { gateIsOpen, gateNext, gateState } from "../src/mfaGate.js";
import { refused, retryDelay } from "../src/lib/recheck.js";

test("the two step gate's answer belongs to one person", () => {
  assert.equal(gateState({ uid: "a", state: "ok" }, "a", true), "ok");
  // account B signs in over account A: A's "ok" is not B's
  assert.equal(gateState({ uid: "a", state: "ok" }, "b", true), "checking");
  assert.equal(gateState({ uid: "a", state: "needs_code" }, "b", true), "checking");
  assert.equal(gateState({ uid: "b", state: "needs_code" }, "b", true), "needs_code");
  // signed out: nothing to check
  assert.equal(gateState({ uid: "a", state: "ok" }, null, false), "ok");
  assert.equal(gateState(null, null, false), "ok");
});

// The hook itself (mfa.js), run without React: each render's effect runs when its session changes.
function harness() {
  const requests = [], updates = [], timers = [];
  const ref = { current: null };
  let answer, effect, deps, cleanup;
  const source = readFileSync(new URL("../src/mfa.js", import.meta.url), "utf8");
  const hook = source.slice(source.indexOf("export function useMfaGate"), source.indexOf("export async function verifyMfaCode"))
    .replace("export function", "function");
  const invokeHook = runInNewContext(`${hook}\nuseMfaGate`, {
    gateIsOpen,
    gateNext,
    gateState,
    refused,
    retryDelay,
    setTimeout: (fn, ms) => { timers.push({ fn, ms }); return timers.length; },
    clearTimeout: (n) => { if (n) timers[n - 1].fn = null; },
    latestOnly,
    useRef: () => ref,
    useState(initial) {
      answer ??= initial;
      return [answer, (next) => { updates.push(next.state); answer = next; }];
    },
    useCallback: (fn) => fn,
    useEffect(fn, nextDeps) {
      if (nextDeps.some((value, i) => value !== deps?.[i])) {
        deps = nextDeps;
        effect = fn;
      }
    },
    supabase: { auth: { mfa: { getAuthenticatorAssuranceLevel: () => new Promise((resolve, reject) => {
      requests.push({ resolve, reject });
    }) } } },
  });
  function render(session) {
    const gate = invokeHook(session);
    if (effect) {
      cleanup?.();
      cleanup = effect();
      effect = null;
    }
    return gate;
  }
  return { requests, updates, timers, render, close: () => cleanup?.() };
}
const ok = { data: { currentLevel: "aal2", nextLevel: "aal2" } };
const needsCode = { data: { currentLevel: "aal1", nextLevel: "aal2" } };
const tick = () => new Promise((done) => setImmediate(done));

test("only the active MFA check can update the gate", async () => {
  const { requests, updates, render, close } = harness();
  const a = { user: { id: "a" } };
  const b = { user: { id: "b" } };

  const { recheck } = render(a);
  const retry = recheck();
  requests[1].resolve(needsCode);
  await retry;
  assert.equal(render(a).state, "needs_code");
  requests[0].resolve(ok);
  await Promise.resolve();
  assert.deepEqual(updates, ["checking", "checking", "needs_code"]);

  const old = recheck();
  render(b);
  const current = recheck();
  requests[4].resolve(ok);
  await current;
  assert.equal(render(b).state, "ok");
  requests[2].reject(new Error("stale failure"));
  await old;
  close();
  requests[3].resolve(needsCode);
  await Promise.resolve();
  assert.deepEqual(updates, ["checking", "checking", "needs_code", "checking", "checking", "checking", "ok"]);
});

test("a token refresh of the same person never shuts the gate while the check runs", async () => {
  const { requests, render, updates } = harness();
  render({ user: { id: "a" } }); requests[0].resolve(ok); await tick();
  render({ user: { id: "a" } });                       // the refreshed session: a new object, the same person
  assert.equal(updates.at(-1), "rechecking");
  requests[1].resolve(ok); await tick();
  assert.deepEqual(updates, ["checking", "ok", "rechecking", "ok"]);
});

test("the refreshed session needs a code: the gate shuts at once", async () => {
  const { requests, render, updates } = harness();
  render({ user: { id: "a" } }); requests[0].resolve(ok); await tick();
  render({ user: { id: "a" } }); requests[1].resolve(needsCode); await tick();
  assert.equal(updates.at(-1), "needs_code");
});

test("a check that fails is unconfirmed, is tried again by itself, and a session that is gone shuts the gate", async () => {
  const { requests, render, updates, timers } = harness();
  render({ user: { id: "a" } }); requests[0].resolve(ok); await tick();
  render({ user: { id: "a" } }); requests[1].reject(new Error("offline")); await tick();
  assert.equal(updates.at(-1), "unconfirmed");
  assert.equal(timers.at(-1).ms, 5000);
  timers.at(-1).fn(); requests[2].reject(new Error("offline")); await tick();
  assert.equal(updates.at(-1), "unconfirmed");
  assert.equal(timers.at(-1).ms, 15000);
  timers.at(-1).fn(); requests[3].resolve({ data: { currentLevel: null, nextLevel: null } }); await tick();
  assert.equal(updates.at(-1), "error");
});
