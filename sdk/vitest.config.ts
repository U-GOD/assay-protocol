import { defineConfig } from "vitest/config";

// Two projects. `unit` runs without any network. `integration` starts a local Anvil, deploys the repository's
// contracts with DevStack (contracts/script/DevStack.s.sol) and runs the SDK against them. It never contacts a
// public network.
export default defineConfig({
  test: {
    projects: [
      { test: { name: "unit", include: ["test/*.test.ts"] } },
      {
        test: {
          name: "integration",
          include: ["test/integration/*.test.ts"],
          globalSetup: ["test/integration/setup.ts"],
          testTimeout: 60_000,
          hookTimeout: 600_000,
          fileParallelism: false,
        },
      },
    ],
  },
});
