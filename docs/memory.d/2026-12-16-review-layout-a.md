# Review, layout A (16 Dec 2026)

The owner chose layout A of `/dev/mockups/create-review-kit` ("a"). The last Create Business step is rebuilt from the
shadcn UI Kit: the checklist grouped as the step rail (Business, Owner, Phone number, AI receptionist, Before calls),
each row with its badge (grey for not yet and optional, red only for something that failed) and Edit; beside it a Finish
card that stays in view, with what still blocks finishing (each with Open and the step's name), what finishing does
(the invitation; the workspace becomes active only once it is sent), the readiness ladder and the Finish button, which
moved there from the wizard's footer.

The finish rules moved into the database (`sql/zella_setup_finish_check.sql`, built, not applied): before, only the edge
function (owner_invite.ts) checked them. The Review step reads the database's list (`setup_finish_check`); the screen
adds only what it alone knows (unsaved changes, the plan still being checked). Finish asks the database first and keeps
its own checks too, so until the function is applied nothing changes.

Next, as the owner agreed: a live business gets its own edit panels on its business page instead of reopening the
setup wizard (mock-ups first).
