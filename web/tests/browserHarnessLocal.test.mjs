// The shadcn browser harness never sends anything, a test password included, to a host that isn't this machine (QA-1).
import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";

const load = (env) => spawnSync(process.execPath, ["-e", 'require("../tests/browser/lib/session.cjs")'], { cwd: new URL(".", import.meta.url).pathname + "..", env: { ...process.env, ...env }, encoding: "utf8" });

test("a backend or app that isn't local is refused", () => {
  for (const env of [{ BACKEND: "https://example.com" }, { APP: "https://zella.example" }, { BACKEND: "http://localhost.example.com:54341" }]) {
    const r = load(env);
    assert.notEqual(r.status, 0, JSON.stringify(env));
    assert.match(r.stderr, /not local/);
  }
});
test("localhost and 127.0.0.1 are accepted", () => {
  assert.equal(load({ BACKEND: "http://127.0.0.1:54341", APP: "http://localhost:5191" }).status, 0);
});
