// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { useMemo } from "react";
import { Badge, Section, Toggle } from "./fields";
import { MODULE_DEPENDENCIES } from "./options";

export function ModulesStep({ modules, onChange }) {
  const bySlug = useMemo(() => new Map(modules.map((m) => [m.slug, m])), [modules]);

  const requiredBy = (module) =>
    modules.filter(
      (other) => other.enabled && (MODULE_DEPENDENCIES[other.slug] || []).includes(module.slug)
    );

  const toggle = (module, enabled) => {
    const next = new Map(modules.map((m) => [m.slug, { ...m }]));
    next.get(module.slug).enabled = enabled;

    if (enabled) {
      const stack = [module.slug];
      while (stack.length) {
        for (const dependency of MODULE_DEPENDENCIES[stack.pop()] || []) {
          const dep = next.get(dependency);
          if (dep && !dep.enabled) {
            dep.enabled = true;
            stack.push(dependency);
          }
        }
      }
    }
    onChange(modules.map((m) => next.get(m.slug)));
  };

  if (!modules.length) {
    return (
      <Section title="Modules">
        <div className="owner-empty-state">
          <strong>No modules are configured for this industry yet</strong>
          <p>Add modules to the industry in Industry configuration, then return here.</p>
        </div>
      </Section>
    );
  }

  return (
    <Section
      title="Modules"
      description="Choose which parts of the CRM this business gets. Modules a selected feature needs are turned on automatically."
      aside={<Badge>{modules.filter((m) => m.enabled).length} of {modules.length} on</Badge>}
    >
      <div className="wiz-module-grid">
        {modules.map((module) => {
          const dependents = requiredBy(module);
          const needs = (MODULE_DEPENDENCIES[module.slug] || [])
            .map((slug) => bySlug.get(slug)?.name)
            .filter(Boolean);

          return (
            <div key={module.id} className={`wiz-module ${module.enabled ? "on" : ""}`}>
              <div className="wiz-module-top">
                <strong>{module.name}</strong>
                <Toggle
                  checked={module.enabled}
                  label={module.name}
                  disabled={module.enabled && dependents.length > 0}
                  onChange={(enabled) => toggle(module, enabled)}
                />
              </div>
              {module.description && <p>{module.description}</p>}
              {needs.length > 0 && <small>Needs {needs.join(", ")}</small>}
              {module.enabled && dependents.length > 0 && (
                <small>Required by {dependents.map((d) => d.name).join(", ")}</small>
              )}
            </div>
          );
        })}
      </div>
    </Section>
  );
}
