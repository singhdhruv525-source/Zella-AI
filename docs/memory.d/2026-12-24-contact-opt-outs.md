# 24 Dec 2026: one opt out rule for every Call, Text and Email link (NN-8)

- These links open the team member's own phone or mail app, so nothing is checked when they are used. Each page read the customer's switches by
  itself; Home and the Call button of Check ins read nothing, and only Messages read the consent record.
- Now `web/src/crm/ContactLink.jsx` is the only way to make one. It asks `zella_contact_choices` and is a link only once the database said yes; a
  failed or missing answer is never a yes. Otherwise the button is greyed out and says why when pressed (D-378). A web test refuses any other `tel:`, `sms:` or `mailto:` link to a customer.
- Customers who share a number or an address are closed together (review of #1006): one of them opting out closes the button for all of them, as two records are often one person.
  Sending itself (`zella_can_contact`) reads a shared consent record that way, and with `sql/zella_shared_opt_outs.sql` (D-384) the switches on the other record too.
- The web app needs the database file first: without it every such button stays greyed out.
- **Lesson:** a rule copied into JavaScript needed three corrections in one day (the record, the 200 row limit, each channel by itself). Ask the
  database for the answer, not for the rows.
- Proved locally: the suite on PostgreSQL 16 and 17, web tests, and a browser with made up answers. Not run against staging or a real phone.
