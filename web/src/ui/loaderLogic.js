// When the Zella Voice loader shows (owner, 13 Dec 2026): a wait shorter than LOADER_DELAY_MS shows nothing, so a fast
// page just appears instead of flashing a loader; a longer wait shows the two bars.
export const LOADER_DELAY_MS = 300;

export function loaderVisible(elapsedMs) {
  return Number.isFinite(elapsedMs) && elapsedMs >= LOADER_DELAY_MS;
}
