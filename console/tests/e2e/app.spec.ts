import AxeBuilder from "@axe-core/playwright";
import { expect, type Page, test } from "@playwright/test";

// Application screens (IMPLEMENTATION_PLAN.md F5) against the fixture build (pnpm build:fixture, port 3101).
// Every value here is fixture data; the tests check states, labels, layout and accessibility, not protocol facts.
const hook = {
  flat: "0x0001000000000000000000000000000000002044",
  unbonding: "0x0003000000000000000000000000000000000044",
  registered: "0x0004000000000000000000000000000000002040",
  suspended: "0x0005000000000000000000000000000000000044",
  codeChanged: "0x0006000000000000000000000000000000002044",
  retired: "0x0007000000000000000000000000000000000044",
  revoked: "0x00080000000000000000000000000000000000c4", // beforeSwap, afterSwap, afterSwapReturnDelta
};

const routes = [
  { path: "/app", name: "overview" },
  { path: "/app/hooks", name: "hooks" },
  { path: `/app/hooks/${hook.suspended}`, name: "hook-suspended" },
  { path: `/app/hooks/${hook.flat}`, name: "hook-active" },
  { path: "/app/activity", name: "activity" },
  { path: "/app/reviews", name: "reviews" },
];
const viewports = [
  { name: "1440", width: 1440, height: 1000 },
  { name: "768", width: 768, height: 1024 },
  { name: "390", width: 390, height: 844 },
  { name: "320", width: 320, height: 700 },
];

async function loaded(page: Page) {
  await expect(page.locator("main [role=status]:has-text('Reading')")).toHaveCount(0, { timeout: 10_000 });
}

