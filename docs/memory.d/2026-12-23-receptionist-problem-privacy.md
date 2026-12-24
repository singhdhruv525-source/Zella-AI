# #291 brought up to date: a plain apology instead of the technical reason (D-107)

- Built, not applied. Production's `zella_assistant_delivery_status` and `agent_config_versions` (13 columns, its grants) are still
  what the file was written for, so its SQL is unchanged.
- Deploy the web app first: `BusinessReceptionist.jsx` live today still asks for `sync_error`, and the file takes that column away.
- It adds a notice to the owner's existing receptionist editor in the words the owner chose; no new screen.
