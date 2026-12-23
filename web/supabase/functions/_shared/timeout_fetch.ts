// A time limit on every request a database client makes (BE-3, backend check 13 Dec 2026 item 4). Passed to supabase-js
// as its fetch (createClient(url, key, { global: { fetch: fetchWithTimeout() } })), so every query, RPC, Auth and
// Storage call of that client gives up after the limit with an error, which each function already answers as a
// failure, instead of waiting until the platform stops the whole function. A caller's own signal still cancels a call.
export const DB_TIMEOUT_MS = 20_000;

export function fetchWithTimeout(ms = DB_TIMEOUT_MS, base: typeof fetch = fetch): typeof fetch {
  return ((input: RequestInfo | URL, init?: RequestInit) => {
    const limit = AbortSignal.timeout(ms);
    // the caller's own signal (in init, or on a Request passed as input) still cancels the call
    const own = init?.signal ?? (input instanceof Request ? input.signal : undefined);
    const signal = own ? AbortSignal.any([own, limit]) : limit;
    return base(input, { ...init, signal });
  }) as typeof fetch;
}
