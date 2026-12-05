import { defineConfig, devices } from "@playwright/test";

// End-to-end checks against production builds served by `next start`. Two builds are needed:
//   pnpm build            -> .next, no protocol data (the site, the documentation, and the application's unavailable state)
//   pnpm build:fixture    -> .next-fixture, NEXT_PUBLIC_ASSAY_DATA=fixture (the application screens, app.spec.ts, swap.spec.ts)
// swap.spec.ts sends zero-value transactions to local Anvil (chain 31337) through a keyless test wallet. Anvil is
// started here (Foundry is a repository requirement), or a running local Anvil on port 8545 is reused.
// Viewports follow the frontend-evidence skill: desktop, tablet, 390 px and 320 px.
export default defineConfig({
  testDir: "tests/e2e",
  outputDir: "test-results",
  fullyParallel: true,
  reporter: [["list"]],
  projects: [
    {
      name: "default-build",
      testIgnore: /(app|swap)\.spec\.ts/,
      use: { baseURL: "http://127.0.0.1:3100", ...devices["Desktop Chrome"] },
    },
    {
      name: "fixture-build",
      testMatch: /(app|swap)\.spec\.ts/,
      use: { baseURL: "http://127.0.0.1:3101", ...devices["Desktop Chrome"] },
    },
  ],
  webServer: [
    { command: "pnpm start", url: "http://127.0.0.1:3100", reuseExistingServer: false, timeout: 120_000 },
    { command: "pnpm start:fixture", url: "http://127.0.0.1:3101", reuseExistingServer: false, timeout: 120_000 },
    { command: "anvil --host 127.0.0.1 --port 8545 --silent", port: 8545, reuseExistingServer: true, timeout: 60_000 },
  ],
});
