import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { createAssayProtocol, parseManifest } from "@assay/sdk";
import { expect, type Page, test } from "@playwright/test";
import { type Address, createPublicClient, createTestClient, createWalletClient, defineChain, encodeFunctionData, getAddress, type Hash, http, parseAbi, parseAbiItem } from "viem";
import { ACCOUNT, ANVIL, installWallet } from "./wallet";

// F7: the console against the real SDK and the repository contracts, on local Anvil with the DevStack deployment.
// Build: `pnpm build:sdk` (inlines contracts/deployments/local.json). Anvil runs at 127.0.0.1:8545; if DevStack is
// not deployed there yet, it is deployed here with Anvil's unlocked account 0 (no key). The chain is restored to
// the post-deployment snapshot afterwards. Tests run in order and share the chain, as one user's session would.
// Nothing here can reach a public network: the test wallet and every client below use only local Anvil.

const contracts = resolve(import.meta.dirname, "../../../contracts");
const OPERATOR = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266" as Address; // Anvil account 0
const OTHER = "0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC" as Address; // Anvil account 2, another trader
const trader = getAddress(ACCOUNT);
const chain = defineChain({ id: 31337, name: "Anvil", nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 }, rpcUrls: { default: { http: [ANVIL] } } });
const client = createPublicClient({ chain, transport: http(ANVIL) });
const testClient = createTestClient({ chain, mode: "anvil", transport: http(ANVIL) });
const wallet = createWalletClient({ chain, transport: http(ANVIL) });

type Manifest = { contracts: Record<string, Address>; tokens: { token0: Address; token1: Address }; hooks: Record<"steady" | "bait", { address: Address; poolId: Hash }> };
const readManifest = () => JSON.parse(readFileSync(resolve(contracts, "deployments/local.json"), "utf8")) as Manifest;
const registryAbi = parseAbi(["function statusOf(address hook) view returns (uint8)"]);
const vaultAbi = parseAbi(["function isBonded(address hook) view returns (bool)", "function bondOf(address hook) view returns ((uint128 amount, uint64 unbondingAt, uint64 frozenAt, address reporter))"]);
const erc20 = parseAbi(["function balanceOf(address) view returns (uint256)"]);
const STATUS = { active: 2, suspended: 3 } as const;

let m: Manifest;
let snapshot: Hash;

const balance = (token: Address, who: Address) => client.readContract({ address: token, abi: erc20, functionName: "balanceOf", args: [who] });
const statusOf = (hook: Address) => client.readContract({ address: m.contracts.registry!, abi: registryAbi, functionName: "statusOf", args: [hook] });
async function sendFrom(from: Address, to: Address, data: Hash) {
  const hash = await wallet.sendTransaction({ account: from, to, data, chain });
  const r = await client.waitForTransactionReceipt({ hash });
  expect(r.status).toBe("success");
  return r;
}

test.describe.configure({ mode: "serial" });

test.beforeAll(async () => {
  test.setTimeout(600_000);
  let manifest: Manifest | null = null;
  try {
    manifest = readManifest();
  } catch {}
  const deployed = manifest ? (await client.getCode({ address: manifest.contracts.router! })) !== undefined : false;
  if (!deployed) {
    const nonce = await client.getTransactionCount({ address: OPERATOR });
    if (nonce !== 0) throw new Error("Anvil at 8545 has state but no DevStack deployment at the manifest addresses. Restart Anvil (DEVSTACK.md section 6).");
    execFileSync("forge", ["script", "script/DevStack.s.sol", "--rpc-url", ANVIL, "--broadcast", "--unlocked", "--sender", OPERATOR], { cwd: contracts, stdio: "ignore", timeout: 600_000 });
  }
  m = readManifest();
  if ((await statusOf(m.hooks.bait.address)) !== STATUS.active || (await statusOf(m.hooks.steady.address)) !== STATUS.active) {
    throw new Error("The DevStack hooks are not both active on this Anvil (an earlier run did not finish). Restart Anvil.");
  }
  snapshot = await testClient.snapshot();
});

test.afterAll(async () => {
  if (snapshot) await testClient.revert({ id: snapshot });
});

const main = (page: Page) => page.locator("main");
const baselineRow = (page: Page) => main(page).getByRole("row", { name: /^Baseline/ });
const live = (page: Page) => main(page).locator("[aria-live=polite][role=status]").first();

async function openSwap(page: Page, options: Parameters<typeof installWallet>[1] = {}) {
  await installWallet(page, options);
  await page.goto("/app/swap");
  await expect(page.getByRole("heading", { level: 1, name: "Guarded swap" })).toBeVisible();
  await expect(page.locator("main [role=status]:has-text('Reading')")).toHaveCount(0, { timeout: 30_000 });
  await page.getByRole("button", { name: "Connect a browser wallet" }).click();
  await page.getByRole("button", { name: "Connect Test Wallet" }).click();
  await expect(page.getByRole("button", { name: "Disconnect" })).toBeVisible();
}

