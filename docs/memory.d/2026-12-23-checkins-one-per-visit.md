# #285 brought up to date: at most one check-in after a visit (D-104)

- Built, not applied. The seven functions it edits are unchanged on production, except the admin retry check, which has
  `sql/zella_brand_name_full.sql`'s version now (the file already took it).
- Order: `sql/zella_text_unknown.sql` (#950) goes first, since it refuses this file's policy trigger. This file takes production's
  trigger or that file's, and ends at the same function either way.
- A check-in whose text may have gone (`unknown`, #950) counts as the visit's check-in, so nothing sends a second one.
