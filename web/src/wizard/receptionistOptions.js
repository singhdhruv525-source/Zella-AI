// The AI receptionist step's choices (moved from options.js on 16 Dec 2026, unchanged; options.js re-exports them).

export const PERSONALITIES = [
  ["professional", "Professional", "Clear, efficient and polite"],
  ["friendly", "Friendly", "Upbeat and approachable"],
  ["warm", "Warm", "Caring and reassuring"],
  ["casual", "Casual", "Relaxed and conversational"],
  ["premium", "Premium", "Polished, like a concierge"],
];

export const LANGUAGES = [
  ["en-US", "English"],
  ["es-US", "Spanish"],
  ["en-US+es-US", "English and Spanish"],
];

export const CAPABILITIES = [
  ["answer_questions", "Answer customer questions"],
  ["answer_calls", "Answer phone calls"],
  ["handle_sms", "Reply to text messages"],
  ["send_emails", "Send emails"],
  ["book_appointments", "Book appointments"],
  ["reschedule_appointments", "Reschedule appointments"],
  ["cancel_appointments", "Cancel appointments"],
  ["collect_customer_info", "Collect customer details"],
  ["follow_up_leads", "Follow up with leads"],
  ["take_messages", "Take messages for the team"],
];

export const ESCALATION_TRIGGERS = [
  ["customer_requests_human", "Caller asks for a person"],
  ["unknown_answer", "AI receptionist doesn't know the answer"],
  ["upset_customer", "Caller is upset"],
  ["emergency", "Emergency"],
  ["sensitive_issue", "Sensitive issue"],
  ["complex_request", "Complex request"],
  ["billing_question", "Billing question"],
];

export const TRANSFER_TYPES = [
  ["owner", "Business owner"],
  ["manager", "Manager"],
  ["team_member", "Specific team member"],
  ["phone_number", "A phone number"],
];

export const POLICIES = [
  ["cancellation", "Cancellation policy"],
  ["refund", "Refund policy"],
  ["payment", "Payment policy"],
  ["emergency", "Emergency policy"],
  ["appointment", "Appointment policy"],
  ["other", "Other information"],
];
