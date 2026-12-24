// Small pieces the person's page shares.
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Card } from "@/components/ui/card";

export const Box = ({ title, action, children }) => <Card className="tw:gap-3 tw:p-5"><div className="tw:flex tw:min-h-9 tw:items-center tw:justify-between tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2>{action}</div>{children}</Card>;

// Before something is removed for good.
export const Ask = ({ title, yes, no = "Cancel", onYes, onNo, children }) => (
  <AlertDialog open onOpenChange={(open) => { if (!open) onNo(); }}>
    <AlertDialogContent className="zv">
      <AlertDialogHeader><AlertDialogTitle>{title}</AlertDialogTitle><AlertDialogDescription className="tw:break-words">{children}</AlertDialogDescription></AlertDialogHeader>
      <AlertDialogFooter><AlertDialogCancel className="tw:min-h-[var(--zella-tap-min)]">{no}</AlertDialogCancel><AlertDialogAction className="tw:min-h-[var(--zella-tap-min)]" onClick={onYes}>{yes}</AlertDialogAction></AlertDialogFooter>
    </AlertDialogContent>
  </AlertDialog>
);
