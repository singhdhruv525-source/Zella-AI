// A new ticket for a business that asked for help by phone or email (owner, 20 Dec 2026, from the approved mock-up).
// The category is one of the fixed list; the edge function and the database check it again.
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { CATEGORIES, PRIORITIES } from "../../supportLabels";
import { TAP } from "./supportWords.js";

export function NewTicket({ draft, setDraft, businesses, busy, onSubmit, onCancel }) {
  const set = (k) => (e) => setDraft({ ...draft, [k]: e.target.value });
  return (
    <Card className="tw:max-w-[720px]">
      <CardHeader>
        <CardTitle><h2 tabIndex={-1} data-view-heading className="tw:m-0 tw:text-base tw:font-semibold tw:outline-none">New ticket</h2></CardTitle>
        <CardDescription>For a business that asked for help by phone or email. The business sees it in its dashboard.</CardDescription>
      </CardHeader>
      <CardContent>
        <form className="tw:grid tw:gap-3" onSubmit={onSubmit}>
          <div className="tw:grid tw:gap-1"><Label htmlFor="new-ticket-business">Business</Label>
            <NativeSelect id="new-ticket-business" required value={draft.businessId} onChange={set("businessId")}>
              <NativeSelectOption value="">Choose a business</NativeSelectOption>
              {businesses.map((b) => <NativeSelectOption key={b.id} value={b.id}>{b.name}</NativeSelectOption>)}
            </NativeSelect></div>
          <div className="tw:grid tw:gap-1"><Label htmlFor="new-ticket-subject">Subject</Label>
            <Input id="new-ticket-subject" className={TAP} required maxLength={200} value={draft.subject} onChange={set("subject")} /></div>
          <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <div className="tw:grid tw:gap-1"><Label htmlFor="new-ticket-category">Category</Label>
              <NativeSelect id="new-ticket-category" required value={draft.category} onChange={set("category")}>
                <NativeSelectOption value="">Choose</NativeSelectOption>
                {CATEGORIES.map(([k, v]) => <NativeSelectOption key={k} value={k}>{v}</NativeSelectOption>)}
              </NativeSelect></div>
            <div className="tw:grid tw:gap-1"><Label htmlFor="new-ticket-priority">Priority</Label>
              <NativeSelect id="new-ticket-priority" value={draft.priority} onChange={set("priority")}>
                {PRIORITIES.map(([k, v]) => <NativeSelectOption key={k} value={k}>{v}</NativeSelectOption>)}
              </NativeSelect></div>
          </div>
          <div className="tw:grid tw:gap-1"><Label htmlFor="new-ticket-description">What's wrong</Label>
            <Textarea id="new-ticket-description" rows={4} maxLength={5000} value={draft.description} onChange={set("description")} /></div>
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button type="submit" className={TAP} disabled={busy}>{busy ? "Creating" : "Create ticket"}</Button>
            <Button type="button" variant="ghost" className={TAP} disabled={busy} onClick={onCancel}>Cancel</Button>
          </div>
        </form>
      </CardContent>
    </Card>
  );
}
