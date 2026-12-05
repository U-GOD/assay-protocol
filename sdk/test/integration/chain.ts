// Helpers for integration tests on the local Anvil started by setup.ts. Transactions are sent from Anvil's
// unlocked default accounts through eth_sendTransaction: no key is held here.
import { afterEach, beforeEach, inject } from "vitest";
import {
  type Address,
  createPublicClient,
  createTestClient,
  createWalletClient,
  defineChain,
  encodeFunctionData,
  type Hash,
  http,
  parseAbi,
  type TransactionReceipt,
} from "viem";
import { createAssayProtocol, parseManifest } from "../../src/index.js";
import type { AssayProtocol, SwapRequest, TxRequest } from "../../src/types.js";

export const rpcUrl = inject("rpcUrl");
export const manifest = inject("manifest") as {
  contracts: Record<string, Address>;
  tokens: { token0: Address; token1: Address };
  hooks: Record<"steady" | "bait", { address: Address; poolId: Hash }>;
  operator: Address;
};
export const chain = defineChain({ id: 31337, name: "Anvil", nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 }, rpcUrls: { default: { http: [rpcUrl] } } });

export const OPERATOR = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266" as Address; // Anvil account 0
export const TRADER = "0x70997970C51812dc3A010C7d01b50e0d17dc79C8" as Address; // account 1, funded by DevStack
export const OTHER = "0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC" as Address; // account 2, funded by DevStack
export const E18 = 10n ** 18n;
export const FAR = 4_000_000_000n; // a deadline far in the future

export const publicClient = createPublicClient({ chain, transport: http(rpcUrl) });
export const testClient = createTestClient({ chain, mode: "anvil", transport: http(rpcUrl) });
export const wallet = createWalletClient({ chain, transport: http(rpcUrl) });

export const deployment = () => parseManifest(manifest);
export const sdk = (over: Partial<Parameters<typeof createAssayProtocol>[0]> = {}): AssayProtocol =>
  createAssayProtocol({ deployment: deployment(), rpcUrl, ...over });

/** Each test starts from the freshly deployed stack. */
export function isolate() {
  let id: Hash;
  beforeEach(async () => {
    id = await testClient.snapshot();
  });
  afterEach(async () => {
    await testClient.setAutomine(true);
    await testClient.revert({ id });
  });
}

export async function send(tx: TxRequest, from: Address, gas?: bigint): Promise<TransactionReceipt> {
  const hash = await wallet.sendTransaction({ account: from, to: tx.to, data: tx.data, value: tx.value, chain, ...(gas ? { gas } : {}) });
  return publicClient.waitForTransactionReceipt({ hash });
}

export async function call(to: Address, abiText: string, fn: string, args: readonly unknown[], from: Address = OPERATOR) {
  const abi = parseAbi([abiText]);
  return send({ to, data: encodeFunctionData({ abi, functionName: fn, args } as never), value: 0n }, from);
}

export const setHookFee = (hook: Address, bps: bigint) => call(hook, "function setFeeBps(uint256 bps)", "setFeeBps", [bps], OTHER);

export function request(over: Partial<SwapRequest> = {}): SwapRequest {
  return {
    poolId: manifest.hooks.steady.poolId,
    zeroForOne: true,
    mode: "exact-input",
    amount: E18,
    limit: 0n,
    recipient: TRADER,
    deadline: FAR,
    account: TRADER,
    ...over,
  };
}

/** Approves if needed, sends the swap and decodes the receipt, as the console does. */
export async function execute(p: AssayProtocol, r: SwapRequest) {
  const preview = await p.previewSwap(r);
  if (preview.needsApproval) await send(p.buildApproval(preview.needsApproval.token, preview.needsApproval.amount), r.account);
  const receipt = await send(p.buildSwap(r), r.account);
  const outcome = await p.decodeSwapReceipt(receipt, r);
  return { preview, receipt, outcome };
}

export const balanceOf = (token: Address, account: Address) =>
  publicClient.readContract({ address: token, abi: parseAbi(["function balanceOf(address) view returns (uint256)"]), functionName: "balanceOf", args: [account] });
