import type { AssayProtocol } from "./boundary";

export type DataMode = "sdk" | "fixture" | "none";

/**
 * Which implementation of the boundary this build uses. `NEXT_PUBLIC_ASSAY_DATA` selects it explicitly;
 * nothing is chosen silently. Until an adapter is registered for a mode, that mode reports unavailable,
 * and the application says so instead of showing data.
 */
export function dataMode(env: string | undefined = process.env.NEXT_PUBLIC_ASSAY_DATA): DataMode {
  return env === "sdk" || env === "fixture" ? env : "none";
}

/** Adapters register here when they exist: the SDK adapter in F7, the fixture adapter in F5. */
const adapters: Partial<Record<Exclude<DataMode, "none">, () => AssayProtocol>> = {};

export function getProtocol(mode: DataMode = dataMode()): AssayProtocol | null {
  if (mode === "none") return null;
  const make = adapters[mode];
  return make ? make() : null;
}
