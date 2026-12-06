// Outcome and refusal wording (DESIGN_SYSTEM.md section 4, binding). The SDK classifies; this file only chooses
// words. A refusal or a non-conforming swap is never worded as a violation.
import type { NonConformity, ProtocolError, Refusal, SwapOutcome } from "@/protocol/boundary";

export const refusalWords: Record<Refusal, string> = {
  "hook-not-active": "the hook is not active",
  "code-hash-mismatch": "the hook's code changed since registration",
  "not-bonded": "the hook's bond does not count",
  "deadline-expired": "the deadline passed",
  "zero-amount": "the amount is zero",
  "unsupported-currency": "native ETH pools are not supported",
  "invalid-recipient": "the recipient is not a valid address",
  "limit-not-met": "your own limit was not met",
  "meter-cap": "the swap is too large to measure (step or tick-crossing limit); split it",
  "meter-price-limit": "the price limit is outside the range the meter accepts",
  "meter-invalid-fee": "the pool's fee cannot be measured",
  "pool-not-initialized": "the pool is not initialized",
};

export const nonConformityWords: Record<NonConformity, string> = {
  "baseline-partial-fill": "the pool cannot fill the whole amount at the hallmark's maximum fee",
  "swap-failed": "the hook or the pool reverted",
  "actual-partial-fill": "the swap filled only part of the amount",
  "unexpected-failure": "an unexpected failure inside the measured swap",
  "pool-fee-above-hallmark": "the pool's fee is above the hallmark",
};

export type Tone = "ok" | "bad" | "bad-outline" | "warn" | "neutral";

export interface Wording {
  tone: Tone;
  title: string;
  text: string;
}

export function errorWording(e: ProtocolError): Wording {
  switch (e.kind) {
    case "refused":
      return { tone: "warn", title: `Refused before the swap: ${refusalWords[e.reason]}`, text: "No tokens moved and nothing was recorded against the hook." };
    case "non-conforming":
      return { tone: "warn", title: `Not measured: ${nonConformityWords[e.reason]}. Nothing was recorded.`, text: "No tokens moved. A failed or unmeasured swap is not a violation." };
    case "wallet":
      return { tone: "neutral", title: "Rejected in the wallet", text: `${e.message} Nothing was sent.` };
    case "rpc":
      return { tone: "neutral", title: "The network request failed", text: `${e.message}${e.retryable ? " Wait a moment, then try again." : ""}` };
    case "deployment":
      return { tone: "neutral", title: "The Assay deployment cannot be used on this network", text: e.message };
    case "token":
      return e.reason === "insufficient-balance"
        ? { tone: "neutral", title: "Your balance of the input token is too low", text: "Nothing was sent. A failed swap is not a violation." }
        : { tone: "neutral", title: "The input token could not be transferred", text: "The token refused the transfer to the router. Nothing was recorded against the hook." };
    case "invalid-request":
      return { tone: "neutral", title: "The request is not valid", text: e.message };
    case "registry":
    case "vault":
      return { tone: "neutral", title: `The ${e.kind} refused the request`, text: `Error ${e.name}.` };
    default:
      return { tone: "neutral", title: "The request failed", text: "The failure could not be identified. Nothing was recorded against the hook." };
  }
}

/** Wording for an outcome. `predicted` words it as a simulation result, never as a fact. */
export function outcomeWording(o: SwapOutcome, predicted: boolean): Wording {
  if (o.kind === "failed") {
    const w = errorWording(o.error);
    return predicted ? { ...w, title: `Simulation: ${lower(w.title)}`, text: `Sending this swap would fail. ${w.text}` } : w;
  }
  if (o.kind === "executed") {
    return predicted
      ? { tone: "ok", title: "Simulation: would execute within the hallmark", text: "A simulation is a prediction from the current state. The result is only known after the transaction is included." }
      : { tone: "ok", title: "Executed within the hallmark", text: "The swap settled. The tokens moved as shown." };
  }
  if (o.kind === "violation-recorded") {
    return predicted
      ? {
          tone: "bad",
          title: "Simulation: would record a violation",
          text: "Sending this swap would move no tokens. It would record a violation against the hook, suspend it and freeze its bond, naming the reporter below as bounty recipient.",
        }
      : {
          tone: "bad",
          title: "Violation recorded",
          text: "The swap was undone and no tokens moved. The hook is suspended and its bond frozen. The reporter below can receive the bounty after the bond is settled.",
        };
  }
  return predicted
    ? { tone: "bad-outline", title: "Simulation: would measure a violation that is not recorded", text: "Sending this swap would move no tokens, and the registry would not record the violation." }
    : { tone: "bad-outline", title: "Violation measured, not recorded", text: "The swap was undone and no tokens moved, but the registry did not record the violation." };
}

const lower = (s: string) => s.charAt(0).toLowerCase() + s.slice(1);
