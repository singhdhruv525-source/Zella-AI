const tz = (r.business && r.business.timezone) || 'America/New_York';
const start = new Date(r.appointment && r.appointment.start_time);
if (isNaN(start.getTime())) return skip('invalid_appointment_time');
const date = start.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric', timeZone: tz });
// The business's zone is named when the customer's own zone is known and different (audit row 37, COM-3).
const zoned = !!(r.customer && r.customer.timezone) && r.customer.timezone !== tz;
const time = start.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: tz, ...(zoned ? { timeZoneName: 'short' } : {}) });
const label = (r.appointment.title || 'appointment').toString().trim().slice(0, 80) || 'appointment';
