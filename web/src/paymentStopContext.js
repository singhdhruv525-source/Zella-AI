import { createContext, useContext } from "react";
import { paymentStopNote } from "./paymentStop";

// The failed payment stop (R12e) for the pages under the CRM shell: true while it is enforced, so the database refuses
// members' writes (R12b) and each page hides its write controls, as the shell does, with the line for the person's role
// (<PaymentStopNote />) where a hidden control leaves a gap (UX-3, UX-1; D-152). Writes the database still allows during
// the stop (opt-outs, NN-8) stay. False outside the shell and before the state is known.
export const PaymentStopped = createContext(false);
export const useStopped = () => useContext(PaymentStopped);
// the signed in person's role in this business, for the line's words (no billing words below admin, D-152)
export const PaymentStopRole = createContext(null);
export const usePaymentStopNote = () => paymentStopNote(useContext(PaymentStopRole));
