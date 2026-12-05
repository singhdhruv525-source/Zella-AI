import { usePaymentStopNote } from "./paymentStopContext";

// The line a page shows where the payment stop hides its writes, in the words for the person's role (D-152).
export function PaymentStopNote() {
  return usePaymentStopNote();
}
