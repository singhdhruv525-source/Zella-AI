// The email and web address fields render exactly the markup the app relies on (labels, error wiring, trimming hints).
// Renders on the server through Vite (needs web/node_modules: npm ci). Run: node web/src/formFields.test.mjs
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { createElement as h } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { createServer } from "vite";

const root = fileURLToPath(new URL("..", import.meta.url));
const vite = await createServer({ root, configFile: false, logLevel: "silent", appType: "custom", server: { middlewareMode: true, hmr: false } });
after(() => vite.close());
const { EmailField, UrlField, TrimmedInput } = await vite.ssrLoadModule("/src/formFields.jsx");
// useId's value depends on the render; the test compares everything else
const html = (el) => renderToStaticMarkup(el).replace(/-err-[^"]+"/g, '-err-ID"');
const noop = () => {};

test("email field: a bare field named by its label, with the email keyboard and no autocorrect", () => {
  assert.equal(html(h(EmailField, { value: "ana@example.com", onChange: noop, label: "Owner email" })),
    '<div class="ff "><input aria-label="Owner email" type="email" inputMode="email" autoComplete="email" autoCapitalize="none" spellCheck="false" placeholder="name@business.com" aria-invalid="false" value="ana@example.com"/></div>');
});
test("email field: with an id, a custom autocomplete and placeholder, disabled", () => {
  assert.equal(html(h(EmailField, { value: "", onChange: noop, id: "owner-email", autoComplete: "off", placeholder: "you@shop.com", disabled: true })),
    '<div class="ff "><input id="owner-email" type="email" inputMode="email" autoComplete="off" autoCapitalize="none" spellCheck="false" disabled="" placeholder="you@shop.com" aria-invalid="false" value=""/></div>');
});
test("email field: showErrors shows the problem, tied to the box", () => {
  assert.equal(html(h(EmailField, { value: "nope", onChange: noop, label: "Email", showErrors: true })),
    '<div class="ff has-error"><input aria-label="Email" type="email" inputMode="email" autoComplete="email" autoCapitalize="none" spellCheck="false" placeholder="name@business.com" aria-invalid="true" aria-describedby="ff-email-err-ID" value="nope"/><p class="ff-error" id="ff-email-err-ID" role="alert">Add the @ and the domain, like name@business.com.</p></div>');
  assert.match(html(h(EmailField, { value: "", onChange: noop, required: true, showErrors: true })), /has-error/);
  assert.doesNotMatch(html(h(EmailField, { value: "", onChange: noop, showErrors: true })), /has-error/);
});
test("web address field: the url keyboard and autocomplete, https placeholder", () => {
  assert.equal(html(h(UrlField, { value: "https://shop.example.com", onChange: noop, label: "Website" })),
    '<div class="ff "><input aria-label="Website" type="url" inputMode="url" autoComplete="url" autoCapitalize="none" spellCheck="false" placeholder="https://" aria-invalid="false" value="https://shop.example.com"/></div>');
  assert.equal(html(h(UrlField, { value: "", onChange: noop, id: "site", disabled: true, placeholder: "shop.com" })),
    '<div class="ff "><input id="site" type="url" inputMode="url" autoComplete="url" autoCapitalize="none" spellCheck="false" disabled="" placeholder="shop.com" aria-invalid="false" value=""/></div>');
});
test("web address field: showErrors shows the problem, tied to the box", () => {
  const out = html(h(UrlField, { value: "not a site", onChange: noop, label: "Website", showErrors: true }));
  assert.match(out, /^<div class="ff has-error"><input aria-label="Website" type="url" inputMode="url" autoComplete="url" autoCapitalize="none" spellCheck="false" placeholder="https:\/\/" aria-invalid="true" aria-describedby="ff-url-err-ID" value="not a site"\/><p class="ff-error" id="ff-url-err-ID" role="alert">[^<]+<\/p><\/div>$/);
});

// TrimmedInput: the one box both fields use (ARC-7)
test("trimmed box: leaving it marks it touched and trims spaces, once; typing passes the text on", () => {
  const seen = []; let touched = false;
  const el = TrimmedInput({ type: "email", inputMode: "email", autoComplete: "email", errId: "e1", error: "", value: "  ana@example.com ",
    onChange: (v) => seen.push(v), setTouched: (t) => { touched = t; }, label: "Email" });
  const input = el.props.children[0];
  input.props.onBlur();
  assert.equal(touched, true);
  assert.deepEqual(seen, ["ana@example.com"]);
  input.props.onChange({ target: { value: "b@example.com" } });
  assert.deepEqual(seen, ["ana@example.com", "b@example.com"]);
});
test("trimmed box: a value with no spaces is not changed on leaving", () => {
  const seen = [];
  const el = TrimmedInput({ type: "url", inputMode: "url", autoComplete: "url", errId: "e2", error: "", value: "https://a.example",
    onChange: (v) => seen.push(v), setTouched: () => {}, id: "site" });
  el.props.children[0].props.onBlur();
  assert.deepEqual(seen, []);
});
test("trimmed box: an error is shown under the box and tied to it", () => {
  assert.equal(html(TrimmedInput({ type: "url", inputMode: "url", autoComplete: "url", errId: "ff-url-err-x", error: "Check the address.",
    value: "x", onChange: noop, setTouched: noop, label: "Website" })),
    '<div class="ff has-error"><input aria-label="Website" type="url" inputMode="url" autoComplete="url" autoCapitalize="none" spellCheck="false" aria-invalid="true" aria-describedby="ff-url-err-ID" value="x"/><p class="ff-error" id="ff-url-err-ID" role="alert">Check the address.</p></div>');
});
