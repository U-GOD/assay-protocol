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
  fixture?: { scenario: string; description: string };
}

/**
 * Loads the adapter for `mode`. The fixture adapter is a separate chunk, so builds without fixtures never download
 * it. The SDK adapter registers here in F7; until then the `sdk` mode reports unavailable, and the application says
 * so instead of showing data.
 */
export async function loadProtocol(mode: DataMode, fixtureParam?: string | null): Promise<LoadedProtocol | null> {
  if (mode === "fixture") {
    const { createFixtureProtocol, fixtureScenarios, resolveScenario } = await import("./fixtures");
    const scenario = resolveScenario(fixtureParam);
    return { protocol: createFixtureProtocol(scenario), fixture: { scenario, description: fixtureScenarios[scenario] } };
  }
  return null;
}
