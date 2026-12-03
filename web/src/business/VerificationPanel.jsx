// Business and owner verification for one business (owner decision 3 Dec 2026): it opens from the Verification button
// at the top right of the business page's header, in the admin's shared side panel (ui/Popup.jsx: focus moves in and
// stays inside, Escape closes it, focus goes back to the button, full width on a phone). What it shows moved here
// from the Overview tab's Verification card, unchanged: the business's registration and the owner's photo ID, each
// with what the server says about it, and Review or Upload. The decisions are the database's (NN-6).
import { Popup, CloseButton } from "../ui/Popup";
import { Tag } from "../ui/PopupParts";
import { navigate } from "../router";
import { Check, Empty } from "./shared";

const TAG = { success: "on", warning: "w", danger: "d", neutral: "" };

// verification: verificationOf(data) (business/verification.js). hasDocuments: the business sent any document, so
// Review (as the Overview card did). canAct: businesses.manage and not canceled.
export default function VerificationPanel({ name, businessId, verification, hasDocuments, canAct, onUpload, onClose }) {
  return (
    <Popup size="narrow" tint="cust" icon="verified_user" eyebrow={<span>{name}</span>} title="Verification"
      sub={<Tag tone={TAG[verification.tone] ?? ""}>{verification.word}</Tag>} onClose={onClose}
      footer={<>
        <CloseButton>Close</CloseButton>
        <span className="zp-sp" />
        {canAct && (hasDocuments
          // BIZ-31: Review opens the verification queue for this business; Upload keeps the wizard's step
          ? <button type="button" className="zp-btn" onClick={() => navigate(`/verification?business=${businessId}`)}>Review</button>
          : <button type="button" className="zp-btn" onClick={onUpload}>Upload</button>)}
      </>}>
      <p className="zp-p">The business's registration and the owner's photo ID.</p>
      {!verification.available ? (
        <Empty>Document storage isn't set up yet. Ask the Zella Voice team to finish it.</Empty>
      ) : (
        <ul className="op-checks">
          {verification.rows.map((r) => <Check key={r.kind} ok={r.ok} title={r.title} detail={r.detail} />)}
        </ul>
      )}
    </Popup>
  );
}
