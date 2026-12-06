// The SDK adapter (SDK_BOUNDARY.md section 1, rule 3): the real SDK behind the boundary. The SDK implements the
// boundary's version 2 directly, so this file only chooses the deployment and the RPC endpoint; it adds no protocol
// logic. Loaded only in builds with NEXT_PUBLIC_ASSAY_DATA=sdk.
import { createAssayProtocol, parseManifest } from "@assay/sdk";
import { rpcUrlFor } from "@/config/networks";
import type { AssayProtocol } from "./boundary";

/**
 * The deployment manifest, inlined at build time by next.config.ts from ASSAY_MANIFEST (default: the DevStack
 * manifest, contracts/deployments/local.json). Addresses come only from it.
 */
export function createSdkProtocol(manifestJson: string | undefined = process.env.NEXT_PUBLIC_ASSAY_MANIFEST): AssayProtocol | null {
  if (!manifestJson) return null;
  const deployment = parseManifest(JSON.parse(manifestJson));
  const rpcUrl = rpcUrlFor(deployment.chainId);
  if (!rpcUrl) return null;
  return createAssayProtocol({ deployment, rpcUrl });
}
