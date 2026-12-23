import { lazy, Suspense } from "react";
import { loadKitStyles } from "./kitLoad";

// Shows its children once the kit's stylesheet (styles/kit.css, kitLoad.js) is in, and the fallback until then.
// React.lazy keeps a rejected load for good, so a failed load (a dropped connection) makes a new lazy component: the
// next render tries again through loadKitStyles(), which doesn't keep the failure either.
const ready = () => lazy(() => loadKitStyles()
  .then(() => ({ default: ({ children }) => children }))
  .catch((error) => { Ready = ready(); throw error; }));
let Ready = ready();

export function KitStyles({ children, fallback = null }) {
  return <Suspense fallback={fallback}><Ready>{children}</Ready></Suspense>;
}
