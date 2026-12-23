# 15 Dec 2026: a bought number goes on its business's messaging profile only after it is assigned (#823)

- A completed purchase is not yet a business number: `zella_number_order_finish` records the order only, and the number
  becomes one of the business's numbers when it is assigned on Numbers (`zella_admin_number_assign`). So the purchase
  path can put only the business's numbers already active on its profile; the number just bought is counted as not on
  the profile on the Texting card, with "Put numbers on the profile", once it is assigned. Assigning does not call
  Telnyx today.
- `zella_messaging_profile_attached` reads the numbers with their rows FOR SHARE, so a number move or pause in flight is
  waited for; a number that left the business is named back, not recorded. What the database can't undo: at Telnyx that
  number now sits on the old business's profile until it is put on its new business's profile (that business's Texting
  card counts it as not on its profile). The number move does not call Telnyx.
- The Texting card reads whether the Telnyx key is set and number orders are on (booleans only) and offers no action
  while either is off.
