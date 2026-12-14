# 14 Dec 2026: Create Business review fixes (CodeAnt on the combined branch)

- Texting registration: `setup_load` and `business_detail` (businesses.view) no longer return the full tax ID (EIN),
  only whether one is saved and its last 4 digits; the step shows "Saved, ending 1234" with Replace. A save without a
  new tax ID keeps the saved one: the edge function reads it and sends it again, because `zella_setup_save_texting`
  writes the tax ID it is given and an empty one clears it. Open: a `keep` in the SQL save would make this atomic (the
  edge read and the save are two steps); there is no way to remove a saved tax ID from the screen yet.
- The texting form is offered only when the details table exists (not when only `texting_registrations` does).
- `setup_save_integrations`: a `part` or `textsCustomers` that is sent but not valid is refused (400), never saved as
  an older no-part save or replaced by the industry's default.
- The US phone box refuses what the database's US rule refuses (Canada, the Caribbean, Bermuda, premium, N11), using
  the edge function's own copy (`us_number.ts`), and keeps a business or owner phone saved before the rule while it
  isn't changed.
- Asking to submit or deciding a texting request leaves no unsaved changes; the unsaved changes dialog keeps its
  destination when a check stops Save changes; a step the admin moves to takes focus on its heading.
- Lesson: `tests/browser/wizard-journey.cjs` still read the old step rail (`.wiz-stepper`, `.wiz-progress`); it now reads
  the group stepper. It was not run here (no browser database on this machine).
- A texting details read that fails (the table is there) returns `readFailed`: the step shows no form and Save and
  continue saves nothing, so a blank form never writes over saved details.
- `business_detail` reads the main location's active number on its own when the numbers list hits its cap, and the
  setup number panel offers a purchase only once the business's numbers were read (the same approach as #832). The
  forwarding guide starts with no phone company chosen.
