import { useEffect, useState } from "react";
import { LOADER_DELAY_MS } from "./loaderLogic.js";

// The one Zella Voice loader (owner, 13 Dec 2026): the brand's two bars (public/brand/zella-two-bars.svg proportions)
// moving up and down in turn. It appears only after LOADER_DELAY_MS, so a fast load shows nothing. size "page" fills
// the screen's middle; "inline" sits in a card or a row. label is what screen readers hear, and is shown under the
// bars only when it says more than "Loading" ("Checking your sign in").
export function ZellaLoader({ size = "inline", label = "Loading", delay = LOADER_DELAY_MS }) {
  // the delay the timer has finished for: a new positive delay waits again; a delay of 0 shows at once
  const [waitedFor, setWaitedFor] = useState(null);
  useEffect(() => {
    if (delay <= 0) {
      setWaitedFor(null);   // a later positive delay waits again, even the same one as before
      return undefined;
    }
    const t = setTimeout(() => setWaitedFor(delay), delay);
    return () => clearTimeout(t);
  }, [delay]);
  const shown = delay <= 0 || waitedFor === delay;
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
