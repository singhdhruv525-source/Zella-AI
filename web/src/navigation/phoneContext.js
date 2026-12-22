import { createContext, useContext } from "react";

// What the pages need to know about the phone layout, without each one asking the browser: whether it is a phone,
// and the toast above the bar (P21) for messages with Undo. Desktop and tablet get { phone: false } and pages keep
// their usual layout.
export const PhoneUi = createContext({ phone: false, toast: () => {} });
export const usePhoneUi = () => useContext(PhoneUi);

// The search box and main action of the list page that is open (customers, leads, records). The workspace holds the words,
// so they stay when the page is left and come back; the page's own heading (BusinessShared PageHead) draws them under it.
export const ListTools = createContext(null);
