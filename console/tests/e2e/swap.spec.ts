import AxeBuilder from "@axe-core/playwright";
import { expect, type Page, test } from "@playwright/test";

// Guarded swap screen (IMPLEMENTATION_PLAN.md F6) against the fixture build, with a test wallet. The test wallet is
// an EIP-1193 provider announced through EIP-6963. It holds no key: it forwards transactions to local Anvil
// (http://127.0.0.1:8545, chain 31337), whose default accounts are unlocked. Nothing here can reach a public network.
// Fixture-mode transactions are zero-value calls with no data; outcomes are prepared fixture results.

const ANVIL = "http://127.0.0.1:8545";
const ACCOUNT = "0x70997970c51812dc3a010c7d01b50e0d17dc79c8"; // Anvil default account 1

interface WalletOptions {
  chainId?: number;
  rejectConnect?: boolean;
  rejectSend?: boolean;
  failSend?: boolean;
}

async function installWallet(page: Page, options: WalletOptions = {}) {
  await page.addInitScript(
    ({ anvil, account, o }) => {
      let chainId = o.chainId ?? 31337;
      let connected = false;
      const listeners: Record<string, ((...a: unknown[]) => void)[]> = {};
      const emit = (event: string, value: unknown) => (listeners[event] ?? []).forEach((f) => f(value));
      const rpc = async (method: string, params: unknown) => {
        const res = await fetch(anvil, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
        const body = await res.json();
        if (body.error) throw Object.assign(new Error(body.error.message), { code: body.error.code });
        return body.result;
      };
      const reject = () => Object.assign(new Error("User rejected the request."), { code: 4001 });
      const provider = {
        async request({ method, params }: { method: string; params?: unknown[] }) {
          switch (method) {
            case "eth_chainId":
              return `0x${chainId.toString(16)}`;
            case "eth_accounts":
              return connected ? [account] : [];
            case "eth_requestAccounts":
              if (o.rejectConnect) throw reject();
              connected = true;
              return [account];
            case "wallet_requestPermissions":
            case "wallet_getPermissions":
              return [{ parentCapability: "eth_accounts" }];
            case "wallet_revokePermissions":
              connected = false;
              return null;
            case "wallet_switchEthereumChain": {
              chainId = parseInt((params![0] as { chainId: string }).chainId, 16);
              emit("chainChanged", `0x${chainId.toString(16)}`);
              return null;
            }
            case "eth_sendTransaction":
              if (o.rejectSend) throw reject();
              if (o.failSend) throw Object.assign(new Error("insufficient funds for gas"), { code: -32000 });
              if (chainId !== 31337) throw new Error("The test wallet sends only on local Anvil.");
              return rpc(method, params);
            default:
              if (chainId !== 31337) throw new Error("The test wallet reads only from local Anvil.");
              return rpc(method, params ?? []);
          }
        },
        on(event: string, f: (...a: unknown[]) => void) {
          (listeners[event] ??= []).push(f);
        },
        removeListener(event: string, f: (...a: unknown[]) => void) {
          listeners[event] = (listeners[event] ?? []).filter((x) => x !== f);
        },
      };
      const info = { uuid: "0f6c3f2e-0000-4000-8000-000000000001", name: "Test Wallet", icon: "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg'/%3E", rdns: "org.example.testwallet" };
      const announce = () => window.dispatchEvent(new CustomEvent("eip6963:announceProvider", { detail: Object.freeze({ info, provider }) }));
      // Lets a test move the wallet to another chain after connecting, as a user would in the wallet.
      (window as unknown as { testWallet: unknown }).testWallet = {
        setChain(id: number) {
          chainId = id;
          emit("chainChanged", `0x${id.toString(16)}`);
        },
      };
      window.addEventListener("eip6963:requestProvider", announce);
      announce();
    },
    { anvil: ANVIL, account: ACCOUNT, o: options },
  );
}

async function open(page: Page, query = "") {
  await page.goto(`/app/swap${query}`);
  await expect(page.locator("main [role=status]:has-text('Reading')")).toHaveCount(0, { timeout: 10_000 });
  await expect(page.getByRole("heading", { level: 1, name: "Guarded swap" })).toBeVisible();
}

async function connect(page: Page) {
  await page.getByRole("button", { name: "Connect a browser wallet" }).click();
  await page.getByRole("button", { name: "Connect Test Wallet" }).click();
  await expect(page.getByRole("button", { name: "Disconnect" })).toBeVisible();
}

const main = (page: Page) => page.locator("main");
const live = (page: Page) => main(page).locator("[aria-live=polite][role=status]").first();

async function trade(page: Page, pool: string, amount: string, limit = "") {
  await page.getByLabel("Pool", { exact: true }).selectOption({ label: pool });
  await page.getByLabel(/^You (pay|receive),/).fill(amount);
  if (limit) await page.getByLabel(/^(Least you accept|Most you pay),/).fill(limit);
}

async function axe(page: Page) {
  const r = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"]).analyze();
  return r.violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`);
}

const FLAT = "flat-fee: FXA / FXB, 0.3%";
const DYNAMIC = "dynamic-fee: FXA / FXU, dynamic fee";

test.describe("guarded swap, fixture build", () => {
  test("disconnected: the form, hallmark and scope render; wallet code is not loaded", async ({ page }) => {
    const scripts: string[] = [];
    page.on("request", (r) => r.resourceType() === "script" && scripts.push(r.url()));
    await installWallet(page);
    await open(page);
    await expect(page.getByRole("button", { name: "Connect a browser wallet" })).toBeVisible();
    await expect(page.getByRole("button", { name: "Simulate swap" })).toBeDisabled();
    await expect(page.getByText("Connect a wallet first.")).toBeVisible();
    await expect(main(page).getByRole("heading", { name: "Not supported" })).toBeVisible();
    await expect(main(page).getByText("never asks for a private key or recovery phrase")).toBeVisible();
    await expect(main(page).getByRole("img", { name: /Hallmark version 1/ })).toBeVisible();
    const before = scripts.length;
    await page.getByRole("button", { name: "Connect a browser wallet" }).click();
    await expect(page.getByRole("button", { name: "Connect Test Wallet" })).toBeVisible();
    expect(scripts.length).toBeGreaterThan(before);
    expect(await axe(page)).toEqual([]);
  });

  test("no browser wallet found", async ({ page }) => {
    await open(page);
    await page.getByRole("button", { name: "Connect a browser wallet" }).click();
    await expect(main(page).getByRole("alert")).toContainText("No browser wallet was found");
  });

  test("connection rejected in the wallet", async ({ page }) => {
    await installWallet(page, { rejectConnect: true });
    await open(page);
    await page.getByRole("button", { name: "Connect a browser wallet" }).click();
    await page.getByRole("button", { name: "Connect Test Wallet" }).click();
    await expect(main(page).getByRole("alert")).toContainText("The connection was rejected in the wallet. Nothing was shared.");
  });

  test("connecting from another chain asks the wallet to switch to the deployment's chain", async ({ page }) => {
    await installWallet(page, { chainId: 1 });
    await open(page);
    await connect(page);
    await expect(main(page).getByText(/^Development fixtures \(chain 31337\)$/).first()).toBeVisible();
    await expect(main(page).getByText("Wrong network")).toHaveCount(0);
  });

  test("wrong network blocks simulation until the wallet switches back", async ({ page }) => {
    await installWallet(page);
    await open(page);
    await connect(page);
    await page.evaluate(() => (window as unknown as { testWallet: { setChain(n: number): void } }).testWallet.setChain(1));
    await expect(main(page).getByRole("alert").filter({ hasText: "Wrong network" })).toContainText("Your wallet is on chain 1");
    await trade(page, FLAT, "1");
    await expect(page.getByRole("button", { name: "Simulate swap" })).toBeDisabled();
    expect(await axe(page)).toEqual([]);
    await page.getByRole("button", { name: /^Switch to / }).click();
    await expect(main(page).getByText("Wrong network")).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Simulate swap" })).toBeEnabled();
  });

  test("executed: simulate, approve, confirm, send, then the outcome from the receipt", async ({ page }) => {
    await installWallet(page);
    await open(page);
    await connect(page);
    await expect(main(page).getByText(ACCOUNT.slice(0, 6), { exact: false }).first()).toBeVisible();
    await trade(page, FLAT, "1");
    await expect(page.getByText(/Fixture mode has prepared results for: 1 FXA, 1.5 FXA/)).toBeVisible();
    await expect(page.getByText("Your balance: 100 FXA (fixture value).")).toBeVisible();
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await expect(main(page).getByRole("heading", { name: "Simulation: would execute within the hallmark" })).toBeVisible();
    await expect(main(page).getByText("Predicted measurement, prepared fixture values")).toBeVisible();
    await expect(main(page).getByRole("img", { name: /Predicted amount against the declared envelope/ })).toBeVisible();
    await expect(live(page)).toHaveText(/allowance/);
    await page.getByRole("button", { name: "Approve FXA" }).click();
    await expect(page.getByRole("button", { name: "Execute guarded swap" })).toBeDisabled();
    await expect(live(page)).toHaveText(/Review the prediction/);
    await page.getByRole("checkbox", { name: /simulation is a prediction/ }).check();
    expect(await axe(page)).toEqual([]);
    await page.getByRole("button", { name: "Execute guarded swap" }).click();
    await expect(main(page).getByRole("heading", { name: "Executed within the hallmark" })).toBeVisible({ timeout: 15_000 });
    await expect(main(page).getByText("Fixture result, prepared in advance. Not measured on a chain.").last()).toBeVisible();
    await expect(main(page).getByText("Included in block")).toBeVisible();
    await expect(live(page)).toHaveText(/decoded from the receipt/);
    await expect(page.getByLabel(/^You pay,/)).toHaveValue("1");
    expect(await axe(page)).toEqual([]);
  });

  test("a predicted violation is announced before signing", async ({ page }) => {
    await installWallet(page);
    await open(page);
    await connect(page);
    await trade(page, DYNAMIC, "5");
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await expect(main(page).getByRole("heading", { name: "Simulation: would record a violation" })).toBeVisible();
    await expect(main(page).getByText(/would move no tokens/).first()).toBeVisible();
    await expect(main(page).getByText("Bounty recipient", { exact: true })).toBeVisible();
    await expect(main(page).getByText("45 bp past the bound")).toBeVisible();
    await page.getByRole("button", { name: "Approve FXA" }).click();
    await page.getByRole("checkbox", { name: /predicted to move no tokens and to record a violation/ }).check();
    await page.getByRole("button", { name: "Execute guarded swap" }).click();
    await expect(main(page).getByRole("heading", { name: "Violation recorded", exact: true })).toBeVisible({ timeout: 15_000 });
    await expect(main(page).getByText("1 of 3")).toBeVisible();
    await page.screenshot({ path: "test-results/swap-1440-violation.png", fullPage: true });
  });

  test("rejected signature keeps the form and sends nothing", async ({ page }) => {
    await installWallet(page, { rejectSend: true });
    await open(page);
    await connect(page);
    await trade(page, FLAT, "1.5", "1");
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await page.getByRole("button", { name: "Approve FXA" }).click();
    await expect(main(page).getByRole("alert")).toContainText("Approval rejected in the wallet");
    await expect(main(page).getByRole("alert")).toContainText("Your entries are kept.");
    await expect(page.getByLabel(/^You pay,/)).toHaveValue("1.5");
    await expect(page.getByLabel(/^Least you accept,/)).toHaveValue("1");
  });

  test("failed transaction is reported without protocol meaning", async ({ page }) => {
    await installWallet(page, { failSend: true });
    await open(page);
    await connect(page);
    await trade(page, FLAT, "1");
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await page.getByRole("button", { name: "Approve FXA" }).click();
    await expect(main(page).getByRole("alert")).toContainText("The approval transaction failed");
    await expect(main(page).getByRole("alert")).not.toContainText(/violation/i);
  });

  const blocked = [
    { name: "refused: own limit", pool: FLAT, amount: "1", limit: "1", title: "Simulation: refused before the swap: your own limit was not met" },
    { name: "refused: meter cap", pool: FLAT, amount: "500", limit: "", title: /Simulation: refused before the swap: the swap is too large to measure/ },
    { name: "not measured", pool: DYNAMIC, amount: "3", limit: "", title: "Simulation: not measured: the hook or the pool reverted. Nothing was recorded." },
  ];
  for (const b of blocked) {
    test(`${b.name}: predicted failure cannot be sent`, async ({ page }) => {
      await installWallet(page);
      await open(page);
      await connect(page);
      await trade(page, b.pool, b.amount, b.limit);
      await page.getByRole("button", { name: "Simulate swap" }).click();
      await expect(main(page).getByRole("heading", { name: b.title })).toBeVisible();
      await expect(page.getByRole("button", { name: /Execute guarded swap|Approve/ })).toHaveCount(0);
      await expect(live(page)).toHaveText(/cannot be sent/);
    });
  }

  test("unsupported pool is refused before any simulation", async ({ page }) => {
    await installWallet(page);
    await open(page);
    await connect(page);
    await page.getByLabel("Pool", { exact: true }).selectOption({ label: "flat-fee: ETH / FXB, 0.3% (cannot be guarded)" });
    await expect(main(page).getByRole("alert")).toContainText("native ETH pools are not supported");
    await expect(page.getByRole("button", { name: "Simulate swap" })).toBeDisabled();
  });

  test("simulation failure without a prepared result keeps the form", async ({ page }) => {
    await installWallet(page);
    await open(page);
    await connect(page);
    await trade(page, FLAT, "7");
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await expect(main(page).getByRole("alert")).toContainText("The simulation could not be completed");
    await expect(page.getByLabel(/^You pay,/)).toHaveValue("7");
  });

  test("recording-fails scenario: violation measured, not recorded", async ({ page }) => {
    await installWallet(page);
    await open(page, "?fixture=recording-fails");
    await connect(page);
    await trade(page, DYNAMIC, "5");
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await expect(main(page).getByRole("heading", { name: "Simulation: would measure a violation that is not recorded" })).toBeVisible();
    await page.getByRole("button", { name: "Approve FXA" }).click();
    await page.getByRole("checkbox").check();
    await page.getByRole("button", { name: "Execute guarded swap" }).click();
    await expect(main(page).getByRole("heading", { name: "Violation measured, not recorded" })).toBeVisible({ timeout: 15_000 });
  });

  test("call-only scenario: no baseline, no bound shown", async ({ page }) => {
    await installWallet(page);
    await open(page, "?fixture=call-only");
    await connect(page);
    await trade(page, FLAT, "1");
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await expect(main(page).getByText(/could not compute the baseline/)).toBeVisible();
    await expect(main(page).getByRole("table")).toHaveCount(0);
  });

  test("pool chosen from the hook page; exact output", async ({ page }) => {
    await installWallet(page);
    await page.goto("/app/hooks/0x00020000000000000000000000000000000020c4");
    await page.getByRole("link", { name: "Supported, make a guarded swap" }).first().click();
    await expect(page.getByLabel("Pool", { exact: true })).toHaveValue(/^0x/);
    await expect(page.getByLabel("Pool", { exact: true }).locator("option:checked")).toHaveText(DYNAMIC);
    await connect(page);
    await page.getByLabel("Fix the").selectOption("exact-output");
    await page.getByLabel(/^You receive,/).fill("1000");
    await page.getByLabel(/^Most you pay,/).fill("1.1");
    await page.getByRole("button", { name: "Simulate swap" }).click();
    await expect(main(page).getByRole("heading", { name: "Simulation: would execute within the hallmark" })).toBeVisible();
    await expect(main(page).getByText("13 bp inside")).toBeVisible();
  });

  test("error and empty data states", async ({ page }) => {
    await open(page, "?fixture=empty").catch(() => {});
    await expect(main(page).getByRole("heading", { name: "No pool can be guarded on this network" })).toBeVisible();
    await page.goto("/app/swap?fixture=error");
    await expect(main(page).getByRole("alert")).toContainText("HTTP 503");
  });

  for (const vp of [
    { w: 390, h: 844 },
    { w: 320, h: 700 },
  ]) {
    test(`layout at ${vp.w}px after a simulation`, async ({ page }) => {
      await page.setViewportSize({ width: vp.w, height: vp.h });
      await installWallet(page);
      await open(page);
      await connect(page);
      await trade(page, FLAT, "1");
      await page.getByRole("button", { name: "Simulate swap" }).click();
      await expect(main(page).getByRole("heading", { name: /^Simulation:/ })).toBeVisible();
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      expect(overflow).toBeLessThanOrEqual(0);
      expect(await axe(page)).toEqual([]);
      await page.screenshot({ path: `test-results/swap-${vp.w}.png`, fullPage: true });
    });
  }
});
