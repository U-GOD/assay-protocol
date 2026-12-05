import { defineConfig, devices } from "@playwright/test";

// Foundation checks run against a production build served by `next start`.
// Viewports follow the frontend-evidence skill: desktop, tablet, 390 px and 320 px.
export default defineConfig({
  testDir: "tests/e2e",
  outputDir: "test-results",
  fullyParallel: true,
  reporter: [["list"]],
  use: { baseURL: "http://127.0.0.1:3100", ...devices["Desktop Chrome"] },
  webServer: {
    command: "pnpm start",
    url: "http://127.0.0.1:3100",
    reuseExistingServer: false,
    timeout: 120_000,
  },
});
