# Assay frontend: architecture

Status: Stage 2 proposal, 2026-12-05, revised the same day after the maintainer's decisions: the application is `console/` (FD-2), and the SDK is Cursor's M4.2, consumed only through `SDK_BOUNDARY.md` (FD-1). Where this file describes SDK internals, read them as requirements on M4.2, not as console code.

## 1. Shape

One pnpm workspace at the repository root:

```
package.json, pnpm-workspace.yaml   workspace root (no code)
sdk/                                protocol integration layer (plan 5.7, M4.2, Cursor)
console/                            public site, application, documentation (Claude Code)
contracts/                          unchanged; ABIs come from contracts/out
```

The three experiences are three route trees in one Next.js application, each with its own layout, navigation and loading behavior (`ROUTES.md`). They share only the design tokens, the primitives and the SDK. This keeps one identity and one build, with no cross-application drift. The documentation remains a separate product to the reader: its own header, search, sidebar and table of contents, and no application chrome.

Why one application rather than three:
- The protocol has one source of truth (contracts and the SDK).
- Three deployments would triple configuration.
- The site and documentation are mostly static, so the shared bundle cost is small with server components.

If the documentation later needs its own domain, the `docs` route tree can be served there unchanged.

## 2. Stack

Versions are pinned exactly at the foundation milestone (no ranges), choosing releases at least two weeks old. Current versions on 2026-12-05: Next.js 16.5, React 19.3, wagmi 3.7, viem 2.58, TanStack Query 5.108, Playwright 1.65, Vitest 5.1.

| Concern | Choice | Reason |
|---|---|---|
| Framework | Next.js App Router, React, TypeScript strict | Server components render the site and documentation with almost no client JavaScript. Client components only where chain state is read. |
| Chain access | viem | Required by `AGENTS.md` section 10. |
| Wallet | wagmi with the injected connector and EIP-6963 discovery, custom interface | No third-party modal, no WalletConnect project ID (a credential). WalletConnect can be added later. |
| Data fetching and cache | TanStack Query (bundled with wagmi) | One cache for reads, logs and simulations, with explicit keys and invalidation. |
| Styling | CSS custom properties (the tokens) and CSS Modules | Zero runtime. A single token file is the only place colors exist, which enforces `DESIGN_SYSTEM.md` section 4. |
| Fonts | `next/font` with self-hosted Schibsted Grotesk, IBM Plex Sans and IBM Plex Mono | No runtime font request. |
| Documentation content | MDX pages in `console/src/app/docs`, compiled with `@next/mdx` | Content in the repository, reviewable in diffs. Custom components for callouts, the hallmark mark, readouts and code blocks. |
| Documentation search | Build-time index of headings and paragraphs, searched client-side with MiniSearch | Searches the actual content, needs no service or account, and loads only on `/docs`. |
| Tests | Vitest (sdk logic, components with Testing Library), Playwright with axe (journeys, viewports, accessibility) | `AGENTS.md` section 10; `TOOLING.md` section 5. |

## 3. Layers in the application

```
console/src/app/            routes (server components by default)
console/src/features/       hooks, swap, activity, reviews, operate: data hooks and feature components
console/src/components/     primitives (Button, Field, Table, Status, Address, HallmarkMark, Readout, MeasurementScale, Callout)
console/src/design/         tokens.css, typography, global styles
console/src/config/         networks.ts: the only place networks and deployments are selected
sdk/src/                abis, addresses, registry, vault, router, resolver, logs, errors, bound math
```

Rules:
- **Components never call the chain.** Feature hooks call the SDK through TanStack Query, and components receive typed data.
- **Wallet state and protocol data are separate.** The account and chain come from wagmi; protocol data is keyed by `chainId` and contract address and does not depend on the account, except for account-specific reads (allowance, balances, claimable bounty).
- **No address in a component.** Addresses come from the SDK through the boundary (`NetworkInfo.contracts`); the console holds none.

## 4. The SDK (`sdk/`, plan 5.7)

Scope needed by the frontend, all pure TypeScript over viem, each with unit tests:

| Module | Contents |
|---|---|
| `abis` | Generated from `contracts/out` for `AssayRouter`, `AssayRegistry`, `BondVault`, `AssayResolver`, plus the CurveMeter errors. Generated, never edited by hand. |
| `addresses` | Generated from deployment manifests: `contracts/deployments/<network>.json` and the local stack's manifest. Mirrors `docs/DEPLOYMENTS.md` for external contracts. |
| `registry` | `getHook`, `getGuardView`, `listHooks` (from `HookRegistered` logs), `hookPermissions(address)` (decode the 14 flag bits and the `REJECTED_HOOK_FLAGS` check). |
| `vault` | `getBond`, `getClaimable`, settle and claim builders. |
| `router` | `buildGuardedSwap`, `simulateGuardedSwap` (approve plus swap through `eth_simulateV1` where available, `eth_call` otherwise), `decodeSwapOutcome` (receipt logs to a typed outcome). |
| `bound` | D-003 bound computation (`floor` and `ceil` exactly as the contract), margin to the bound in token units and basis points. |
| `errors` | Decode any revert into a typed union: `HookNotGuardable`, `NonConforming`, CurveMeter errors, `LimitNotMet`, registry and vault errors, unknown. Each with a message that never calls a refusal a violation. |
| `resolver` | `readRecords(name)`, `canonicalHook(name)`; network-aware (unavailable without ENSv2). |
| `logs` | Chunked `getLogs` from the deployment block, typed decoding for every event in `FEATURE_MATRIX.md`. |

