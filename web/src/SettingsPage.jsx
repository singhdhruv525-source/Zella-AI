import { useEffect, useState } from "react";
import "./OwnerPages.css";
import { supabase } from "./supabase";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { navigate } from "./router";
import { Banner, Loading } from "./settings/SettingsKit";
import { friendlyError } from "./admin/adminOps";
import { movedTo } from "./settings/moved";
import { adminRoleLabel } from "./lib/platformOwner.js";
import { SettingsLayout } from "./settings/kit/SettingsParts.jsx";
import { sectionFrom } from "./settings/kit/settingsNav.js";
import PlatformSection from "./settings/kit/PlatformSection.jsx";
import RulesSection from "./settings/kit/RulesSection.jsx";
import DataSection from "./settings/kit/DataSection.jsx";
import LegalSection from "./settings/kit/LegalSection.jsx";
import SystemSection from "./settings/kit/SystemSection.jsx";
import AccountSection from "./settings/kit/AccountSection.jsx";

// Admin Settings (owner, 20 Dec 2026): only what is platform wide, on the owner's UI Kit settings page (a side menu and
// settings cards), in six sections at /settings/<section>: Platform, Rules, Data and privacy, Legal, System and Your
// account. Every page that repeated another menu section left Settings; its old address opens that section
// (settings/moved.js). Each section reads and saves through the owner-provision-business function or a database
// function, which checks the admin's role and permission first.

// The signed-in admin.
function useMe() {
  const [me, setMe] = useState(null);
  const [email, setEmail] = useState("");
  const [error, setError] = useState("");
  useEffect(() => {
    let live = true;
    callOwnerFunction("me_admin").then((m) => live && setMe(m)).catch((err) => live && setError(friendlyError(err)));
    supabase.auth.getUser().then(({ data }) => live && setEmail(data?.user?.email ?? ""));
    return () => { live = false; };
  }, []);
  return { me, email, error };
}

export default function SettingsPage({ section, sub, onSignOut }) {
  const moved = movedTo(section, sub);
  useEffect(() => { if (moved) navigate(moved, { replace: true }); }, [moved]);
  const { me, email, error } = useMe();
  if (moved) return <section className="owner-page"><Loading page /></section>;
  if (error) return <section className="owner-page"><Banner tone="error">Couldn't load Settings: {error}</Banner></section>;
  if (!me) return <section className="owner-page"><Loading page /></section>;
  const active = sectionFrom(section);
  const go = (path) => navigate(path);
  return (
    <SettingsLayout active={active} go={go} description={`Settings for all of Zella Voice, and your own account. Signed in as ${adminRoleLabel(me)}${me.mfa ? ", with two step sign in" : ""}.`}>
      {active === "platform" && <PlatformSection me={me} />}
      {active === "rules" && <RulesSection me={me} go={go} />}
      {active === "data" && <DataSection me={me} />}
      {active === "legal" && <LegalSection me={me} />}
      {active === "system" && <SystemSection me={me} go={go} />}
      {active === "account" && <AccountSection email={email} go={go} onSignOut={onSignOut} />}
    </SettingsLayout>
  );
}
