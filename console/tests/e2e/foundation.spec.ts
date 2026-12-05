import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";
import { docsNav } from "../../src/app/docs/nav";

// Foundation checks (IMPLEMENTATION_PLAN.md F1, acceptance 3): every route at four viewports and both themes.
// Data source: static pages; no chain access. Screenshots go to screens/ (outside test-results, which Playwright empties on every run) for visual inspection.
const routes = [
  { path: "/", name: "home" },
  { path: "/protocol", name: "protocol" },
  { path: "/how-it-works", name: "how" },
  { path: "/security", name: "security" },
  { path: "/app", name: "app" },
  { path: "/docs", name: "docs" },
  { path: "/docs/developers/devstack", name: "docs-devstack" },
  { path: "/docs/reference/errors", name: "docs-errors" },
  { path: "/docs/concepts/hallmarks", name: "docs-hallmarks" },
];
const viewports = [
  { name: "1440", width: 1440, height: 1000 },
  { name: "768", width: 768, height: 1024 },
  { name: "390", width: 390, height: 844 },
  { name: "320", width: 320, height: 700 },
];
const themes = ["light", "dark"] as const;

for (const route of routes) {
  for (const vp of viewports) {
    for (const theme of themes) {
      test(`${route.name} at ${vp.name}px, ${theme}`, async ({ page }) => {
        const errors: string[] = [];
        page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
        page.on("pageerror", (e) => errors.push(e.message));
        await page.setViewportSize({ width: vp.width, height: vp.height });
        await page.emulateMedia({ colorScheme: theme, reducedMotion: "reduce" });
        await page.goto(route.path);
        await page.evaluate(() => document.fonts.ready);

        const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
        expect(overflow, "horizontal overflow in px").toBeLessThanOrEqual(0);
        await expect(page.locator("h1")).toHaveCount(1);
        await expect(page.locator("main#main")).toHaveCount(1);

        await page.screenshot({ path: `screens/${route.name}-${vp.name}-${theme}.png`, fullPage: true });

        await page.keyboard.press("Tab");
        const first = page.locator(":focus");
        await expect(first).toHaveText("Skip to content");
        const outline = await first.evaluate((el) => getComputedStyle(el).outlineStyle);
        expect(outline).not.toBe("none");

        const axe = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"]).analyze();
        expect(axe.violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`)).toEqual([]);

        expect(errors).toEqual([]);
      });
    }
  }
}

test("site menu collapses below 960 px and opens with the keyboard", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/");
  const toggle = page.getByRole("button", { name: "Menu" });
  const link = page.getByRole("navigation", { name: "Site" }).getByRole("link", { name: "Security" });
  await expect(toggle).toHaveAttribute("aria-expanded", "false");
  await expect(link).toBeHidden();
  await toggle.focus();
  await page.keyboard.press("Enter");
  await expect(toggle).toHaveAttribute("aria-expanded", "true");
  await expect(link).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(toggle).toHaveAttribute("aria-expanded", "false");
  await expect(toggle).toBeFocused();
});

test("documentation menu starts closed on phones and open on desktop", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/docs");
  const intro = page.getByRole("navigation", { name: "Documentation" }).getByRole("link", { name: "Introduction" });
  await expect(intro).toBeHidden();
  await page.getByRole("button", { name: "Documentation menu" }).click();
  await expect(intro).toBeVisible();
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.reload();
  await expect(page.getByRole("button", { name: "Documentation menu" })).toBeHidden();
  await expect(intro).toBeVisible();
});

// Every documentation page, at a desktop and a phone width: no overflow, one h1, no accessibility violations.
const docPages = docsNav.flatMap((s) => s.pages);
for (const vp of [viewports[0]!, viewports[2]!, viewports[3]!]) {
  test(`all ${docPages.length} documentation pages at ${vp.name}px`, async ({ page }) => {
    test.setTimeout(240_000);
    await page.setViewportSize({ width: vp.width, height: vp.height });
    const problems: string[] = [];
    page.on("pageerror", (e) => problems.push(e.message));
    for (const doc of docPages) {
      await page.goto(doc.href);
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      if (overflow > 0) problems.push(`${doc.href}: ${overflow}px horizontal overflow`);
      if ((await page.locator("h1").count()) !== 1) problems.push(`${doc.href}: not exactly one h1`);
      const axe = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"]).analyze();
      for (const v of axe.violations) problems.push(`${doc.href}: ${v.id} ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`);
    }
    expect(problems).toEqual([]);
  });
}

test("documentation search finds content and follows a result with the keyboard", async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto("/docs");
  const box = page.getByRole("searchbox", { name: "Search the documentation" });
  await box.fill("unbond");
  const results = page.getByRole("search").getByRole("link");
  await expect(results.first()).toBeVisible();
  await expect(page.getByRole("search").getByRole("status")).toContainText("result");
  await expect(results.filter({ hasText: "Bond and activate" }).first()).toBeVisible();
  await box.fill("zzqqxx");
  await expect(page.getByRole("search").getByRole("status")).toContainText("No results");
  await box.fill("canonicalHook");
  await results.first().focus();
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/\/docs\//);
  await expect(box).toHaveValue("");
});

test("documentation search works on a phone", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/docs/quickstart");
  const box = page.getByRole("searchbox", { name: "Search the documentation" });
  await expect(box).toBeVisible();
  await box.fill("custom curve");
  await expect(page.getByRole("search").getByRole("link").first()).toBeVisible();
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBeLessThanOrEqual(0);
  await page.keyboard.press("Escape");
  await expect(box).toHaveValue("");
});

test("previous and next links follow the sidebar order", async ({ page }) => {
  await page.goto("/docs/quickstart");
  const pager = page.getByRole("navigation", { name: "Previous and next pages" });
  await expect(pager.getByRole("link", { name: /Core concepts/ })).toHaveAttribute("href", "/docs/concepts");
  await expect(pager.getByRole("link", { name: /Networks and status/ })).toHaveAttribute("href", "/docs/networks");
  await page.goto("/docs");
  await expect(pager.getByRole("link")).toHaveCount(1);
  await page.goto("/docs/reference/glossary");
  await expect(pager.getByRole("link")).toHaveCount(1);
});

test("without a data adapter, every application screen says so and shows no data", async ({ page }) => {
  const fixtureRequests: string[] = [];
  page.on("request", (r) => r.url().includes("fixtures") && fixtureRequests.push(r.url()));
  for (const path of ["/app", "/app/hooks", "/app/activity", "/app/reviews", "/app/swap", "/app/hooks/0x0001000000000000000000000000000000002044"]) {
    await page.goto(path);
    await expect(page.getByRole("heading", { name: "Protocol data is not available in this build" })).toBeVisible();
    await expect(page.getByRole("button", { name: /Connect a browser wallet|Simulate swap/ })).toHaveCount(0);
    await expect(page.getByText("Development fixture data")).toHaveCount(0);
    await expect(page.locator("main table")).toHaveCount(0);
  }
  expect(fixtureRequests).toEqual([]);
});

test("the default build contains no fixture adapter code", async () => {
  // NEXT_PUBLIC_ASSAY_DATA is inlined at build time, so the fixture branch is removed outright (next.config.ts).
  const { readdirSync, readFileSync } = await import("node:fs");
  const dir = ".next/static/chunks";
  const files = readdirSync(dir).filter((f) => f.endsWith(".js"));
  expect(files.length).toBeGreaterThan(0);
  const leaking = files.filter((f) => /createFixtureProtocol|Development fixtures|Fixture mode has no prepared/.test(readFileSync(`${dir}/${f}`, "utf8")));
  expect(leaking).toEqual([]);
});
