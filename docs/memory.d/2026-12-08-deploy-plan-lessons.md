# 8 Dec 2026: two lessons from the deploy plan (D-266)

- **A merge that adds a pending file adds it to the order file in the same pull request (8 Dec 2026):** #726 merged on
  7 Dec without adding `zella_merge_ledger` and `zella_form_lead_match` to `docs/admin/deploy-order.txt`, and main's
  `sql/MANIFEST` lacked the two files applied on 7 Dec, so main could not run its own release rehearsal until #729
  (found by the deploy plan, D-266). Check the order (now one file per change in
  `docs/admin/deploy-order.d/`, D-275) and MANIFEST before handing a pull request to the owner.
- **One refusal can hide another (8 Dec 2026):** `zella_brand_name_full`'s clash with the date files on
  `zella_capture_lead` only showed once #288 let the date files past the business clock refusal. Rerun the rehearsal
  with the fixing pull requests merged in, not only on main.
