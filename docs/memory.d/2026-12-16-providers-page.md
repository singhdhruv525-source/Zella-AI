# Providers page built (16 Dec 2026)

- **What:** the real Providers page and its own admin menu item (right after Messaging), from the owner approved
  mock-ups of 14 Dec 2026 (`claude/admin-kit-mockups`: `/dev/mockups/providers`, `/dev/mockups/provider-telnyx`). Those
  mock-ups were never built or opened as a pull request, so the menu didn't have Providers; the owner asked why on
  16 Dec 2026 and said "yes build providers".
- **Honest data only:** the mock-up's example costs for every service and its "Meta" row aren't shown. Costs show only
  the voice estimate for Vapi and Telnyx, to the two owners; other services say Not tracked yet. Health shows only for Telnyx, Vapi and Resend while `provider_checks_live` is on
  (production: off, and `provider_health` has no rows yet).
- **Server change:** `STRIPE_SECRET_KEY`, `CARTESIA_API_KEY` and `ELEVENLABS_API_KEY` added to the server key list
  (`owner-provision-business/ops.ts`), so the go live checklist and the Providers page can say whether they're added.
  Needs the owner-provision-business deploy; until then those three services read Not known. No database change.
- **Lesson:** an approved mock-up isn't a built page. When the owner approves one, the build (or a note that it's still
  owed) belongs in the handoff, or the screen silently goes missing.
- **All 16 outside services (owner, 16 Dec 2026: "all the external apps we are using"):** found from the code's outside
  addresses, production's platform settings (calls use Anthropic as the AI model, Deepgram for speech to text and
  ElevenLabs for the voice, all inside Vapi) and n8n's credential list (read only, names only). n8n holds keys named
  Telnyx, Vapi, Anthropic, Resend, Supabase, a gateway secret and the Google and Microsoft mail and calendar clients; it
  holds **no Meta and no Google Business Profile key** on 16 Dec 2026, so those workflows can't run yet. The page can't
  read n8n's credentials, so those services say Kept in n8n, never Connected.