async function trade(page: Page, pool: string, amount: string) {
  await page.getByLabel("Pool", { exact: true }).selectOption({ label: pool });
  await page.getByLabel(/^You pay,/).fill(amount);
}

const STEADY = "steady: DEMA / DEMB, 0.3%";
const BAIT = "bait: DEMA / DEMB, 0.3%";

test("no fixture banner, and the deployment is read from the chain", async ({ page }) => {
  await page.goto("/app");
  await expect(page.getByText(/Development fixture data/)).toHaveCount(0);
  await expect(main(page).getByText("Anvil (isolated)").first()).toBeVisible({ timeout: 30_000 });
  await page.goto("/app/hooks");
  await expect(main(page).getByRole("link", { name: "steady" }).first()).toBeVisible({ timeout: 30_000 });
  await expect(main(page).getByRole("link", { name: "bait" }).first()).toBeVisible();
  await expect(main(page).getByText(/Read at block \d+/).first()).toBeVisible();
});

test("honest hook: preview, exact approval, guarded swap executes, outcome decoded from the receipt", async ({ page }) => {
  const dema0 = await balance(m.tokens.token0, trader);
  const demb0 = await balance(m.tokens.token1, trader);
  await openSwap(page);
  await trade(page, STEADY, "1");
  await expect(page.getByText(/Your balance: 1,000,000 DEMA/)).toBeVisible();
  await page.getByRole("button", { name: "Simulate swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Simulation: would execute within the hallmark" })).toBeVisible({ timeout: 30_000 });
  await expect(main(page).getByText("Predicted measurement", { exact: true })).toBeVisible();
  await expect(baselineRow(page)).toContainText("0.996503 DEMB"); // 996503243133298050, DEVSTACK.md section 5
  await page.getByRole("button", { name: "Approve DEMA" }).click();
  await expect(live(page)).toHaveText(/Review the prediction/, { timeout: 30_000 });
  await page.getByRole("checkbox", { name: /simulation is a prediction/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Executed within the hallmark" })).toBeVisible({ timeout: 30_000 });
  await expect(main(page).getByText("Measurement from the receipt")).toBeVisible();
  await expect(main(page).getByText("Included in block")).toBeVisible();
  await page.screenshot({ path: "test-results/sdk-executed.png", fullPage: true });

  // The chain agrees with what the screen decoded.
  expect(dema0 - (await balance(m.tokens.token0, trader))).toBe(10n ** 18n);
  const received = (await balance(m.tokens.token1, trader)) - demb0;
  expect(received).toBe(995506739890164752n); // steady's delivery in DEVSTACK.md section 5
  expect(await statusOf(m.hooks.steady.address)).toBe(STATUS.active);
});

test("violating hook: predicted before signing, inner swap undone, violation recorded, hook suspended, bond frozen", async ({ page }) => {
  // The bait fixture's fee is raised to 75 bp, as DevStack's demo does (OwnedBaitHook lets anyone set it).
  await sendFrom(OTHER, m.hooks.bait.address, encodeFunctionData({ abi: parseAbi(["function setFeeBps(uint256 bps)"]), functionName: "setFeeBps", args: [75n] }));
  const dema0 = await balance(m.tokens.token0, trader);
  const demb0 = await balance(m.tokens.token1, trader);
  const from = await client.getBlockNumber();

  await openSwap(page);
  await trade(page, BAIT, "1");
  await page.getByRole("button", { name: "Simulate swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Simulation: would record a violation" })).toBeVisible({ timeout: 30_000 });
  await expect(main(page).getByText("45 bp past the bound")).toBeVisible();
  await page.getByRole("button", { name: "Approve DEMA" }).click();
  await page.getByRole("checkbox", { name: /predicted to move no tokens and to record a violation/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Violation recorded", exact: true })).toBeVisible({ timeout: 30_000 });
  await expect(main(page).getByText("1 of 3")).toBeVisible();
  await expect(main(page).getByText("45 bp past the bound")).toBeVisible();
  await page.screenshot({ path: "test-results/sdk-violation.png", fullPage: true });

  // On chain: no tokens moved, the violation is recorded with the trader as reporter, the hook is suspended and its
  // bond frozen.
  expect(await balance(m.tokens.token0, trader)).toBe(dema0);
  expect(await balance(m.tokens.token1, trader)).toBe(demb0);
  const recorded = await client.getLogs({ address: m.contracts.registry!, event: parseAbiItem("event ViolationRecorded(address indexed hook, address indexed reporter, bytes32 evidenceHash, uint8 strikes)"), fromBlock: from });
  expect(recorded).toHaveLength(1);
  expect(recorded[0]!.args).toMatchObject({ hook: m.hooks.bait.address, reporter: trader, strikes: 1 });
  expect(await statusOf(m.hooks.bait.address)).toBe(STATUS.suspended);
  expect(await client.readContract({ address: m.contracts.vault!, abi: vaultAbi, functionName: "isBonded", args: [m.hooks.bait.address] })).toBe(false);
  const bond = await client.readContract({ address: m.contracts.vault!, abi: vaultAbi, functionName: "bondOf", args: [m.hooks.bait.address] });
  expect(bond.frozenAt).toBeGreaterThan(0n);
  expect(bond.reporter).toBe(trader);

  // The application reads the new state.
  await page.goto(`/app/hooks/${m.hooks.bait.address}`);
  await expect(main(page).getByText(/Suspended/i).first()).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: "test-results/sdk-bait-suspended.png", fullPage: true });

  // Both swaps appear from chain logs: the steady swap on its hook page, and both on the activity screen.
  await page.goto(`/app/hooks/${m.hooks.steady.address}`);
  await expect(main(page).getByRole("rowheader", { name: "Guarded swap executed" })).toHaveCount(1, { timeout: 30_000 });
  await page.goto("/app/activity");
  await expect(main(page).getByRole("rowheader", { name: "Guarded swap executed" })).toHaveCount(1, { timeout: 30_000 });
  await expect(main(page).getByRole("rowheader", { name: "Violation recorded" })).toHaveCount(1);
  await expect(main(page).getByText(/45 bp past the bound/).first()).toBeVisible();
  await page.screenshot({ path: "test-results/sdk-activity.png", fullPage: true });
});