async function axe(page: Page) {
  const r = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"]).analyze();
  return r.violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`);
}

for (const route of routes) {
  for (const vp of viewports) {
    for (const theme of ["light", "dark"] as const) {
      test(`${route.name} at ${vp.name}px, ${theme}`, async ({ page }) => {
        const errors: string[] = [];
        page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
        page.on("pageerror", (e) => errors.push(e.message));
        await page.setViewportSize({ width: vp.width, height: vp.height });
        await page.emulateMedia({ colorScheme: theme, reducedMotion: "reduce" });
        await page.goto(route.path);
        await loaded(page);
        await page.evaluate(() => document.fonts.ready);

        await expect(page.getByText("Development fixture data. Not protocol state.")).toBeVisible();
        await expect(page.getByText("Fixture data, not read from a chain.").first()).toBeVisible();
        const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
        expect(overflow, "horizontal overflow in px").toBeLessThanOrEqual(0);
        await expect(page.locator("h1")).toHaveCount(1);
        await page.screenshot({ path: `screens/app-${route.name}-${vp.name}-${theme}.png`, fullPage: true });
        expect(await axe(page)).toEqual([]);
        expect(errors).toEqual([]);
      });
    }
  }
}

test("the fixture banner stays in view while scrolling, on desktop and on a phone", async ({ page }) => {
  for (const [width, height] of [[1440, 900], [390, 844]] as const) {
    await page.setViewportSize({ width, height });
    await page.goto("/app/activity");
    await loaded(page);
    await page.mouse.wheel(0, 4000);
    await page.waitForTimeout(200);
    const box = await page.getByText("Development fixture data. Not protocol state.").boundingBox();
    expect(box).not.toBeNull();
    expect(box!.y).toBeGreaterThanOrEqual(0);
    expect(box!.y + box!.height).toBeLessThanOrEqual(height);
  }
});

test("hooks filter on real fields and sort with the state in text", async ({ page }) => {
  await page.goto("/app/hooks");
  await loaded(page);
  const rows = page.locator("main tbody tr");
  await expect(rows).toHaveCount(8);
  await page.getByLabel("Status").selectOption("revoked");
  await expect(rows).toHaveCount(2);
  await expect(page.getByRole("status").filter({ hasText: "2 of 8 hooks" })).toBeVisible();
  await page.getByRole("button", { name: "Clear filters" }).click();
  await page.getByLabel("Loosening queued").check();
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText("dynamic-fee");
  await page.getByLabel("Loosening queued").uncheck();
  await page.getByLabel("Guardable now").check();
  await expect(rows).toHaveCount(3);
  await page.getByLabel("Guardable now").uncheck();
  await page.getByRole("button", { name: "Strikes" }).click();
  await expect(page.locator("th[aria-sort=descending]")).toContainText("most first");
  await expect(rows.first()).toContainText("three-strikes");
});

test("hook pages explain each state", async ({ page }) => {
  const cases: [string, string[]][] = [
    [hook.flat, ["Guardable now", "Supported", "Not guarded: static fee above the hallmark", "Not guarded: native ETH pair", "example-reviewer"]],
    [hook.unbonding, ["Unbonding", "Withdrawable from"]],
    [hook.registered, ["Registered, not active", "No hallmark is in force"]],
    [hook.suspended, ["Suspended after a recorded violation", "Bond frozen", "Settling is not available in this application yet.", "Violation recorded"]],
    [hook.codeChanged, ["Code changed since registration", "Does not match the code at the address"]],
    [hook.retired, ["Retired by its operator"]],
    [hook.revoked, ["Revoked after three strikes", "3 of 3"]],
  ];
  for (const [address, texts] of cases) {
    await page.goto(`/app/hooks/${address}`);
    await loaded(page);
    for (const t of texts) await expect(page.getByText(t, { exact: false }).first()).toBeVisible();
    await expect(page.getByText("ENS names are not available on this network.")).toBeVisible();
  }
});

test("unknown and malformed hook addresses", async ({ page }) => {
  await page.goto("/app/hooks/0x00000000000000000000000000000000deadbeef");
  await loaded(page);
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("No hook registered at this address");
  await page.goto("/app/hooks/not-an-address");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Not a hook address");
  expect(await axe(page)).toEqual([]);
});

test("scenarios: empty, error, loading, ENS and no review resolver", async ({ page }) => {
  await page.goto("/app?fixture=empty");
  await expect(page.getByRole("heading", { name: "No hooks registered yet" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "No protocol events yet" })).toBeVisible();
  await page.getByRole("link", { name: "Hooks", exact: true }).click();
  await expect(page.getByRole("heading", { name: "No hooks registered yet" })).toBeVisible();
  expect(await axe(page)).toEqual([]);

  await page.goto("/app/hooks?fixture=error");
  await expect(page.locator("main").getByRole("alert")).toContainText("Could not read protocol data");
  await expect(page.getByRole("button", { name: "Try again" })).toBeVisible();
  expect(await axe(page)).toEqual([]);

  await page.goto("/app/activity?fixture=slow");
  await expect(page.getByRole("status").filter({ hasText: "Reading protocol events" })).toBeVisible();
  expect(await axe(page)).toEqual([]);
  await expect(page.locator("main tbody tr").first()).toBeVisible({ timeout: 10_000 });

  await page.goto(`/app/hooks/${hook.flat}?fixture=ens`);
  await loaded(page);
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("flat-fee.assay-fixture.eth");
  await expect(page.getByText("canonical check passed")).toBeVisible();

  await page.goto("/app/reviews?fixture=no-review-resolver");
  await expect(page.getByRole("heading", { name: "No review resolver on this network" })).toBeVisible();
  await expect(page.getByText("Scenario: No review resolver on this network")).toBeVisible();
});

test("activity filters by event type and hook, and pages", async ({ page }) => {
  await page.goto("/app/activity");
  await loaded(page);
  const rows = page.locator("main tbody tr");
  await expect(rows).toHaveCount(25);
  await page.getByRole("button", { name: /Show \d+ more/ }).click();
  await expect(rows).not.toHaveCount(25);
  await page.getByLabel("Event type").selectOption("violations");
  await expect(rows).toHaveCount(4);
  await page.getByLabel("Hook", { exact: true }).selectOption({ label: "over-take" });
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText("Violation recorded");
});

test("the current section is marked in the application bar", async ({ page }) => {
  await page.goto(`/app/hooks/${hook.flat}`);
  await expect(page.getByRole("navigation", { name: "Application" }).getByRole("link", { name: "Hooks" })).toHaveAttribute("aria-current", "page");
});
