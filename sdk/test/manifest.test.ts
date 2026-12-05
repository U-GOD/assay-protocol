import { describe, expect, it } from "vitest";
import { parseManifest } from "../src/index.js";

const a = (n: number) => `0x${n.toString(16).padStart(40, "0")}`;
const local = {
  network: "local-isolated",
  chainId: 31337,
  deploymentBlock: 1,
  parentLabel: "assay",
  contracts: { poolManager: a(1), router: a(2), registry: a(3), vault: a(4), resolver: a(5), reviewResolverStub: a(6), liquidityRouter: a(7) },
};
// contracts/script/Deploy.s.sol shape: PoolManager at the top level, no deployment block.
const deployed = { stage: "deployed", chainId: 11155111, poolManager: a(1), contracts: { reviewResolver: a(6), registry: a(3), vault: a(4), resolver: a(5), router: a(2) } };

describe("parseManifest", () => {
  it("reads the DevStack manifest; its review resolver stub is not treated as ENSv2", () => {
    const d = parseManifest(local);
    expect(d).toMatchObject({ chainId: 31337, kind: "local-isolated", name: "Anvil (isolated)", deploymentBlock: 1n, parentLabel: "assay" });
    expect(d.contracts.reviewResolver).toBeUndefined();
    expect(d.contracts.poolManager).toBe("0x0000000000000000000000000000000000000001");
  });
  it("reads a Deploy.s.sol manifest when given its deployment block", () => {
    expect(() => parseManifest(deployed)).toThrow(/deployment block/);
    const d = parseManifest(deployed, { deploymentBlock: 9_000_000n });
    expect(d).toMatchObject({ chainId: 11155111, kind: "public", name: "Sepolia", deploymentBlock: 9_000_000n });
    expect(d.contracts.reviewResolver).toBeDefined();
  });
  it("rejects missing or malformed fields instead of guessing", () => {
    expect(() => parseManifest(null)).toThrow();
    expect(() => parseManifest({ ...local, chainId: undefined })).toThrow(/chainId/);
    expect(() => parseManifest({ ...local, contracts: { ...local.contracts, router: "0x12" } })).toThrow(/router/);
    expect(() => parseManifest({ ...local, contracts: { ...local.contracts, vault: undefined } })).toThrow(/vault/);
    try {
      parseManifest({ ...local, chainId: 0 });
    } catch (e) {
      expect((e as { protocolError: unknown }).protocolError).toMatchObject({ kind: "deployment", reason: "not-configured" });
    }
  });
});
