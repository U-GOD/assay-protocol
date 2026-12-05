// @assay/sdk public entry point. The interface is docs/frontend/SDK_BOUNDARY.md, version 2.
export { createAssayProtocol, type AssayConfig } from "./protocol.js";
export { parseManifest, DeploymentError, type Deployment } from "./manifest.js";
export { decodeError, decodeRevertData } from "./errors.js";
export { boundFor, marginBps, withinBound } from "./measurement.js";
export { permissionsOf } from "./hooks.js";
export { AssayError, MIN_SQRT_PRICE, MAX_SQRT_PRICE } from "./swap.js";
export * as abi from "./abi.js";
export type * from "./types.js";
