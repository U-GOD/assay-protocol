// RPC endpoints for wallet networks (ARCHITECTURE.md section 3: the only place networks are selected). Contract
// addresses never live here; they come from the SDK through NetworkInfo. A chain without an endpoint here cannot be
// used for transactions, and the swap screen says so.

/** Local Anvil (chain 31337). Override with NEXT_PUBLIC_LOCAL_RPC_URL at build time. */
const LOCAL = process.env.NEXT_PUBLIC_LOCAL_RPC_URL || "http://127.0.0.1:8545";

const endpoints: Record<number, string> = {
  31337: LOCAL,
};

export function rpcUrlFor(chainId: number): string | undefined {
  return endpoints[chainId];
}

/** Public networks are disabled until a deployment is recorded (ARCHITECTURE.md section 7). */
export function isLocalChain(chainId: number): boolean {
  return chainId === 31337;
}
