import { createContext, useContext } from "react";

// The failed payment stop (R12e) for the pages under the CRM shell: true while it is enforced, so the database refuses
// members' writes (R12b) and each page hides its write controls, as the shell does, with the banner's sentence
// (PAYMENT_STOP_READ_ONLY) where a hidden control leaves a gap (UX-3, UX-1). Writes the database still allows during
// the stop (opt-outs, NN-8) stay. False outside the shell and before the state is known.
export const PaymentStopped = createContext(false);
export const useStopped = () => useContext(PaymentStopped);
