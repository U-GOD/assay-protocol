import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { expect, type Page, test } from "@playwright/test";
import { type Address, createPublicClient, createTestClient, createWalletClient, defineChain, encodeFunctionData, getAddress, type Hash, http, parseAbi, parseAbiItem } from "viem";
import { ACCOUNT, installWallet } from "./wallet";

// M4.4: the console built for Sepolia (`pnpm build:sepolia-fork`: chain 11155111, the Deploy.s.sol manifest with its
// deploymentBlock, the SepoliaDemo stack) against a local Anvil fork of Sepolia prepared by
// contracts/script/sepolia-fork-rehearsal.sh. The wallet is the keyless test wallet, allowed chain 11155111 only
// because it forwards to the loopback fork. Nothing here can reach Sepolia. The fork is restored to its snapshot
// afterwards, so the suite can be run again on the same fork.

const FORK = "http://127.0.0.1:8556";
const contracts = resolve(import.meta.dirname, "../../../contracts");
const OTHER = "0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC" as Address; // Anvil account 2, not the hooks' owner
const trader = getAddress(ACCOUNT);
const chain = defineChain({ id: 11155111, name: "Sepolia fork", nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 }, rpcUrls: { default: { http: [FORK] } } });
const client = createPublicClient({ chain, transport: http(FORK) });
const testClient = createTestClient({ chain, mode: "anvil", transport: http(FORK) });
const wallet = createWalletClient({ chain, transport: http(FORK) });

type Protocol = { chainId: number; deploymentBlock: number; parentLabel: string; contracts: Record<string, Address> };
type Demo = { operator: Address; tokens: { token0: Address; token1: Address }; hooks: Record<"steady" | "bait", { address: Address; poolId: Hash }> };
const read = <T,>(file: string) => JSON.parse(readFileSync(resolve(contracts, file), "utf8")) as T;
const registryAbi = parseAbi(["function statusOf(address hook) view returns (uint8)"]);
const vaultAbi = parseAbi(["function isBonded(address hook) view returns (bool)", "function bondOf(address hook) view returns ((uint128 amount, uint64 unbondingAt, uint64 frozenAt, address reporter))"]);
const erc20 = parseAbi(["function balanceOf(address) view returns (uint256)", "function symbol() view returns (string)"]);
const setFee = (bps: bigint) => encodeFunctionData({ abi: parseAbi(["function setFeeBps(uint256 bps)"]), functionName: "setFeeBps", args: [bps] });
const STATUS = { active: 2, suspended: 3 } as const;

let p: Protocol;
let d: Demo;
// Pool labels list token0 first, and the swap form pays token0 by default. Which demo token is token0 depends on the
// CREATE2 addresses, so the symbols are read from the chain.
let pay: string;
let get: string;
let STEADY: string;
let BAIT: string;
let snapshot: Hash;

const balance = (token: Address, who: Address) => client.readContract({ address: token, abi: erc20, functionName: "balanceOf", args: [who] });
const statusOf = (hook: Address) => client.readContract({ address: p.contracts.registry!, abi: registryAbi, functionName: "statusOf", args: [hook] });

test.describe.configure({ mode: "serial" });

test.beforeAll(async () => {
  expect(await client.getChainId()).toBe(11155111);
  p = read<Protocol>("deployments/dry-run/sepolia-fork.json");
  d = read<Demo>("deployments/dry-run/sepolia-fork-demo.json");
  expect(p.deploymentBlock).toBeGreaterThan(0);
  pay = await client.readContract({ address: d.tokens.token0, abi: erc20, functionName: "symbol" });
  get = await client.readContract({ address: d.tokens.token1, abi: erc20, functionName: "symbol" });
  // On a network with ENS the console names hooks by their full ENS name, so the pool options do too.
  STEADY = `steady.${p.parentLabel}.eth: ${pay} / ${get}, 0.3%`;
  BAIT = `bait.${p.parentLabel}.eth: ${pay} / ${get}, 0.3%`;
  if ((await statusOf(d.hooks.steady.address)) !== STATUS.active || (await statusOf(d.hooks.bait.address)) !== STATUS.active) {
    throw new Error("The demo hooks are not both active on the fork. Restart the fork and rerun sepolia-fork-rehearsal.sh.");
  }
  snapshot = await testClient.snapshot();
});

test.afterAll(async () => {
  if (snapshot) await testClient.revert({ id: snapshot });
});

const main = (page: Page) => page.locator("main");
const baselineRow = (page: Page) => main(page).getByRole("row", { name: /^Baseline/ });
const live = (page: Page) => main(page).locator("[aria-live=polite][role=status]").first();

async function openSwap(page: Page) {
  await installWallet(page, { anvil: FORK, chainId: 11155111, forkChainId: 11155111 });
  await page.goto("/app/swap");
  await expect(page.getByRole("heading", { level: 1, name: "Guarded swap" })).toBeVisible();
  await expect(page.locator("main [role=status]:has-text('Reading')")).toHaveCount(0, { timeout: 60_000 });
  await page.getByRole("button", { name: "Connect a browser wallet" }).click();
  await page.getByRole("button", { name: "Connect Test Wallet" }).click();
  await expect(page.getByRole("button", { name: "Disconnect" })).toBeVisible();
}

async function trade(page: Page, pool: string, amount: string) {
  await page.getByLabel("Pool", { exact: true }).selectOption({ label: pool });
  await page.getByLabel(/^You pay,/).fill(amount);
}


