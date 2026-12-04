import { useEffect, useState } from "react";
import { supabase } from "./supabase";
import { emergencyPolicyFrom } from "./emergencyPolicy.js";

// Asks the server once per screen how emergencies are handled: "always", "setting" or "unknown" (null while asking).
export function useEmergencyPolicy() {
  const [policy, setPolicy] = useState(null);
  useEffect(() => {
    let live = true;
    supabase.rpc("zella_emergencies_always_on").then((r) => live && setPolicy(emergencyPolicyFrom(r)), () => live && setPolicy("unknown"));
    return () => { live = false; };
  }, []);
  return policy;
}
