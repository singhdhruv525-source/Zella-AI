import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// The sign-in pages moved onto the shared split layout (AuthSplit, owner 21 Dec 2026). These checks pin that only the
// layout changed: the sign-in, code and access logic is the same, the admin keeps two step sign in, and no page offers
// to create an account (self sign-up is a separate build, not approved yet).
const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const business = read("../src/BusinessAuth.jsx");
const admin = read("../src/App.jsx");
const split = read("../src/auth/AuthSplit.jsx");
const demo = read("../src/auth/LiveCallDemo.jsx");
const css = read("../src/auth/authSplit.css");

test("business sign-in keeps its sign-in logic", () => {
  // the email link never creates an account
  assert.match(business, /signInWithOtp\(\{ email, options: \{ shouldCreateUser: false,/);
  assert.doesNotMatch(business, /shouldCreateUser: true/);
  // password, reset, link check and password save are the same calls
  for (const call of ["signInWithPassword({", "resetPasswordForEmail(email.trim()", "verifyOtp({ token_hash: link.tokenHash, type: link.type })", "updateUser({ password })", "signInWithOAuth({", "signInWithSSO({"]) {
    assert.ok(business.includes(call), `still calls ${call}`);
  }
  // the authenticator step is still there
  assert.match(business, /export function MfaCodeCard/);
  assert.match(business, /await verifyMfaCode\(code\);/);
  // every business page draws through the one AuthCard, which is now on AuthSplit
  assert.match(business, /<AuthSplit logoUrl=\{platform\.logo_url \|\| undefined\}>/);
});

test("the admin sign-in keeps two step sign in and its access checks", () => {
  for (const part of ["async function needsMfaCode()", "getAuthenticatorAssuranceLevel()", "await verifyMfaCode(code);", "await finishMfaEnrollment(mfaSetup.factorId, code);", "signInWithPassword({", "if (await needsMfaCode()) {", "beginMfaSetup()"]) {
    assert.ok(admin.includes(part), `admin still has ${part}`);
  }
  assert.match(admin, /<AuthSplit admin logoUrl=/);
  assert.match(admin, /For Zella Voice staff only\./);
  assert.match(admin, /<div className="form-eyebrow">Zella Voice admin<\/div>/);
});

test("no sign-in page offers to create an account", () => {
  // App.jsx also routes /signup to the self sign-up (ARCHITECTURE §10.21, a separate page behind self_signup_live):
  // those routing lines are left out here; the admin sign-in itself never links to it
  const adminSignIn = admin.split("\n").filter((l) => !/SignupApp|"signup"|self_signup_live|[Ss]elf sign-up/.test(l)).join("\n");
  for (const [name, src] of [["business", business], ["admin", adminSignIn], ["layout", split]]) {
    assert.doesNotMatch(src, /Create (an |your )?account|Sign up|signup/i, `${name} has no sign-up link`);
  }
});

test("the panel is decorative, made up and still for reduced motion", () => {
  assert.match(split, /<div className="zv-auth-panel-body" aria-hidden="true">/);
  assert.match(split, /className="zv-auth-sr"/);
  assert.match(demo, /prefers-reduced-motion: reduce/);
  assert.match(demo, /Example Pipe Pros/);
  // the panel is hidden on a phone and the motion only runs when the person allows it
  assert.match(css, /\.zv-auth-panel \{ display: none;/);
  assert.match(css, /@media \(prefers-reduced-motion: no-preference\)/);
  // shared tokens only: no raw colours in the layout's styles
  assert.doesNotMatch(css.replace(/\/\*[\s\S]*?\*\//g, ""), /#[0-9a-f]{3,8}\b|rgb\(/i);
});