test("after the violation the bait pool cannot be guarded: refused before any swap, never a second violation", async ({ page }) => {
  await openSwap(page);
  // listPools reads the hook's guard state from the registry: the suspended hook's pool is marked, not hidden.
  await trade(page, `${BAIT} (cannot be guarded)`, "1");
  await expect(main(page).getByRole("alert").filter({ hasText: "Refused before the swap: the hook is not active" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Simulate swap" })).toBeDisabled();
  await expect(page.getByRole("button", { name: "Execute guarded swap" })).toHaveCount(0);
  await expect(main(page).getByRole("alert")).not.toContainText(/violation/i);
});

test("stale preview: another trader moves the pool before signing, so nothing is sent and the swap is simulated again", async ({ page }) => {
  await openSwap(page);
  await trade(page, STEADY, "1");
  await page.getByRole("button", { name: "Simulate swap" }).click();
  // The violating swap above was undone, so its 1 DEMA allowance is still in place: no approval is asked for.
  await expect(live(page)).toHaveText(/Review the prediction/, { timeout: 30_000 });
  await expect(page.getByRole("button", { name: "Approve DEMA" })).toHaveCount(0);
  const before = await baselineRow(page).textContent();

  // Another trader swaps through the same pool with the SDK, from outside the browser.
  const sdk = createAssayProtocol({ deployment: parseManifest(m), rpcUrl: ANVIL });
  const r = { poolId: m.hooks.steady.poolId, zeroForOne: true, mode: "exact-input" as const, amount: 10n ** 18n, limit: 0n, recipient: OTHER, deadline: 4_000_000_000n, account: OTHER };
  const p = await sdk.previewSwap(r);
  if (p.needsApproval) {
    const a = sdk.buildApproval(p.needsApproval.token, p.needsApproval.amount);
    await sendFrom(OTHER, a.to, a.data);
  }
  const s = sdk.buildSwap(r);
  await sendFrom(OTHER, s.to, s.data);

  const block = await client.getBlockNumber();
  await page.getByRole("checkbox", { name: /simulation is a prediction/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  await expect(main(page).getByRole("alert").filter({ hasText: "The chain changed after the last simulation" })).toBeVisible({ timeout: 30_000 });
  await expect(live(page)).toHaveText(/Review the prediction/, { timeout: 30_000 });
  expect(await client.getBlockNumber()).toBe(block); // nothing was sent
  const after = await baselineRow(page).textContent();
  expect(after).not.toBe(before);
  await page.screenshot({ path: "test-results/sdk-stale.png", fullPage: true });
  await page.getByRole("checkbox", { name: /simulation is a prediction/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  await expect(main(page).getByRole("heading", { name: "Executed within the hallmark" })).toBeVisible({ timeout: 30_000 });
});

test("a failed transaction is reported without protocol meaning", async ({ page }) => {
  await openSwap(page, { failSend: true });
  await trade(page, STEADY, "2");
  await page.getByRole("button", { name: "Simulate swap" }).click();
  await page.getByRole("button", { name: "Approve DEMA" }).click();
  await expect(main(page).getByRole("alert")).toContainText("The approval transaction failed");
  await expect(main(page).getByRole("alert")).not.toContainText(/violation/i);
});
