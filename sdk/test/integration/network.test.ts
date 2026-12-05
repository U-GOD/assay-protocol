// getNetwork and deployment validation against the DevStack deployment, plus unavailable deployments and RPC
// failures.
import { custom, HttpRequestError } from "viem";
import { describe, expect, it } from "vitest";
import { createAssayProtocol, parseManifest } from "../../src/index.js";
import { deployment, isolate, manifest, rpcUrl, sdk } from "./chain.js";

isolate();

describe("getNetwork", () => {
  it("reads the DevStack deployment and checks its wiring", async () => {
    const n = await sdk().getNetwork();
    expect(n).toMatchObject({
      source: "chain",
      chainId: 31337,
      name: "Anvil (isolated)",
      kind: "local-isolated",
      ens: false,
      deploymentBlock: 1n,
      contracts: { router: manifest.contracts.router, registry: manifest.contracts.registry, vault: manifest.contracts.vault, resolver: manifest.contracts.resolver },
    });
    expect(n.contracts.reviewResolver).toBeUndefined(); // DevStack's review resolver is a stub, not ENSv2
    expect(n.blockNumber).toBeGreaterThan(1n);
  });

  it("rejects a manifest for another chain", async () => {
    const p = createAssayProtocol({ deployment: parseManifest({ ...manifest, chainId: 1 }), rpcUrl });
    await expect(p.getNetwork()).rejects.toMatchObject({ kind: "deployment", reason: "wrong-chain" });
  });

  it("rejects addresses without code: no deployment on this network", async () => {
    const d = deployment();
    const p = createAssayProtocol({ deployment: { ...d, contracts: { ...d.contracts, router: "0x000000000000000000000000000000000000dEaD" } }, rpcUrl });
    await expect(p.getNetwork()).rejects.toMatchObject({ kind: "deployment", reason: "missing-code" });
    await expect(p.listHooks()).rejects.toMatchObject({ kind: "deployment", reason: "missing-code" });
  });

  it("rejects contracts that are not wired to each other", async () => {
    const d = deployment();
    const p = createAssayProtocol({ deployment: { ...d, contracts: { ...d.contracts, resolver: manifest.contracts.reviewResolverStub! } }, rpcUrl });
    await expect(p.getNetwork()).rejects.toMatchObject({ kind: "deployment", reason: "wiring" });
  });

  it("rejects a code hash that does not match", async () => {
    const d = deployment();
    const p = createAssayProtocol({ deployment: { ...d, codeHashes: { router: `0x${"11".repeat(32)}` } }, rpcUrl });
    await expect(p.getNetwork()).rejects.toMatchObject({ kind: "deployment", reason: "missing-code" });
  });

  it("requires a deployment block when the manifest has none (Deploy.s.sol manifests)", () => {
    const { deploymentBlock: _, ...rest } = manifest as Record<string, unknown>;
    expect(() => parseManifest({ ...rest, network: undefined })).toThrow(/deployment block/);
    expect(parseManifest({ ...rest, network: undefined }, { deploymentBlock: 5n }).deploymentBlock).toBe(5n);
  });

  it("reports HTTP 429 as a retryable RPC error, and a failure does not stick", async () => {
    let fail = true;
    const transport = custom({
      async request({ method, params }) {
        if (fail) throw new HttpRequestError({ url: rpcUrl, status: 429, body: { method } });
        const r = await fetch(rpcUrl, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
        const j = (await r.json()) as { result?: unknown; error?: { message: string } };
        if (j.error) throw Object.assign(new Error(j.error.message), j.error);
        return j.result;
      },
    });
    const p = createAssayProtocol({ deployment: deployment(), transport });
    await expect(p.getNetwork()).rejects.toMatchObject({ kind: "rpc", retryable: true });
    fail = false;
    await expect(p.getNetwork()).resolves.toMatchObject({ chainId: 31337 });
  });

  it("reports an unreachable endpoint as a retryable RPC error", async () => {
    const p = createAssayProtocol({ deployment: deployment(), rpcUrl: "http://127.0.0.1:9" });
    await expect(p.getNetwork()).rejects.toMatchObject({ kind: "rpc", retryable: true });
  });
});
