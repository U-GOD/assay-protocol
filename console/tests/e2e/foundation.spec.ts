import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

// Foundation checks (IMPLEMENTATION_PLAN.md F1, acceptance 3): every route at four viewports and both themes.
// Data source: static pages; no chain access. Screenshots go to screens/ (outside test-results, which Playwright empties on every run) for visual inspection.
const routes = [
  { path: "/", name: "home" },
  { path: "/app", name: "app" },
  { path: "/docs", name: "docs" },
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
