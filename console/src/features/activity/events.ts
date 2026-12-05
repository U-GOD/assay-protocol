// Words for protocol events. The SDK decodes the logs; this file only names them and formats their fields.
import { formatPips } from "@/components/HallmarkMark";
import { formatEth, formatUtc, groupDigits, shortAddress } from "@/components/format";
import type { Hallmark, ProtocolEvent } from "@/protocol/boundary";

export type EventType = ProtocolEvent["type"];

export const eventTitle: Record<EventType, string> = {
  "hook-registered": "Hook registered",
  "hook-activated": "Hook activated",
  "hallmark-activated": "Hallmark in force",
  "hallmark-queued": "Loosening queued",
  "guarded-swap": "Guarded swap executed",
  violation: "Violation recorded",
  "violation-recording-failed": "Violation measured, not recorded",
  "hook-reinstated": "Hook reinstated",
  "hook-retired": "Hook retired",
  "hook-revoked": "Hook revoked",
  bonded: "Bond posted",
  "unbond-started": "Unbonding started",
  "unbond-cancelled": "Unbonding cancelled",
  withdrawn: "Bond withdrawn",
  frozen: "Bond frozen",
  settled: "Bond settled",
  claimed: "Bounty claimed",
};

/** Filter groups for the activity screen: each is a set of real event types. */
export const eventGroups: { id: string; label: string; types: EventType[] }[] = [
  { id: "swaps", label: "Guarded swaps", types: ["guarded-swap"] },
  { id: "violations", label: "Violations", types: ["violation", "violation-recording-failed"] },
  { id: "bonds", label: "Bonds and bounties", types: ["bonded", "unbond-started", "unbond-cancelled", "withdrawn", "frozen", "settled", "claimed"] },
  { id: "hallmarks", label: "Hallmarks", types: ["hallmark-activated", "hallmark-queued"] },
  { id: "lifecycle", label: "Hook lifecycle", types: ["hook-registered", "hook-activated", "hook-reinstated", "hook-retired", "hook-revoked"] },
];

const units = (v: bigint) => groupDigits(v.toString());
const hallmarkText = (h: Hallmark) =>
  `v${h.version}: LP fee at most ${formatPips(h.maxLpFeePips)}, extra cost at most ${h.maxExtraBps0to1} bp (0 to 1) and ${h.maxExtraBps1to0} bp (1 to 0)`;

/** One sentence with the event's facts. Swap and measurement amounts are in token base units. */
export function eventDetail(e: ProtocolEvent): string {
  switch (e.type) {
    case "hook-registered":
      return `Label ${e.label}, operator ${shortAddress(e.operator)}.`;
    case "hallmark-activated":
      return `${hallmarkText(e.hallmark)}.`;
    case "hallmark-queued":
      return `${hallmarkText(e.hallmark)}. Applies ${formatUtc(e.eta)}.`;
    case "guarded-swap":
      return `${units(e.amountIn)} in, ${units(e.amountOut)} out, baseline ${units(e.baseline)} (base units).`;
    case "violation": {
      const m = e.measurement;
      const strike = e.strikes === undefined ? "" : ` Strike ${e.strikes}.`;
      return `Measured ${units(m.actual)} against a bound of ${units(m.bound)} (base units), ${-m.marginBps} bp past the bound. The swap was undone.${strike}`;
    }
    case "violation-recording-failed":
      return "The swap was undone, but the registry did not record the violation.";
    case "bonded":
      return `${formatEth(e.amountWei)} added, ${formatEth(e.totalWei)} in total.`;
    case "withdrawn":
      return `${formatEth(e.amountWei)} returned to the operator.`;
    case "frozen":
      return `${formatEth(e.amountWei)} frozen. Reporter ${shortAddress(e.reporter)}.`;
    case "settled":
      return `${formatEth(e.bountyWei)} credited to reporter ${shortAddress(e.reporter)}, ${formatEth(e.burnedWei)} burned.`;
    case "claimed":
      return `${formatEth(e.amountWei)} sent to ${shortAddress(e.to)}.`;
    default:
      return "";
  }
}

