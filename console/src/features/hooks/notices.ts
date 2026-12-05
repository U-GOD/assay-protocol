// Which states of a hook to explain, most severe first. Every condition is a field the SDK returns; the words follow
// docs/OPERATORS.md and the contracts. Dates are shown as given; nothing is compared with the current time.
import { formatEth, formatUtc, shortAddress } from "@/components/format";
import type { HookDetail } from "@/protocol/boundary";

export interface Notice {
  tone: "bad" | "warn" | "neutral" | "ok";
  title: string;
  text: string;
}

export function hookNotices(h: HookDetail): Notice[] {
  const out: Notice[] = [];
  if (h.status === "revoked") {
    out.push(
      h.revocation === "violations"
        ? { tone: "bad", title: "Revoked after three strikes", text: "Revoked permanently after its third recorded violation. The router refuses this hook, and its label can never name another hook." }
        : { tone: "neutral", title: "Retired by its operator", text: "Revoked permanently at its operator's request. The router refuses this hook, and its label can never name another hook." },
    );
  }
  if (h.status === "suspended") {
    const since = h.suspendedAt === undefined ? "" : ` since ${formatUtc(h.suspendedAt)}`;
    const reinstate =
      h.reinstateAt === undefined
        ? ""
        : ` The operator can reinstate it from ${formatUtc(h.reinstateAt)}; it then needs a new bond and activation before the router accepts it again.`;
    out.push({ tone: "bad", title: "Suspended after a recorded violation", text: `Suspended${since}, with ${h.strikes} of 3 strikes. The router refuses this hook.${reinstate}` });
  }
  if (h.bond.frozenAt !== undefined) {
    const reporter = h.bond.reporter ? ` Reporter: ${shortAddress(h.bond.reporter)}.` : "";
    const settle =
      h.bond.settleableAt === undefined
        ? ""
        : ` From ${formatUtc(h.bond.settleableAt)} anyone can settle it: 20% is credited to the reporter and 80% is burned. Settling is not available in this application yet.`;
    out.push({ tone: "bad", title: "Bond frozen", text: `${formatEth(h.bond.amountWei)} frozen at ${formatUtc(h.bond.frozenAt)}.${reporter}${settle}` });
  }
  if (h.status === "active" && !h.codeMatches) {
    out.push({ tone: "bad", title: "Code changed since registration", text: "The code at this address no longer matches the registered code hash, so the router refuses this hook." });
  }
  if (h.status === "registered") {
    out.push({ tone: "neutral", title: "Registered, not active", text: "No hallmark is in force yet. The router refuses this hook until its operator posts a bond and activates it." });
  }
  if (h.status === "active" && h.codeMatches && !h.guardable) {
    out.push({ tone: "warn", title: "Bond does not count", text: "The router refuses this hook until a bond of at least the minimum counts again." });
  }
  if (h.bond.withdrawableAt !== undefined && h.bond.frozenAt === undefined) {
    const started = h.bond.unbondingAt === undefined ? "" : ` at ${formatUtc(h.bond.unbondingAt)}`;
    out.push({
      tone: "warn",
      title: "Unbonding",
      text: `The operator started unbonding${started}. The bond keeps counting, and can still be frozen, until ${formatUtc(h.bond.withdrawableAt)}. From then on the router refuses this hook.`,
    });
  }
  if (h.pendingLoosening) {
    out.push({
      tone: "warn",
      title: "Loosening queued",
      text: `Hallmark v${h.pendingLoosening.hallmark.version} applies at ${formatUtc(h.pendingLoosening.eta)} without a further transaction. Until then the hallmark in force applies.`,
    });
  }
  if (out.length === 0 && h.guardable) {
    out.push({ tone: "ok", title: "Guardable now", text: "Active, bonded and running the registered code. Swaps through AssayRouter are measured against the hallmark in force." });
  }
  return out;
}
