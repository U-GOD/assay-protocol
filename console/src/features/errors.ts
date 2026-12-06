// Presentation of read failures. The SDK classifies errors (SDK_BOUNDARY.md, ProtocolError); this file only chooses
// the words. It never interprets revert data.
import type { ProtocolError } from "@/protocol/boundary";

function asProtocolError(error: unknown): ProtocolError | null {
  return typeof error === "object" && error !== null && "kind" in error ? (error as ProtocolError) : null;
}

export function isRetryable(error: unknown): boolean {
  const e = asProtocolError(error);
  return e?.kind === "rpc" && e.retryable;
}

/** One plain sentence for a failed read. */
export function describeReadError(error: unknown): string {
  const e = asProtocolError(error);
  if (e?.kind === "rpc") {
    return e.retryable
      ? `The network is limiting requests. Wait a moment, then try again. (${e.message})`
      : `The network could not be read. (${e.message})`;
  }
  if (e?.kind === "deployment") {
    const why = {
      "wrong-chain": "The RPC endpoint serves a different chain than the deployment.",
      "missing-code": "The Assay contracts are not deployed at the configured addresses on this network.",
      wiring: "The contracts at the configured addresses are not one Assay deployment.",
      "not-configured": "This build has no Assay deployment configured for this.",
      "unsupported-rpc": "The RPC endpoint does not support a method the application needs.",
    }[e.reason];
    return `${why} (${e.message})`;
  }
  return "Protocol data could not be read.";
}
