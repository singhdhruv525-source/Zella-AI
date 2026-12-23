# Add ons, layout A (16 Dec 2026)

The owner chose layout A of `/dev/mockups/create-addons-kit` ("build it a"). The Add ons step is rebuilt from the
shadcn UI Kit's checkout and shopping cart pieces: a Card of Item rows a group, Add or a 44px quantity, the server's
total in a summary Card beside the list, and on a phone a bar with the monthly total at the bottom. The number picker
for extra numbers uses kit parts too and shows numbers the US way; it also serves the business page's Add ons card.
What the step loads and saves (`business_addons_quote`, `setup_save_addons`, the database's rules) is unchanged; the
business page's own Stepper keeps its older styles for now.

Open: the price list's own names contain hyphens ("Follow-up Plus", "Win-back", "Toll-free", "two-way sync"), which
the screen shows as they are; the owner was asked whether to change them in the price list (a database change).
