import { useCallback, useSyncExternalStore } from "react";
import { readDraft, watchDrafts } from "./messageModel";

// What is being written under a key (messageModel.js), on screen as it changes, from anywhere.
export const useDraft = (key) => useSyncExternalStore(watchDrafts, useCallback(() => readDraft(key), [key]));
