// Display selection for hooks: words, tones, filters and sorting over fields the SDK provides. No protocol logic:
// guardability, status and bonds come from the SDK as they are.
import type { StatusTone } from "@/components/Status";
import type { HookStatus, HookSummary } from "@/protocol/boundary";

export const statusWord: Record<HookStatus, string> = {
  registered: "Registered",
  active: "Active",
  suspended: "Suspended",
  revoked: "Revoked",
};

export const statusTone: Record<HookStatus, StatusTone> = {
  registered: "neutral",
  active: "ok",
  suspended: "bad",
  revoked: "neutral",
};

export interface HookFilter {
  status: HookStatus | "all";
  guardableOnly: boolean;
  pendingOnly: boolean;
}

export const noFilter: HookFilter = { status: "all", guardableOnly: false, pendingOnly: false };

export function filterHooks(hooks: readonly HookSummary[], f: HookFilter): HookSummary[] {
  return hooks.filter(
    (h) =>
      (f.status === "all" || h.status === f.status) &&
      (!f.guardableOnly || h.guardable) &&
      (!f.pendingOnly || h.pendingLoosening !== undefined),
  );
}

export type SortKey = "name" | "strikes" | "bond";
export interface Sort {
  key: SortKey;
  descending: boolean;
}

const byName = (a: HookSummary, b: HookSummary) => (a.name ?? a.label).localeCompare(b.name ?? b.label);

/** Stable sort; ties fall back to the name, so the order never depends on the input order. */
export function sortHooks(hooks: readonly HookSummary[], sort: Sort): HookSummary[] {
  const dir = sort.descending ? -1 : 1;
  const compare = (a: HookSummary, b: HookSummary): number => {
    if (sort.key === "strikes") return (a.strikes - b.strikes) * dir || byName(a, b);
    if (sort.key === "bond") return (a.bondWei === b.bondWei ? 0 : a.bondWei < b.bondWei ? -1 : 1) * dir || byName(a, b);
    return byName(a, b) * dir;
  };
  return [...hooks].sort(compare);
}

/** Counts by status for the overview, in lifecycle order. */
export function countByStatus(hooks: readonly HookSummary[]): { status: HookStatus; count: number }[] {
  return (["active", "registered", "suspended", "revoked"] as const).map((status) => ({
    status,
    count: hooks.filter((h) => h.status === status).length,
  }));
}
