// RPC endpoints for wallet networks (ARCHITECTURE.md section 3: the only place networks are selected). Contract
// addresses never live here; they come from the SDK through NetworkInfo, which reads them from the deployment
// manifest. A chain without an endpoint here cannot be used for transactions, and the swap screen says so.

/** Local Anvil (chain 31337). Override with NEXT_PUBLIC_LOCAL_RPC_URL at build time. */
const LOCAL = process.env.NEXT_PUBLIC_LOCAL_RPC_URL || "http://127.0.0.1:8545";

/**
 * Ethereum Sepolia (chain 11155111). Previews use eth_simulateV1, so the endpoint must support it: PublicNode does,
 * Infura does not. Override with NEXT_PUBLIC_SEPOLIA_RPC_URL at build time, for example to test against a local
 * Sepolia fork. The value is public: it is inlined into the browser bundle, so never put an API key in it.
 */
const SEPOLIA = process.env.NEXT_PUBLIC_SEPOLIA_RPC_URL || "https://ethereum-sepolia-rpc.publicnode.com";

const endpoints: Record<number, string> = {
  31337: LOCAL,
  11155111: SEPOLIA,
};

export function rpcUrlFor(chainId: number): string | undefined {
  return endpoints[chainId];
}
