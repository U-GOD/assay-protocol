import { defineConfig } from "@playwright/test";

// README screenshots (docs/assets/screenshots/), captured from the real rendered pages of the SDK build against the
// repository contracts on local Anvil with DevStack. Not a test suite: `pnpm screenshots` after `pnpm build:sdk`.
// Anvil is started here, or a running local Anvil on 8545 is reused; DevStack is deployed if needed, and the chain is
// restored to its post-deployment snapshot afterwards. Nothing here reaches a public network.
export default defineConfig({
  testDir: "tests/e2e",
  testMatch: /screenshots\.capture\.ts/,
  outputDir: "test-results",
  reporter: [["list"]],
  timeout: 300_000,
  use: { baseURL: "http://127.0.0.1:3102", viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1, colorScheme: "light", reducedMotion: "reduce" },
  webServer: [
    { command: "pnpm start:sdk", url: "http://127.0.0.1:3102", reuseExistingServer: false, timeout: 120_000 },
    { command: "anvil --host 127.0.0.1 --port 8545 --silent", port: 8545, reuseExistingServer: true, timeout: 60_000 },
  ],
});
