import type { AssayProtocol } from "./boundary";

export type DataMode = "sdk" | "fixture" | "none";

/**
 * Which implementation of the boundary this build uses. `NEXT_PUBLIC_ASSAY_DATA` selects it explicitly at build
 * time; nothing is chosen silently.
 */
export function dataMode(env: string | undefined = process.env.NEXT_PUBLIC_ASSAY_DATA): DataMode {
  return env === "sdk" || env === "fixture" ? env : "none";
}

export interface LoadedProtocol {
  protocol: AssayProtocol;
  /** Present only for the fixture adapter: the scenario in use and its description, shown in the fixture banner. */
  fixture?: {
    scenario: string;
    description: string;
    /** Swap amounts (base units) that have prepared fixture results for a pool, direction and mode. */
    preparedAmounts: (poolId: string, zeroForOne: boolean, mode: "exact-input" | "exact-output") => bigint[];
  };
}

/**
 * Loads the adapter for `mode`. The `sdk` mode reports unavailable (and the application says so instead of showing
 * data) when the build has no deployment manifest or no RPC endpoint for the manifest's chain.
 *
 * The fixture branch also tests the build-time variable directly. Next inlines it, so in any build without
 * `NEXT_PUBLIC_ASSAY_DATA=fixture` the condition is constant false and the fixture adapter is not emitted at all
 * (checked by tests/e2e/foundation.spec.ts and `report:js`). The SDK branch works the same way.
 */
export async function loadProtocol(mode: DataMode, fixtureParam?: string | null): Promise<LoadedProtocol | null> {
  if (process.env.NEXT_PUBLIC_ASSAY_DATA === "fixture" && mode === "fixture") {
    const { createFixtureProtocol, fixtureScenarios, resolveScenario, preparedAmounts } = await import("./fixtures");
    const scenario = resolveScenario(fixtureParam);
    return {
      protocol: createFixtureProtocol(scenario),
      fixture: {
        scenario,
        description: fixtureScenarios[scenario],
        preparedAmounts: (poolId, zeroForOne, mode) => preparedAmounts(poolId as `0x${string}`, zeroForOne, mode),
      },
    };
  }
  if (process.env.NEXT_PUBLIC_ASSAY_DATA === "sdk" && mode === "sdk") {
    const { createSdkProtocol } = await import("./sdk-adapter");
    const protocol = createSdkProtocol();
    return protocol ? { protocol } : null;
  }
  return null;
}
