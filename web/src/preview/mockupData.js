// Sample figures for the phase 1 mock-ups (development only). Every row maps to a feature Zella Voice has today
// (docs/superpowers/specs/crm-feature-map.md): Today's operations (zella_today_operations), calls, callers waiting for
// a person, follow ups, check ins, dispatch, tables. The names are invented samples, never customer data.

export const MOCK = {
  dental: {
    date: "Tuesday, December 9",
    changes: [
      { id: "w", icon: "support_agent", count: 2, label: "callers waiting for a person" },
      { id: "n", icon: "person_add", count: 3, label: "new patients since yesterday" },
      { id: "c", icon: "phone_callback", count: 1, label: "callback due before noon" },
    ],
    tiles: [
      { label: "Appointments today", value: 18, previous: 15, icon: "calendar_today" },
      { label: "Checked in", value: 6, icon: "how_to_reg" },
      { label: "New patients this week", value: 4, previous: 6, icon: "person_add" },
      { label: "Calls answered by Ava", value: 42, previous: 37, icon: "record_voice_over", live: true },
    ],
    listTitle: "Appointments today",
    list: [
      { time: "9:00 AM", who: "Maya Chen", what: "Cleaning", by: "Dr. Patel", status: "Checked in" },
      { time: "9:30 AM", who: "Jordan Ellis", what: "Filling", by: "Dr. Patel", status: "Confirmed" },
      { time: "10:15 AM", who: "Sam Rivera", what: "New patient exam", by: "Dr. Okafor", status: "Waiting for reply" },
      { time: "11:00 AM", who: "Priya Nair", what: "Crown fitting", by: "Dr. Okafor", status: "Confirmed" },
    ],
  },
  hvac: {
    date: "Tuesday, December 9",
    changes: [
      { id: "w", icon: "support_agent", count: 1, label: "caller waiting for a person" },
      { id: "n", icon: "person_add", count: 4, label: "new leads since yesterday" },
      { id: "c", icon: "local_shipping", count: 3, label: "technicians on the way" },
    ],
    tiles: [
      { label: "Service calls today", value: 9, previous: 7, icon: "calendar_today" },
      { label: "HVAC jobs in progress", value: 3, icon: "local_shipping" },
      { label: "Leads this week", value: 7, previous: 5, icon: "filter_alt" },
      { label: "Calls answered by Ava", value: 31, previous: 34, icon: "record_voice_over", live: true },
    ],
    listTitle: "Service calls today",
    list: [
      { time: "8:00 to 10:00 AM", who: "Lena Brooks", what: "No heat, furnace", by: "Marco", status: "On site" },
      { time: "10:00 AM to 12 PM", who: "Oak Street Apartments", what: "AC maintenance", by: "Dana", status: "On the way" },
      { time: "1:00 to 3:00 PM", who: "Victor Hale", what: "Thermostat install", by: "Marco", status: "Confirmed" },
      { time: "3:00 to 5:00 PM", who: "Ruth Gomez", what: "Estimate, new system", by: "Unassigned", status: "Needs a technician" },
    ],
  },
  restaurant: {
    date: "Tuesday, December 9",
    changes: [
      { id: "w", icon: "support_agent", count: 1, label: "caller waiting for a person" },
      { id: "n", icon: "event_seat", count: 6, label: "new reservations since lunch" },
      { id: "c", icon: "hourglass_top", count: 4, label: "parties on the waitlist" },
    ],
    tiles: [
      { label: "Reservations tonight", value: 46, previous: 39, icon: "calendar_today" },
      { label: "Tables seated", value: 12, icon: "table_restaurant" },
      { label: "Waitlist", value: 4, icon: "hourglass_top" },
      { label: "Calls answered by Ava", value: 58, previous: 51, icon: "record_voice_over", live: true },
    ],
    listTitle: "Reservations tonight",
    list: [
      { time: "6:00 PM", who: "Ahmed, party of 4", what: "Table 12, window", by: "Birthday", status: "Seated" },
      { time: "6:30 PM", who: "Kowalski, party of 2", what: "Table 3", by: "", status: "Confirmed" },
      { time: "7:00 PM", who: "Harper, party of 8", what: "Private room", by: "Deposit paid", status: "Confirmed" },
      { time: "7:15 PM", who: "Lin, party of 3", what: "Bar seating", by: "", status: "Waiting for reply" },
    ],
  },
  "beauty-salon": {
    date: "Tuesday, December 9",
    changes: [
      { id: "w", icon: "support_agent", count: 1, label: "caller waiting for a person" },
      { id: "n", icon: "person_add", count: 2, label: "new clients since yesterday" },
      { id: "c", icon: "hourglass_top", count: 3, label: "clients on the waitlist" },
    ],
    tiles: [
      { label: "Appointments today", value: 22, previous: 20, icon: "calendar_today" },
      { label: "Checked in", value: 8, icon: "how_to_reg" },
      { label: "Waitlist", value: 3, icon: "hourglass_top" },
      { label: "Calls answered by Ava", value: 27, previous: 22, icon: "record_voice_over", live: true },
    ],
    listTitle: "Appointments today",
    list: [
      { time: "9:00 AM", who: "Grace Kim", what: "Cut and color", by: "Alex", status: "Checked in" },
      { time: "10:30 AM", who: "Tom Becker", what: "Beard trim", by: "Jules", status: "Confirmed" },
      { time: "11:00 AM", who: "Sofia Russo", what: "Balayage", by: "Alex", status: "Confirmed" },
      { time: "1:00 PM", who: "Nia Thompson", what: "Blowout", by: "Jules", status: "Waiting for reply" },
    ],
  },
};

export const WAITING = [
  { who: "Caller from (555) 010 2040", why: "Asked to speak to someone about a bill", ago: "4 min ago" },
  { who: "Caller from (555) 010 7781", why: "Wants to change a booking Ava couldn't move", ago: "11 min ago" },
];

export const FOLLOW_UPS = [
  { what: "Call back about yesterday's missed call", due: "Due 11:30 AM", status: "Due" },
  { what: "Send the estimate that was promised on a call", due: "Due today", status: "Pending" },
];
