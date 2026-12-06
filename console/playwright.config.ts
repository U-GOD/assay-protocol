import { defineConfig, devices } from "@playwright/test";

// End-to-end checks against production builds served by `next start`. Two builds are needed:
//   pnpm build            -> .next, no protocol data (the site, the documentation, and the application's unavailable state)
//   pnpm build:fixture    -> .next-fixture, NEXT_PUBLIC_ASSAY_DATA=fixture (the application screens, app.spec.ts, swap.spec.ts)
//   pnpm build:sdk        -> .next-sdk, NEXT_PUBLIC_ASSAY_DATA=sdk (sdk.spec.ts: the real SDK and contracts on local Anvil)
// swap.spec.ts sends zero-value transactions to local Anvil (chain 31337) through a keyless test wallet. Anvil is
// started here (Foundry is a repository requirement), or a running local Anvil on port 8545 is reused. sdk.spec.ts
// deploys DevStack on that Anvil if needed and changes its state, so it runs after the fixture project
// (`--no-deps` skips that, when only sdk.spec.ts is wanted).
// Viewports follow the frontend-evidence skill: desktop, tablet, 390 px and 320 px.
export default defineConfig({
  testDir: "tests/e2e",
  outputDir: "test-results",
  fullyParallel: true,
  reporter: [["list"]],
  projects: [
    {
      name: "default-build",
      testIgnore: /(app|swap|sdk|sepolia-fork)\.spec\.ts/,
      use: { baseURL: "http://127.0.0.1:3100", ...devices["Desktop Chrome"] },
    },
    {
      name: "fixture-build",
      testMatch: /(app|swap)\.spec\.ts/,
      use: { baseURL: "http://127.0.0.1:3101", ...devices["Desktop Chrome"] },
    },
    {
      name: "sdk-build",
      testMatch: /sdk\.spec\.ts/,
      dependencies: ["fixture-build"],
      use: { baseURL: "http://127.0.0.1:3102", ...devices["Desktop Chrome"] },
    },
  ],
  webServer: [
    { command: "pnpm start", url: "http://127.0.0.1:3100", reuseExistingServer: false, timeout: 120_000 },
    { command: "pnpm start:fixture", url: "http://127.0.0.1:3101", reuseExistingServer: false, timeout: 120_000 },
    { command: "pnpm start:sdk", url: "http://127.0.0.1:3102", reuseExistingServer: false, timeout: 120_000 },
    { command: "anvil --host 127.0.0.1 --port 8545 --silent", port: 8545, reuseExistingServer: true, timeout: 60_000 },
  ],
});
