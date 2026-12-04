// Two small contexts of the pop-up system. InPopup: true inside a Popup, so shared pieces (the admin's Facts) draw
// themselves as the pop-up's visual parts. AdminPopups: true inside the admin dashboard, where the settings Confirm
// uses the Popup; the business CRM keeps its own approved look (it never sets this).
import { createContext } from "react";

export const InPopup = createContext(false);
export const AdminPopups = createContext(false);
