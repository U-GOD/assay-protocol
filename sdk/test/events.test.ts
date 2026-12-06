import { describe, expect, it } from "vitest";
import type { PublicClient } from "viem";
import { isHeadLag, LogScanner, ScanError } from "../src/events.js";

const lag = Object.assign(new Error("RPC Request failed."), {
  details: "block range extends beyond current head block: requested 12281832, head 12281831",
});

function client(replies: (unknown[] | Error)[]) {
  const calls: unknown[] = [];
  const c = {
    request: async (args: unknown) => {
      calls.push(args);
      const r = replies.shift();
      if (r instanceof Error) throw r;
      return r ?? [];
    },
  } as unknown as PublicClient;
  return { c, calls };
}

describe("LogScanner and a lagging RPC node", () => {
  it("recognises a range past the serving node's head, directly or as a cause", () => {
    expect(isHeadLag(lag)).toBe(true);
    expect(isHeadLag(new Error("wrapper", { cause: lag }))).toBe(true);
    expect(isHeadLag(new Error("execution reverted"))).toBe(false);
  });

  it("asks again when the node serving eth_getLogs is behind the head", async () => {
    const { c, calls } = client([lag, []]);
    const s = new LogScanner(c, ["0x0000000000000000000000000000000000000001"], 10n, 100n);
    await expect(s.scanTo(20n)).resolves.toEqual([]);
    expect(calls).toHaveLength(2);
    expect(s.head).toBe(20n);
  }, 10_000);

  it("does not retry other errors", async () => {
    const { c, calls } = client([new Error("execution reverted")]);
    const s = new LogScanner(c, ["0x0000000000000000000000000000000000000001"], 10n, 100n);
    await expect(s.scanTo(20n)).rejects.toBeInstanceOf(ScanError);
    expect(calls).toHaveLength(1);
    expect(s.head).toBe(9n);
  });
});
