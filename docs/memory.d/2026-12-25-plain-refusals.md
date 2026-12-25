# 25 Dec 2026: a role refusal says so, not a reference number

- From the audit of #1015 (not blocking): a write that row security refuses read "That didn't work... Reference: 42501". `friendly` in `web/src/BusinessShared.jsx` now says
  "Your role can't change this. Ask an owner or admin.", the words `settings/crm/settingsApi.js` already uses; "permission denied" says "Your role doesn't allow this."
- **Still open (audit, not blocking):** an error with no code at all (a JavaScript error, or an edge function's own error text) passes through `friendly` as written. Most are
  sentences this app wrote for people, so they can't be replaced blindly; each source needs reading.
