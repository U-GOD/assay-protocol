import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { expect, type Page, test } from "@playwright/test";
import { type Address, createPublicClient, createTestClient, createWalletClient, defineChain, encodeFunctionData, type Hash, http, parseAbi } from "viem";
import { ANVIL, installWallet } from "./wallet";

// Captures the README screenshots from the running SDK build on local Anvil (see playwright.screenshots.config.ts).
// The flow is the real one: the honest hook's swap executes, the bait hook's owner (Anvil account 0, DevStack's
// operator) raises its fee, and the bait swap records a violation. Every value shown comes from the chain.

const out = resolve(import.meta.dirname, "../../../docs/assets/screenshots");
const contracts = resolve(import.meta.dirname, "../../../contracts");
const OPERATOR = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266" as Address; // Anvil account 0, owner of both DevStack hooks
const chain = defineChain({ id: 31337, name: "Anvil", nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 }, rpcUrls: { default: { http: [ANVIL] } } });
const client = createPublicClient({ chain, transport: http(ANVIL) });
const testClient = createTestClient({ chain, mode: "anvil", transport: http(ANVIL) });
const wallet = createWalletClient({ chain, transport: http(ANVIL) });
type Manifest = { contracts: Record<string, Address>; hooks: Record<"steady" | "bait", { address: Address }> };
const readManifest = () => JSON.parse(readFileSync(resolve(contracts, "deployments/local.json"), "utf8")) as Manifest;
const statusOf = (registry: Address, hook: Address) => client.readContract({ address: registry, abi: parseAbi(["function statusOf(address) view returns (uint8)"]), functionName: "statusOf", args: [hook] });

let m: Manifest;
let snapshot: Hash;

test.describe.configure({ mode: "serial" });

test.beforeAll(async () => {
  let deployed = false;
  try {
    m = readManifest();
    deployed = (await client.getCode({ address: m.contracts.router! })) !== undefined;
  } catch {}
  if (!deployed) {
    if ((await client.getTransactionCount({ address: OPERATOR })) !== 0) throw new Error("Anvil at 8545 has state but no DevStack deployment. Restart Anvil.");
    execFileSync("forge", ["script", "script/DevStack.s.sol", "--rpc-url", ANVIL, "--broadcast", "--unlocked", "--sender", OPERATOR], { cwd: contracts, stdio: "ignore", timeout: 600_000 });
    m = readManifest();
  }
  for (const h of [m.hooks.steady.address, m.hooks.bait.address]) {
    if ((await statusOf(m.contracts.registry!, h)) !== 2) throw new Error("The DevStack hooks are not both active. Restart Anvil.");
  }
  snapshot = await testClient.snapshot();
});

test.afterAll(async () => {
  if (snapshot) await testClient.revert({ id: snapshot });
});

const main = (page: Page) => page.locator("main");
const shot = (page: Page, name: string) => page.screenshot({ path: `${out}/${name}.png` });
async function settle(page: Page) {
  await expect(page.locator("main [role=status]:has-text('Reading')")).toHaveCount(0, { timeout: 60_000 });
  await page.evaluate(() => document.fonts.ready);
}
/** Scrolls so `target` sits just below the sticky header, then captures the viewport. */
async function shotAt(page: Page, name: string, target: ReturnType<Page["locator"]>) {
  await target.evaluate((el) => window.scrollTo(0, el.getBoundingClientRect().top + window.scrollY - 96));
  await page.waitForTimeout(300);
  await shot(page, name);
}

async function openSwap(page: Page) {
  await installWallet(page);
  await page.goto("/app/swap");
  await settle(page);
  await page.getByRole("button", { name: "Connect a browser wallet" }).click();
  await page.getByRole("button", { name: "Connect Test Wallet" }).click();
  await expect(page.getByRole("button", { name: "Disconnect" })).toBeVisible();
}

async function swap(page: Page, pool: string) {
  await page.getByLabel("Pool", { exact: true }).selectOption({ label: pool });
  await page.getByLabel(/^You pay,/).fill("1");
  await page.getByRole("button", { name: "Simulate swap" }).click();
}

test("site pages", async ({ page }) => {
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
  await shot(page, "01-landing");
  await page.goto("/protocol");
  await page.evaluate(() => document.fonts.ready);
  await shotAt(page, "02-architecture", page.locator("#diagram"));
});

test("console overview and hooks", async ({ page }) => {
  await page.goto("/app");
  await settle(page);
  await shot(page, "03-console-overview");
});

test("honest swap executes", async ({ page }) => {
  await openSwap(page);
  await swap(page, "steady: DEMA / DEMB, 0.3%");
  await expect(main(page).getByRole("heading", { name: "Simulation: would execute within the hallmark" })).toBeVisible({ timeout: 60_000 });
  await page.getByRole("button", { name: "Approve DEMA" }).click();
  await page.getByRole("checkbox", { name: /simulation is a prediction/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  const outcome = main(page).getByRole("heading", { name: "Executed within the hallmark" });
  await expect(outcome).toBeVisible({ timeout: 60_000 });
  await shotAt(page, "04-honest-swap-executed", outcome);
});

test("violation predicted, then recorded", async ({ page }) => {
  // The bait hook's owner raises its fee to 75 bp, past the 30 bp its hallmark allows.
  const hash = await wallet.sendTransaction({ account: OPERATOR, to: m.hooks.bait.address, data: encodeFunctionData({ abi: parseAbi(["function setFeeBps(uint256)"]), functionName: "setFeeBps", args: [75n] }), chain });
  expect((await client.waitForTransactionReceipt({ hash })).status).toBe("success");
  await openSwap(page);
  await swap(page, "bait: DEMA / DEMB, 0.3%");
  const predicted = main(page).getByRole("heading", { name: "Simulation: would record a violation" });
  await expect(predicted).toBeVisible({ timeout: 60_000 });
  await shotAt(page, "05-violation-predicted", predicted);
  await page.getByRole("button", { name: "Approve DEMA" }).click();
  await page.getByRole("checkbox", { name: /predicted to move no tokens and to record a violation/ }).check();
  await page.getByRole("button", { name: "Execute guarded swap" }).click();
  const recorded = main(page).getByRole("heading", { name: "Violation recorded", exact: true });
  await expect(recorded).toBeVisible({ timeout: 60_000 });
  await shotAt(page, "06-violation-recorded", recorded);

  await page.goto(`/app/hooks/${m.hooks.bait.address}`);
  await settle(page);
  await expect(main(page).getByText(/Suspended/i).first()).toBeVisible({ timeout: 60_000 });
  await shot(page, "07-hook-suspended-bond-frozen");

  await page.goto("/app/activity");
  await settle(page);
  await expect(main(page).getByRole("rowheader", { name: "Violation recorded" })).toHaveCount(1, { timeout: 60_000 });
  await shot(page, "08-activity");
});

test("dark theme", async ({ page }) => {
  await page.emulateMedia({ colorScheme: "dark" });
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
  await shot(page, "09-landing-dark");
});
