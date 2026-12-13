// The admin dashboard's and the CRM's Tailwind and shadcn styles (styles/kit.css) are their own stylesheet, fetched
// only when one of those apps opens, so sign-in and customer link pages ship without them (UX-22, REQ-WEB-01).
// loadKitStyles() starts the fetch, once; KitStyles.jsx waits for it before drawing an app. Every rule in kit.css sits
// in a cascade layer or only declares variables, so loading it after the page's own stylesheets changes nothing else.
let loading = null;
export function loadKitStyles() {
  // a failed load (a dropped connection) isn't kept: the next call tries again
  loading ??= import("./styles/kit.css").catch((error) => { loading = null; throw error; });
  return loading;
}
