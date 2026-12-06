// The guarded swap state machine (ARCHITECTURE.md section 6). Pure: the screen dispatches events, and `stepOf`
// says what the screen shows. Nothing here interprets protocol data beyond the outcome kinds the SDK returns.
import type { ProtocolError, SwapOutcome, SwapPreview, SwapRequest } from "@/protocol/boundary";

/** A simulation older than this must be repeated before signing: a UX ceiling. Before signing, the SDK also checks
 *  that the state the preview depends on is unchanged (`isPreviewCurrent`). */
export const PREVIEW_MAX_AGE_MS = 60_000;

export type Phase =
  | { name: "editing" }
  // `changed`: simulating again because the state changed after the last simulation (checked before signing).
  | { name: "simulating"; request: SwapRequest; changed?: boolean }
  | { name: "simulation-failed"; request: SwapRequest; error: ProtocolError }
  | { name: "simulated"; request: SwapRequest; preview: SwapPreview; at: number; changed?: boolean }
  | { name: "approving"; request: SwapRequest; preview: SwapPreview; hash?: `0x${string}` }
  | { name: "signing"; request: SwapRequest; preview: SwapPreview }
  | { name: "pending"; request: SwapRequest; preview: SwapPreview; hash: `0x${string}` }
  | { name: "done"; request: SwapRequest; outcome: SwapOutcome; hash: `0x${string}`; block: bigint }
  | { name: "tx-error"; request: SwapRequest; preview: SwapPreview; error: ProtocolError; during: "approval" | "swap" };

export type Event =
  | { type: "edit" }
  | { type: "simulate"; request: SwapRequest }
  | { type: "simulated"; preview: SwapPreview; at: number }
  | { type: "simulation-failed"; error: ProtocolError }
  | { type: "approve" }
  | { type: "approval-sent"; hash: `0x${string}` }
  | { type: "approved" }
  | { type: "sign" }
  | { type: "preview-stale" }
  | { type: "sent"; hash: `0x${string}` }
  | { type: "confirmed"; outcome: SwapOutcome; block: bigint }
  | { type: "tx-error"; error: ProtocolError };

export function reduce(p: Phase, e: Event): Phase {
  switch (e.type) {
    case "edit":
      // Editing invalidates any simulation, except while a transaction is in flight.
      return p.name === "signing" || p.name === "pending" || p.name === "approving" ? p : { name: "editing" };
    case "simulate":
      return p.name === "signing" || p.name === "pending" || p.name === "approving" ? p : { name: "simulating", request: e.request };
    case "simulated":
      return p.name === "simulating" ? { name: "simulated", request: p.request, preview: e.preview, at: e.at, ...(p.changed ? { changed: true } : {}) } : p;
    case "simulation-failed":
      return p.name === "simulating" ? { name: "simulation-failed", request: p.request, error: e.error } : p;
    case "approve":
      return p.name === "simulated" ? { name: "approving", request: p.request, preview: p.preview } : p;
    case "approval-sent":
      return p.name === "approving" ? { ...p, hash: e.hash } : p;
    case "approved":
      // After an approval is included, the swap is simulated again: allowance and pool state have moved on.
      return p.name === "approving" ? { name: "simulating", request: p.request } : p;
    case "sign":
      return p.name === "simulated" ? { name: "signing", request: p.request, preview: p.preview } : p;
    case "preview-stale":
      // The state changed since the simulation: nothing is sent; the swap is simulated again.
      return p.name === "signing" ? { name: "simulating", request: p.request, changed: true } : p;
    case "sent":
      return p.name === "signing" ? { name: "pending", request: p.request, preview: p.preview, hash: e.hash } : p;
    case "confirmed":
      return p.name === "pending" ? { name: "done", request: p.request, outcome: e.outcome, hash: p.hash, block: e.block } : p;
    case "tx-error":
      return p.name === "approving" || p.name === "signing" || p.name === "pending"
        ? { name: "tx-error", request: p.request, preview: p.preview, error: e.error, during: p.name === "approving" ? "approval" : "swap" }
        : p;
  }
}

/** What the screen shows for a phase. `now` is the client clock, used only for the staleness rule. */
export type Step =
  | "edit"
  | "simulating"
  | "simulation-failed"
  | "blocked"
  | "stale"
  | "needs-approval"
  | "approving"
  | "ready"
  | "signing"
  | "pending"
  | "done"
  | "tx-error";

export function stepOf(p: Phase, now: number): Step {
  switch (p.name) {
    case "editing":
      return "edit";
    case "simulating":
      return "simulating";
    case "simulation-failed":
      return "simulation-failed";
    case "simulated":
      if (p.preview.predicted.kind === "failed") return "blocked";
      if (now - p.at > PREVIEW_MAX_AGE_MS) return "stale";
      return p.preview.needsApproval ? "needs-approval" : "ready";
    default:
      return p.name;
  }
}

/** The sentence announced in the live region for each step (DESIGN_SYSTEM.md section 9). */
export const announcements: Record<Step, string> = {
  edit: "",
  simulating: "Simulating the guarded swap.",
  "simulation-failed": "The simulation could not be completed.",
  blocked: "The simulation predicts that this swap would fail. It cannot be sent.",
  stale: "The simulation is more than a minute old. Simulate again before sending.",
  "needs-approval": "Simulation complete. The router needs an allowance for the input token first.",
  approving: "Waiting for the approval in your wallet and on the network.",
  ready: "Simulation complete. Review the prediction, then send the guarded swap.",
  signing: "Confirm the transaction in your wallet.",
  pending: "Transaction sent. Waiting for it to be included in a block.",
  done: "Transaction included. The outcome below is decoded from the receipt.",
  "tx-error": "The transaction was not completed.",
};
