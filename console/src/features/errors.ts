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
  return "Protocol data could not be read.";
}
