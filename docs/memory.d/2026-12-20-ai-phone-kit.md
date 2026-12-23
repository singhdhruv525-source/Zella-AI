# AI and phone in the UI Kit (20 Dec 2026)

- The owner approved the mock-up (`web/src/dev/KitAiPhone.jsx`) and chose: six tabs (Today, Numbers, Receptionists,
  Calls, Quality, Switches); the Providers view stays on the Providers page (#862), with a Providers card on Today that
  opens it; vendors named with their role ("Telnyx, the phone carrier", "Vapi, the voice provider"), never raw IDs or
  permission names on screen; both owners are "a Zella Voice owner" (never "partner", "First owner", "Second owner").
- Built on `claude/ai-phone-kit`, which includes #862 (`claude/providers-page`): merge #862 first. One fix to #862's
  code rode along: the Providers page's "this month" reads the viewer's zone, not the device clock (check-dates).
- Every read, action, reason, confirmation and stale or refused state is unchanged. The kit's classes the views use are
  in `web/src/admin/aiphone/kit.js`; `aiPhone.css` is removed (Automations kept its two page rules).
- Still in the old look, inside the kit page: the side panels and confirmations (the pop-up system: `Popup`,
  `GuardConfirm`), and the embedded `ProviderOrders`, `AgentDeliveries` and `AiTesting`. Follow up: rebuild them.