test("the Sepolia deployment and the demo hooks are read from the chain, from the manifest's deployment block", async ({ page }) => {
  await page.goto("/app");
  await expect(page.getByText(/Development fixture data/)).toHaveCount(0);
  await expect(page.getByText("Sepolia, chain 11155111").first()).toBeVisible({ timeout: 60_000 });
  await page.goto("/app/hooks");
  await expect(main(page).getByRole("link", { name: "steady" }).first()).toBeVisible({ timeout: 60_000 });
  await expect(main(page).getByRole("link", { name: "bait" }).first()).toBeVisible();
  await page.screenshot({ path: "test-results/sepolia-fork-hooks.png", fullPage: true });
  // ENS: the name is checked by the deployed AssayResolver's canonicalHook, not assumed from the label.
  await page.goto(`/app/hooks/${d.hooks.steady.address}`);
  await expect(main(page).getByText(`steady.${p.parentLabel}.eth, canonical check passed`)).toBeVisible({ timeout: 60_000 });
});

test("honest hook: preview, exact approval, guarded swap executes, outcome decoded from the receipt", async ({ page }) => {
  const pay0 = await balance(d.tokens.token0, trader);
  const get0 = await balance(d.tokens.token1, trader);
  await openSwap(page);
  await trade(page, STEADY, "1");
  await expect(page.getByText(`Your balance: 10,000 ${pay}`)).toBeVisible();
  await page.getByRole("button", { name: "Simulate swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Simulation: would execute within the hallmark" })).toBeVisible({ timeout: 60_000 });
  await expect(baselineRow(page)).toContainText(`0.996503 ${get}`); // the same pool shape as DevStack
  await page.getByRole("button", { name: `Approve ${pay}` }).click();
  await expect(live(page)).toHaveText(/Review the prediction/, { timeout: 60_000 });
  await page.getByRole("checkbox", { name: /simulation is a prediction/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Executed within the hallmark" })).toBeVisible({ timeout: 60_000 });
  await expect(main(page).getByText("Measurement from the receipt")).toBeVisible();
  await page.screenshot({ path: "test-results/sepolia-fork-executed.png", fullPage: true });

  expect(pay0 - (await balance(d.tokens.token0, trader))).toBe(10n ** 18n);
  expect((await balance(d.tokens.token1, trader)) - get0).toBe(995506739890164752n);
});

test("only the owner can raise the demo hook's fee; then the violation is predicted, recorded and the bond frozen", async ({ page }) => {
  // AssayDemoHook, unlike the local fixture, refuses anyone but its owner.
  const feeOf = () => client.readContract({ address: d.hooks.bait.address, abi: parseAbi(["function feeBps() view returns (uint256)"]), functionName: "feeBps" });
  const refused = await wallet.sendTransaction({ account: OTHER, to: d.hooks.bait.address, data: setFee(75n), chain, gas: 100_000n });
  expect((await client.waitForTransactionReceipt({ hash: refused })).status).toBe("reverted");
  expect(await feeOf()).toBe(0n);
  const hash = await wallet.sendTransaction({ account: d.operator, to: d.hooks.bait.address, data: setFee(75n), chain });
  expect((await client.waitForTransactionReceipt({ hash })).status).toBe("success");
  expect(await feeOf()).toBe(75n);

  const pay0 = await balance(d.tokens.token0, trader);
  const from = await client.getBlockNumber();
  await openSwap(page);
  await trade(page, BAIT, "1");
  await page.getByRole("button", { name: "Simulate swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Simulation: would record a violation" })).toBeVisible({ timeout: 60_000 });
  await expect(main(page).getByText("45 bp past the bound")).toBeVisible();
  await page.getByRole("button", { name: `Approve ${pay}` }).click();
  await page.getByRole("checkbox", { name: /predicted to move no tokens and to record a violation/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Violation recorded", exact: true })).toBeVisible({ timeout: 60_000 });
  await page.screenshot({ path: "test-results/sepolia-fork-violation.png", fullPage: true });

  expect(await balance(d.tokens.token0, trader)).toBe(pay0);
  const recorded = await client.getLogs({ address: p.contracts.registry!, event: parseAbiItem("event ViolationRecorded(address indexed hook, address indexed reporter, bytes32 evidenceHash, uint8 strikes)"), fromBlock: from });
  expect(recorded).toHaveLength(1);
  expect(recorded[0]!.args).toMatchObject({ hook: d.hooks.bait.address, reporter: trader, strikes: 1 });
  expect(await statusOf(d.hooks.bait.address)).toBe(STATUS.suspended);
  expect(await client.readContract({ address: p.contracts.vault!, abi: vaultAbi, functionName: "isBonded", args: [d.hooks.bait.address] })).toBe(false);
  expect((await client.readContract({ address: p.contracts.vault!, abi: vaultAbi, functionName: "bondOf", args: [d.hooks.bait.address] })).frozenAt).toBeGreaterThan(0n);

  await page.goto("/app/activity");
  await expect(main(page).getByRole("rowheader", { name: "Guarded swap executed" })).toHaveCount(1, { timeout: 60_000 });
  await expect(main(page).getByRole("rowheader", { name: "Violation recorded" })).toHaveCount(1);
  await page.screenshot({ path: "test-results/sepolia-fork-activity.png", fullPage: true });
});

test("after the violation the bait pool is refused before any swap", async ({ page }) => {
  await openSwap(page);
  await trade(page, `${BAIT} (cannot be guarded)`, "1");
  await expect(main(page).getByRole("alert").filter({ hasText: "Refused before the swap: the hook is not active" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Simulate swap" })).toBeDisabled();
});
