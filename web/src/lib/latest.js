// Only the newest of overlapping requests may change the screen: each load takes a ticket, and an answer is used only
// while its ticket is still the latest (a request for earlier dates or another zone that answers late is dropped).
export function latestOnly() {
  let latest = 0;
  return {
    ticket: () => ++latest,
    isLatest: (t) => t === latest,
  };
}
