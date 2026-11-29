import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { latestOnly } from "../src/crm/workspaceScreen.js";
import { gateState } from "../src/mfaGate.js";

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

test("only the active MFA check can update the gate", async () => {
  const requests = [], updates = [];
  const ref = { current: null };
  let answer, effect, deps, cleanup;
  const source = readFileSync(new URL("../src/mfa.js", import.meta.url), "utf8");
  const hook = source.slice(source.indexOf("export function useMfaGate"), source.indexOf("export async function verifyMfaCode"))
    .replace("export function", "function");
  const invokeHook = runInNewContext(`${hook}\nuseMfaGate`, {
    gateState,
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
  const ok = { data: { currentLevel: "aal2", nextLevel: "aal2" } };
  const needsCode = { data: { currentLevel: "aal1", nextLevel: "aal2" } };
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
  cleanup?.();
  requests[3].resolve(needsCode);
  await Promise.resolve();
  assert.deepEqual(updates, ["checking", "checking", "needs_code", "checking", "checking", "checking", "ok"]);
});
