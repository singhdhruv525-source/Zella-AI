import { lazy, Suspense } from "react";
import { loadKitStyles } from "./kitLoad";

// Shows its children once the kit's stylesheet (styles/kit.css, kitLoad.js) is in, and the fallback until then.
const Ready = lazy(() => loadKitStyles().then(() => ({ default: ({ children }) => children })));

export function KitStyles({ children, fallback = null }) {
  return <Suspense fallback={fallback}><Ready>{children}</Ready></Suspense>;
}
