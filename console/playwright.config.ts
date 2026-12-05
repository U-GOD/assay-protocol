import { defineConfig, devices } from "@playwright/test";

// End-to-end checks against production builds served by `next start`. Two builds are needed:
//   pnpm build            -> .next, no protocol data (the site, the documentation, and the application's unavailable state)
//   pnpm build:fixture    -> .next-fixture, NEXT_PUBLIC_ASSAY_DATA=fixture (the application screens, tests/e2e/app.spec.ts)
// Viewports follow the frontend-evidence skill: desktop, tablet, 390 px and 320 px.
export default defineConfig({
  testDir: "tests/e2e",
  outputDir: "test-results",
  fullyParallel: true,
  reporter: [["list"]],
  projects: [
    {
      name: "default-build",
      testIgnore: /app\.spec\.ts/,
      use: { baseURL: "http://127.0.0.1:3100", ...devices["Desktop Chrome"] },
    },
    {
      name: "fixture-build",
      testMatch: /app\.spec\.ts/,
      use: { baseURL: "http://127.0.0.1:3101", ...devices["Desktop Chrome"] },
    },
  ],
  webServer: [
    { command: "pnpm start", url: "http://127.0.0.1:3100", reuseExistingServer: false, timeout: 120_000 },
    { command: "pnpm start:fixture", url: "http://127.0.0.1:3101", reuseExistingServer: false, timeout: 120_000 },
  ],
});
