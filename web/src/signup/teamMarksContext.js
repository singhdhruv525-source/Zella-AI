// The "Filled in by Zella Voice" marks, shared by the banner (TeamFilled.jsx) and the checklist's Submit, which
// loads them again when the server refuses Submit for unchecked team steps (CodeAnt on PR 935, 5006592365).
import { createContext, useContext } from "react";

export const Marks = createContext({ rows: [], confirm: null, go: null, error: "", loadError: false, reload: null, loading: false });
export const useTeamMarks = () => useContext(Marks);
