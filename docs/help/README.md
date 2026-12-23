# Zella Voice help library

The only knowledge the Zella Voice assistant in the Help chat answers from (D-341, ARCHITECTURE §10.22). It is written
for businesses, from public facts only: what Zella Voice does, the plans, signing up, the card hold, billing rules and
setup. It never holds internal or admin documents, secrets, prices that are not on the current public price list, or
anything about one business or its customers.

Every file here except this README is bundled into the support-assistant edge function by
`node web/scripts/build-help-library.mjs`; `web/tests/helpLibrary.test.mjs` fails when the bundle is out of date or a
file holds anything that may not be there. Changing the words needs the owner's approval, like any screen text.
