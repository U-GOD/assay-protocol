// Deployment manifests. Two shapes exist in the repository:
//   - contracts/deployments/local.json, written by contracts/script/DevStack.s.sol (local Anvil, chain 31337);
//   - contracts/deployments/<network>.json, written by contracts/script/Deploy.s.sol (M4.1), which records no
//     deployment block, so the caller must supply it.
// Addresses are never hard-coded in the SDK; they come only from a manifest (AGENTS.md section 10).
import { getAddress, isAddress } from "viem";
import type { Address, NetworkInfo, ProtocolError } from "./types.js";

export interface Deployment {
  chainId: number;
  kind: NetworkInfo["kind"];
  name: string;
  deploymentBlock: bigint;
  parentLabel?: string;
  contracts: {
    poolManager: Address;
    router: Address;
    registry: Address;
    vault: Address;
    resolver: Address;
    reviewResolver?: Address;
  };
  /** Optional expected runtime code hashes (keccak256 of the deployed code), checked by validateDeployment. */
  codeHashes?: Partial<Record<keyof Deployment["contracts"], `0x${string}`>>;
}

export class DeploymentError extends Error {
  readonly protocolError: ProtocolError & { kind: "deployment" };
  constructor(reason: (ProtocolError & { kind: "deployment" })["reason"], message: string) {
    super(message);
    this.name = "DeploymentError";
    this.protocolError = { kind: "deployment", reason, message };
  }
}

function addr(v: unknown, field: string): Address {
  if (typeof v !== "string" || !isAddress(v, { strict: false })) {
    throw new DeploymentError("not-configured", `Manifest field ${field} is not an address.`);
  }
  return getAddress(v);
}

const names: Record<number, string> = { 31337: "Anvil (isolated)", 11155111: "Sepolia" };

/**
 * Reads a manifest object (parsed JSON). `deploymentBlock` overrides the manifest's own and is required for
 * manifests that do not record one. Unknown or missing fields are errors: nothing is guessed.
 */
export function parseManifest(json: unknown, options: { deploymentBlock?: bigint; name?: string; kind?: NetworkInfo["kind"] } = {}): Deployment {
  if (typeof json !== "object" || json === null) throw new DeploymentError("not-configured", "The manifest is not a JSON object.");
  const m = json as Record<string, unknown>;
  const c = (m.contracts ?? {}) as Record<string, unknown>;
  const chainId = Number(m.chainId);
  if (!Number.isSafeInteger(chainId) || chainId <= 0) throw new DeploymentError("not-configured", "The manifest has no valid chainId.");

  const local = m.network === "local-isolated";
  const block = options.deploymentBlock ?? (m.deploymentBlock !== undefined ? BigInt(m.deploymentBlock as number | string) : undefined);
  if (block === undefined) {
    throw new DeploymentError("not-configured", "The manifest records no deployment block; pass deploymentBlock (events are read from it).");
  }
  const reviewResolver = c.reviewResolver ?? undefined; // DevStack's reviewResolverStub is a test stand-in, not ENSv2
  const kind = options.kind ?? (local ? "local-isolated" : chainId === 31337 ? "local-fork" : "public");
  return {
    chainId,
    kind,
    name: options.name ?? names[chainId] ?? `Chain ${chainId}`,
    deploymentBlock: block,
    ...(typeof m.parentLabel === "string" ? { parentLabel: m.parentLabel } : {}),
    contracts: {
      poolManager: addr(c.poolManager ?? m.poolManager, "poolManager"),
      router: addr(c.router, "contracts.router"),
      registry: addr(c.registry, "contracts.registry"),
      vault: addr(c.vault, "contracts.vault"),
      resolver: addr(c.resolver, "contracts.resolver"),
      ...(reviewResolver !== undefined ? { reviewResolver: addr(reviewResolver, "contracts.reviewResolver") } : {}),
    },
  };
}
