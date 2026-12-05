// listEvents: chunked, complete-or-rejected scans, newest first, served incrementally from the cache.
import { custom } from "viem";
import { describe, expect, it } from "vitest";
import { createAssayProtocol } from "../../src/index.js";
import { deployment, execute, isolate, manifest, request, rpcUrl, sdk, setHookFee } from "./chain.js";

isolate();

/** A transport that forwards to Anvil, counts eth_getLogs calls, and can fail the ones covering a given block. */
function flakyTransport(state: { failBlock?: bigint; getLogs: number; from?: bigint[] }) {
  return custom({
    async request({ method, params }) {
      if (method === "eth_getLogs") {
        state.getLogs++;
        const p = (params as { fromBlock: string; toBlock: string }[])[0]!;
        state.from?.push(BigInt(p.fromBlock));
        if (state.failBlock !== undefined && BigInt(p.fromBlock) <= state.failBlock && state.failBlock <= BigInt(p.toBlock)) {
          throw Object.assign(new Error("Too many requests"), { code: 429 });
        }
      }
      const r = await fetch(rpcUrl, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
      const j = (await r.json()) as { result?: unknown; error?: { message: string; code: number; data?: unknown } };
      if (j.error) throw Object.assign(new Error(j.error.message), j.error);
      return j.result;
    },
  });
}

describe("listEvents", () => {
  it("decodes the DevStack history, newest first", async () => {
    const ev = await sdk().listEvents();
    const types = ev.map((e) => e.type);
    expect(types.filter((t) => t === "hook-registered")).toHaveLength(2);
    expect(types.filter((t) => t === "hallmark-activated")).toHaveLength(2);
    expect(types.filter((t) => t === "bonded")).toHaveLength(2);
    expect(types.filter((t) => t === "hook-activated")).toHaveLength(2);
    for (let i = 1; i < ev.length; i++) {
      const a = ev[i - 1]!;
      const b = ev[i]!;
      expect(a.blockNumber > b.blockNumber || (a.blockNumber === b.blockNumber && a.logIndex > b.logIndex)).toBe(true);
    }
    expect(ev.every((e) => e.source === "chain" && e.chainId === 31337)).toBe(true);
  });

  it("never returns a partial range: a failed chunk rejects, and a retry completes from where it stopped", async () => {
    const state = { failBlock: 4n as bigint | undefined, getLogs: 0, from: [] as bigint[] };
    const flaky = createAssayProtocol({ deployment: deployment(), transport: flakyTransport(state), logChunkSize: 2n });
    await expect(flaky.listEvents()).rejects.toMatchObject({ kind: "rpc", retryable: true, message: expect.stringMatching(/Event scan incomplete: blocks 3 to \d+ were not read/) });
    // Blocks 1 and 2 read, then the failing chunk (viem's transport retries it before giving up).
    expect([...new Set(state.from)]).toEqual([1n, 3n]);
    state.failBlock = undefined;
    state.from = [];
    const events = await flaky.listEvents();
    expect(events).toEqual(await sdk().listEvents());
    expect(state.from[0]).toBe(3n); // the retry resumed at the failed chunk; blocks 1 and 2 were not read again
  });

  it("reads only new blocks on later calls", async () => {
    const state = { getLogs: 0 };
    const p = createAssayProtocol({ deployment: deployment(), transport: flakyTransport(state), logChunkSize: 1_000n });
    await p.listEvents();
    const first = state.getLogs;
    await p.listEvents();
    expect(state.getLogs - first).toBeLessThanOrEqual(1); // at most the blocks mined since
  });

  it("includes guarded swaps and violations with measurement and strikes, filtered by hook and type", async () => {
    const p = sdk();
    await execute(p, request());
    await setHookFee(manifest.hooks.bait.address, 75n);
    await execute(p, request({ poolId: manifest.hooks.bait.poolId }));
    const swaps = await p.listEvents({ types: ["guarded-swap"] });
    expect(swaps).toHaveLength(1);
    expect(swaps[0]).toMatchObject({ type: "guarded-swap", hook: manifest.hooks.steady.address, baseline: 996503243133298050n });
    const v = await p.listEvents({ hook: manifest.hooks.bait.address, types: ["violation"] });
    expect(v[0]).toMatchObject({ type: "violation", strikes: 1, measurement: { marginBps: -45, maxExtraBps: 30 } });
    expect(await p.listEvents({ limit: 3 })).toHaveLength(3);
  });
});
