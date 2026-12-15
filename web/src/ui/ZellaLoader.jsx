import { useEffect, useMemo, useState } from "react";
import { LOADER_DELAY_MS } from "./loaderLogic.js";

// The one Zella Voice loader (owner, 13 Dec 2026): the brand's two bars (public/brand/zella-two-bars.svg proportions)
// moving up and down in turn. It appears only after LOADER_DELAY_MS, so a fast load shows nothing. size "page" fills
// the screen's middle; "inline" sits in a card or a row. label is what screen readers hear, and is shown under the
// bars only when it says more than "Loading" ("Checking your sign in").
export function ZellaLoader({ size = "inline", label = "Loading", delay = LOADER_DELAY_MS }) {
  // One wait per delay value: a new object each time delay changes, so going 300 -> 600 -> 300 waits again.
  const wait = useMemo(() => ({ delay }), [delay]);
  const [done, setDone] = useState(null);   // the wait whose timer has finished
  useEffect(() => {
    if (wait.delay <= 0) return undefined;
    const t = setTimeout(() => setDone(wait), wait.delay);
    return () => clearTimeout(t);
  }, [wait]);
  const shown = delay <= 0 || done === wait;
  const caption = label && !/^loading[.…]*$/i.test(label.trim()) ? label : "";
  return (
    <div className={`zv-loader ${size === "page" ? "page" : "inline"}${shown ? " shown" : ""}`} role="status" aria-live="polite">
      {shown && (
        <>
          <span className="zv-loader-bars" aria-hidden="true"><i /><i /></span>
          {caption ? <span className="zv-loader-caption">{caption}</span> : <span className="zv-visually-hidden">{label || "Loading"}</span>}
        </>
      )}
    </div>
  );
}
