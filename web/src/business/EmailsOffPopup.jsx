// The "Invitation emails are off" pop-up (owner decision D-187, 5 Dec 2026): Send again while invitation emails are
// off sent and changed nothing. A Zella Voice owner gets Open Switches (it only goes there; nothing is turned on from
// here, NN-3); any other admin is told to ask an owner. One pop-up for the business page and Settings, Business
// onboarding (ARC-7). Words: copy/inviteOutcome.js (emailsOffPopup).
import { CloseButton, Popup } from "../ui/Popup";
import { navigate } from "../router";
import { keepBrand } from "../ui/popupLogic";
import { emailsOffPopup } from "../copy/inviteOutcome";

// owner: the signed in admin can turn switches on (the server's flag); expires: the invitation's expiry, formatted, or ""
export default function EmailsOffPopup({ owner = false, expires = "", onClose }) {
  const off = emailsOffPopup(owner ? "owner" : "admin", expires);
  return (
    <Popup size="dialog" tint="calm" icon="info" title={off.title} onClose={onClose}
      footer={<>
        <CloseButton>{off.close}</CloseButton>
        <span className="zp-sp" />
        {off.open && <button type="button" className="zp-btn" onClick={() => { onClose(); navigate("/ai-phone/switches"); }}>{off.open}</button>}
      </>}>
      <p className="zp-p">{keepBrand(off.body)}</p>
    </Popup>
  );
}