Anything beyond this (the TypeScript meter port, M4.3) stays out of scope.

## 5. Data strategy and RPC budget

- **Reads** are batched with multicall where the network has Multicall3. On a local Anvil chain the stack script deploys one.
- **Logs** are read once per session from the deployment block in chunks (default 10,000 blocks, configurable per network) and cached by `chainId`, contract and block range. Refresh is manual ("Refresh" control) or automatic after a transaction this session confirmed, from the last cached block onward.
- **No polling loops.** Window-focus refetching is off. The only live subscription is the receipt wait for a transaction the user sent.
- **Rate limits and failures**: retry with backoff on HTTP 429 (at most three attempts), then show a clear error with a retry action. A failed log read never blanks data already shown.
- **Freshness**: every chain-derived panel shows the block it was read at.

## 6. Guarded swap transaction flow

States: `editing`, `simulating`, `needs-approval`, `approving`, `ready`, `signing`, `pending`, then one of `executed`, `violation-recorded`, `violation-not-recorded`, `refused` or `failed`.

1. **Editing.** The form is limited to what the router supports:
   - registered pools of guardable hooks;
   - ERC-20 pairs only;
   - exact input or exact output;
   - amount, limit, deadline and recipient (reporter optional, defaulting to the trader).
2. **Pre-checks before any simulation**, using `guardView` and pool data:
   - guardable status;
   - static pool fee above the hallmark;
   - native currency;
   - zero amount.
3. **Simulation.** Shows:
   - the expected outcome;
   - amounts;
   - the baseline and the bound where available;
   - the decoded refusal, if any.

   If the simulation predicts a violation, the interface says so before signing: sending will record a violation against the hook, move no tokens, and name the reporter.
4. **Approval** of the input token if the allowance is short. The amount defaults to exactly the needed amount.
5. **Signing**, then a receipt wait. The result is decoded from the receipt logs, not from the simulation.
6. **Result panel**, per the outcome mapping in `DESIGN_SYSTEM.md` section 4, with the transaction hash and block. An explorer link is shown only on networks with a configured explorer.

## 7. Networks and environments

| Network | Status | Source of addresses |
|---|---|---|
| Local Anvil, isolated (chain 31337) | Planned with the local stack (FD-3) | Manifest written by the stack script |
| Local Anvil, Sepolia fork (chain 11155111 on localhost) | Planned with the local stack | Same, plus `docs/DEPLOYMENTS.md` for ENSv2 and PoolManager |
| Sepolia | Disabled until M4.4 is deployed and recorded | `contracts/deployments/sepolia.json` |

A network appears in the network selector only when it has a complete deployment manifest. Nothing is hard-coded.

Local stack (FD-3), `contracts/script/DevStack.s.sol`:
1. Deploy, or use the forked, PoolManager.
2. Deploy two mock ERC-20 tokens and Multicall3.
3. Deploy Assay. Isolated mode uses the test ENS stubs; fork mode follows `Deploy.s.sol` with a funded local account.
4. Deploy the demonstration hooks at addresses whose low bits carry their permissions (CREATE2 salt mining): `FeeOnlyHook` (honest, fee only) and `OwnedBaitHook` (takes a configurable cut in `afterSwap`), both from the test fixtures.
5. Create pools, add liquidity, register, bond and activate the hooks.
6. Write the manifest.

No contract code changes.

## 8. Rendering and performance

- Site and documentation pages are static server components. Client JavaScript there is limited to navigation menus, the theme switch, the copy button and documentation search (loaded on interaction).
- Application routes render the shell on the server and load chain data on the client.
- The SVG graphics are inline, sized by `viewBox` and free of raster images.
- Budget: under 90 KB of compressed JavaScript for a site page, under 250 KB for the swap page. Checked in the end-to-end suite with the build's route sizes.

## 9. Risks

| Risk | Mitigation |
|---|---|
| `eth_simulateV1` missing on a provider | Fall back to `eth_call` of the swap (outcome and amounts), and state that the baseline is shown after execution. |
| Log reads over long ranges on public RPC | Deployment-block start, chunking, caching. The indexer (M4.5) can replace it without changing components. |
| Hook address mining in the stack script is slow on `/mnt/c` | Mine salts once and record them in the script, with a check that the resulting address carries the expected bits. |
| Next.js or wagmi major changes | Exact pins; upgrades are separate commits with the test suite. |
