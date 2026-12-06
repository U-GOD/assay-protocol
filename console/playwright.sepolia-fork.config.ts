import { defineConfig, devices } from "@playwright/test";

// M4.4: the console built for Sepolia (chain 11155111, the SDK, the Deploy.s.sol manifest), tested against a local
// Anvil fork of Sepolia on 127.0.0.1:8556 instead of a public endpoint. Nothing here reaches Sepolia.
// Prepare, from contracts/ (docs/DEPLOYMENTS.md, "Rehearsal on a Sepolia fork"):
//   anvil --fork-url "$SEPOLIA_RPC_URL" --host 127.0.0.1 --port 8556 --silent
//   set -a; source ../.env; set +a; script/sepolia-fork-rehearsal.sh
// then, from console/: pnpm build:sepolia-fork && pnpm e2e:sepolia-fork
// The fork is not started here: it must already hold the rehearsed deployment.
export default defineConfig({
  testDir: "tests/e2e",
  testMatch: /sepolia-fork\.spec\.ts/,
  outputDir: "test-results",
  reporter: [["list"]],
  // A fork fetches untouched Sepolia state from its upstream RPC on first use, so the first reads are slow.
  timeout: 180_000,
  projects: [{ name: "sepolia-fork-build", use: { baseURL: "http://127.0.0.1:3103", ...devices["Desktop Chrome"] } }],
  webServer: [{ command: "pnpm start:sepolia-fork", url: "http://127.0.0.1:3103", reuseExistingServer: false, timeout: 120_000 }],
});
