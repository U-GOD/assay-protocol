# Assay frontend: status

Single source of truth for frontend progress. Protocol status stays in `docs/STATUS.md`. Read this file, then `IMPLEMENTATION_PLAN.md` (milestones and acceptance), `SDK_BOUNDARY.md` (what the console may and may not do), `DESIGN_SYSTEM.md`, `ARCHITECTURE.md` and `ROUTES.md`.

## Current state

| Milestone | State | Notes |
|---|---|---|
| Stage 1 and 2 documents | Done | Approved 2026-12-05 |
| Stage 3 plan | Done | `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md` |
| F1 Workspace and console foundation | DONE (Claude Code, 2026-12-05) | All five acceptance items met; see F1 evidence |
| F2 Local stack | DONE (Claude Code, 2026-12-05) | See F2 evidence |
| F3 Public site | DONE (Claude Code, 2026-12-05) | Budget criterion replaced by maintainer decision; see F3 evidence |
| F4 Documentation | DONE (Claude Code, 2026-12-05) | 64 pages, search, previous and next links, link check; see F4 evidence |
| F5 Application read paths | DONE (Claude Code, 2026-12-05) | Against the fixture adapter; SDK integration is F7. See F5 evidence |
| F6 Guarded swap | DONE (Claude Code, 2026-12-05); connected to the SDK in F7 | The screen, wallet layer and state machine. Runs against the real SDK and contracts since F7 (local DevStack only; no public deployment). See F6 and F7 evidence |
| F7 SDK integration | DONE for the swap and read paths (Claude Code, 2026-12-06) | Both acceptance items met, verified in the browser against local Anvil with DevStack and the repository contracts; see F7 evidence. Not covered (SDK does not provide them): ENS names, reviews, operator actions |
| F8 Validation | NOT STARTED | |
| F9 Operator screens | NOT STARTED | |

## Approved decisions (2026-12-05)

| ID | Decision |
|---|---|
| DS-1 | Approved: palette A light, C dark; Schibsted Grotesk, IBM Plex Sans, IBM Plex Mono. Final only after rendered screens pass inspection. Verify font licensing, loading and fallbacks. |
| FD-1 | SDK stays with Cursor (M4.2). The console builds against `SDK_BOUNDARY.md`, may use labeled development fixtures, and must not duplicate protocol logic. |
| FD-2 | Frontend directory is `console/`. No `web/`. |
| FD-3 | Approved: `contracts/script/DevStack.s.sol`, real contracts and demonstration hooks, no production behavior changes, documented setup and reset. |
| FD-4 | Approved: trader screens first, operator screens at `/app/operate` later. |
| FT-1 | Approved for inspection and use: accessibility guidance from `addyosmani/web-quality-skills` (read, not installed). Tooling discovery closed. FT-2 (Playwright MCP) not adopted. |

Standing limits from the maintainer: no extra agents, no repeated design research, no unnecessary installs, no polling, no repeated full suites, no background processes, no deployment or broadcast, no production contract changes, no pushing, one file per commit.

## F1 evidence (2026-12-05)

| Check | Command (from `console/`) | Result |
|---|---|---|
| Typecheck | `pnpm typecheck` | Pass, no output |
| Unit tests | `pnpm test` | 8 of 8 pass (`tests/unit/presentation.test.ts`) |
| Build | `pnpm build` | Pass; `/`, `/app`, `/docs` prerendered static |
| End to end | `LD_LIBRARY_PATH=$HOME/.cache/assay-chromium-libs/root/usr/lib/x86_64-linux-gnu pnpm e2e` | 24 of 24 pass: 3 routes, 4 viewports (1440, 768, 390, 320), 2 themes; no overflow, no console errors, no axe WCAG 2.2 AA violations, skip link first, one `h1` |
| Visual inspection | screenshots in `console/screens/` (ignored) | Five findings, all fixed: envelope label crossed by a marker stem (moved to an HTML legend); figure text about 7 px on phones (enlarged below 640 px); "Open the app" wrapped at 390 px (nowrap; header nav link hidden below 480 px, still in hero and footer); docs header overflow of 60 px at 320 px (section label hidden below 400 px); Markdown table not rendered by plain MDX (HTML table, no new plugin) |
| Fonts | inspection of `.next` output | Self-hosted by `next/font`; no reference to Google servers in the build; 4 latin WOFF2 files preloaded, other subsets loaded on demand by `unicode-range`; Arial fallback faces with `size-adjust` and ascent and descent overrides (no layout shift). All three families are SIL Open Font License 1.1 |

Data source for every F1 screen: static content and example values labeled as such. No chain access.

**Local browser libraries.** The cached Playwright Chromium (revision 1255, matching `@playwright/test` 1.65.1) needs `libnspr4`, `libnss3` and `libasound2`, which this WSL image lacks. They were fetched without root (`apt-get download libnspr4 libnss3 libasound2t64`) and extracted with `dpkg-deb -x` into `~/.cache/assay-chromium-libs/root`; no system change. Use the `LD_LIBRARY_PATH` prefix shown above. On a machine with these libraries, plain `pnpm e2e` works.

## F2 evidence (2026-12-05)

| Check | Command (from `contracts/`) | Result |
|---|---|---|
| Foundry test | `forge test --match-path test/integration/DevStack.t.sol` | 1 of 1 pass: both hooks Active with permission bits `0x44`; `steady` swap Executed; `bait` at 75 bp ViolationRecorded, Suspended, bond no longer counted |
| Local deployment | `anvil`, then `forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked --sender 0xf39F...2266` | Completed; manifest written to `deployments/local.json` (ignored) |
| Demonstration | same with `--sig "demo()"` | `steady` 0 (Executed), `bait` 1 (ViolationRecorded); `cast` confirms status 2 and 3, `isBonded(bait)` false, one `GuardedSwapExecuted` and one `ViolationRecorded` log |
| Reproducibility | Anvil restarted, deployment rerun | Manifest identical byte for byte (all addresses, salts, pool ids) |

Measured values (exact input 1 DEMA): baseline 996503243133298050, bound 993513733403898155 (D-003 floor, 30 bp), `steady` delivered 995506739890164752, `bait` measured 989029468809798315 (45 bp past the bound). These now drive the landing figure, labeled as a local Anvil run. Setup, addresses, reset and troubleshooting: `DEVSTACK.md`.

Deviations from the F2 plan, recorded in `DEVSTACK.md` section 7:
- Both demonstration hooks are `OwnedBaitHook`, because `FeeOnlyHook` has no `owner()` and cannot be registered by an ordinary account.
- Only the isolated mode is implemented. Fork mode needs a Sepolia RPC and is deferred.
- No Multicall3: no source in the repository, and nothing needs it yet.

## F3 evidence (2026-12-05)

| Check | Result |
|---|---|
| Routes | `/`, `/protocol`, `/how-it-works`, `/security`, all static |
| Landing sections | Hero with measured figure; the problem; seven-step flow; architecture diagram; guarantee boundaries; reproducible demonstration (table and commands); evidence and status; call to action |
| Typecheck, unit tests, build | Pass; 12 of 12 unit tests (adds truncating formatter tests) |
| End to end | 50 of 50 pass: 6 routes x 4 viewports x 2 themes (overflow, console errors, axe WCAG 2.2 AA, skip link, one `h1`), plus site-menu keyboard test and docs-menu default-state test |
| Visual inspection | Desktop and 390 px for all site pages; element captures at 390 and 320 px of the figure, menu and tables. Fixed: the close figure labels at 390 px (bound label now ends at its line); the docs menu now starts closed below 960 px and open on desktop; base-unit numbers wrapping mid-group (now wrap only at commas, and the demo table stacks below 640 px) |
| Accuracy review | Fixed: the hero called the bait amount "delivered" (a violating swap delivers nothing); the namer rule includes accounts the hook approves; bound rounding favors the hook, not the trader; the bounty default is the swap's sender, not necessarily the trader. Custom-curve hooks are stated as unsupported everywhere |
| JavaScript budget | Met under the approved replacement (2026-12-05): under 30 KB of compressed page-specific JavaScript beyond the shared framework baseline. Site pages: 3.9 to 4.4 KB of their own on a 170.8 KB shared baseline (`pnpm report:js`) |

## F4 evidence (2026-12-05)

| Check | Result |
|---|---|
| Pages | 64, matching `ROUTES.md` section 3 (Introduction at `/docs`; `developers/devstack` replaces `developers/anvil`). Written from the contracts, `SDK_BOUNDARY.md`, `IMPLEMENTATION_PLAN.md`, `DECISIONS.md`, `OPERATORS.md` and the recorded limitations. Procedural pages follow the page template |
| Source labels | `<Source>` marks local DevStack data, example values, planned features (SDK, application screens) and the absence of live data. No public addresses, metrics or deployments appear; `reference/addresses` says none exist |
| Accuracy checks | Constants and router behavior checked against the sources (recording failure still returns `ViolationRecorded`; native ETH refusal; payer and reporter). The `cast` swap example in `developers/examples` was run against a fresh DevStack: outcome 0, 1e18 in, 995506739890164752 out |
| DevStack guide | `/docs/developers/devstack`; the landing page links to it instead of naming the repository path. `/protocol`, `/how-it-works` and `/security` gained "In the documentation" links; the reviews caption links to the repository folder |
| Search | `/docs/search-index.json`, built at build time from the MDX sources (heading and paragraph level), fetched on first use; 27.7 KB compressed. No dependency (minisearch not used) |
| Previous and next | From the sidebar order in `nav.ts` |
| Unit tests | 22 of 22: nav and page parity, titles, no em dashes, every internal link and anchor in MDX and site TSX resolves (more than 50 links), parser and search tests on real content |
| End to end | 80 of 80: the 6 F3 routes plus three docs routes at 4 viewports x 2 themes; all 64 docs pages at 1440, 390 and 320 px (overflow, one `h1`, axe WCAG 2.2 AA); search with the keyboard on desktop and a phone; previous and next links; the two menu tests |
| JavaScript | `pnpm report:js`: shared baseline 170.8 KB; docs pages 6.9 KB page-specific (search and pager), site pages 3.9 to 4.4 KB; all within the 30 KB budget |
| Visual inspection | Desktop 1440 px and phone 390 px: DevStack page, search panel open, pager, hallmarks page; element captures of tables and code blocks. Fixed: the copy button covered long command lines (now in its own row); identifiers in tables broke mid-word or widened the page at 320 px (tables now scroll in a focusable region, identifiers stay whole); the example label sat below the mark it labels |
| Defect fixed | Text typed into search before hydration was ignored, which made the search test flaky; the field is now adopted on mount and the index loads whenever a query exists. Search tests then passed three repeated runs |
| Dependencies | `remark-gfm` 4.0.1 (tables), pinned |

## F5 evidence (2026-12-05)

| Check | Result |
|---|---|
| Screens | `/app` (overview), `/app/hooks`, `/app/hooks/[address]`, `/app/activity`, `/app/reviews`. Read-only: no transactions, no wallet, no settle or operator actions. The application bar lists only built sections |
| Boundary | Built only against `src/protocol/boundary.ts` (unchanged). `loadProtocol` imports the fixture adapter on demand, only when `NEXT_PUBLIC_ASSAY_DATA=fixture`; the `sdk` mode reports unavailable until F7. No protocol logic in the console: bounds, margins, guardability and permissions come from the adapter |
| Data layer | `@tanstack/react-query` 5.108.2 (the read cache in `ARCHITECTURE.md`): no focus refetching, no polling, retries only for errors the SDK marks retryable, at most three |
| Fixtures | `src/protocol/fixtures/`: every object carries `source: "fixture"`; synthetic addresses whose low bits match the listed permissions; eight hooks covering active, queued loosening, unbonding, registered, suspended with a frozen bond, changed code, retired, and revoked after three strikes. Unit tests check D-003 for every violation, every swap against the hallmark in force at its block, and vault totals against the events. Scenarios by `?fixture=`: `default`, `ens`, `empty`, `error`, `slow`, `no-review-resolver` (documented in `/docs/developers/local`) |
| Labels | A persistent fixture banner (in the sticky header on desktop, pinned to the bottom edge on phones); every panel says "Fixture data, not read from a chain." instead of a block number; the fixture network is described as "not a chain" |
| States | Unavailable (no adapter), loading (skeleton rows with a status sentence), empty, filtered-empty, error with retry, ENS unavailable, ENS with canonical check, no review resolver, unknown and malformed addresses, and per hook: suspended, frozen bond (settle date shown, settling stated as not available), unbonding, queued loosening, registered, changed code, retired, revoked |
| Unit tests | 46 of 46 (adds 24: formatting, filter and sort, hook state selection, event wording, read errors, fixture integrity, scenarios) |
| End to end | 136 of 136 across two builds: the six F4 sets on the default build, plus a check that every application screen shows the unavailable state and never requests fixtures; on the fixture build, six screens x 4 viewports x 2 themes (banner, read-at label, overflow, one `h1`, axe WCAG 2.2 AA, console errors), banner in view after scrolling on desktop and phone, hook filters and sorting, every hook state, unknown and malformed addresses, each scenario, activity filters and paging, current section marking |
| JavaScript | `report:js` (both builds): shared 170.8 KB; application pages 17.4 to 19.7 KB page-specific; site 3.9 to 4.4 KB; docs 6.9 KB; all within 30 KB. Two on-demand chunks (10.4 KB, including the fixture adapter) are listed separately; the hook detail route is dynamic and not prerendered |
| Visual inspection | Overview and hooks at 1440 and 390 px before the other screens, then all screens. Fixed: the application bar overflowed at 390 px (sections now take their own row on phones); hashes and labels wrapped mid-value; "1.0 ETH" style amounts; the fixture network was called a local chain; select labels included the selected option in their accessible name; at 320 px the focused skip link covered the wordmark (now in flow when focused), and the wordmark target is at least 24 px |

## F7 evidence (2026-12-06)

| Check | Result |
|---|---|
| Boundary | `console/src/protocol/boundary.ts` is version 2, identical to `sdk/src/types.ts` below its header (`tests/unit/boundary.test.ts`). The fixture adapter implements version 2: `stateHash` (the fixture allowance), `isPreviewCurrent`, asynchronous `decodeSwapReceipt` |
| Adapter | `src/protocol/sdk-adapter.ts`: `parseManifest` and `createAssayProtocol` from `@assay/sdk` (workspace dependency, no new external package), RPC endpoint from `src/config/networks.ts`. The manifest is inlined at build time by `next.config.ts` from `ASSAY_MANIFEST` (default `contracts/deployments/local.json`); a missing manifest fails `build:sdk`. No address is in the console source |
| Builds | `build`, `build:fixture` and `build:sdk` (new, `.next-sdk`, served by `start:sdk` on port 3102) each build the SDK first. Checked in the emitted client code: the SDK is only in the SDK build, the fixture adapter only in the fixture build. `report:js`: `/app/swap` 28.9 KB (default), 29.0 KB (fixture), 29.1 KB (SDK) page-specific, under the 30 KB budget; the SDK and wallet libraries load on demand |
| Swap path | Preview, approval, swap and receipt decoding are SDK calls. Before signing, `isPreviewCurrent` is checked; if the state changed, nothing is sent, the swap is simulated again and a notice says so (new machine event `preview-stale`). Receipts keep `logIndex` for the SDK's hallmark-in-force replay. After a decoded outcome every read is invalidated, so hooks, pools and activity show the new state |
| Errors | Wording for the version 2 kinds: `deployment` (read errors name the reason: wrong chain, no code, wiring, not configured, unsupported RPC), `token` (balance too low, transfer refused) and `invalid-request`. None is worded as a violation |
| Header | The application bar shows the configured deployment ("Anvil (isolated), chain 31337") in SDK builds; it said "No protocol data" before |
| Browser journey | `tests/e2e/sdk.spec.ts`, 6 of 6, Chromium, keyless test wallet (`tests/e2e/wallet.ts`, moved out of `swap.spec.ts`) forwarding to Anvil account 1. DevStack deployed on the Anvil at 8545 by the spec if absent, chain restored to its snapshot afterwards. See the journey below |
| Full suite | `pnpm e2e`: 163 of 163 (default, fixture and SDK builds; the SDK project runs after the fixture project because both use the Anvil at 8545). Then the SDK project alone again after adding the activity checks: 6 of 6 |
| Unit | `pnpm test`: 81 of 81 (boundary equality, `preview-stale` transitions, version 2 error wording, deployment read errors, fixture `isPreviewCurrent`) |

Browser journey verified against local Anvil with DevStack (`sdk.spec.ts`, screenshots in `console/test-results/sdk-*.png`):
1. `/app` and `/app/hooks` read the deployment from the chain: no fixture banner, "Anvil (isolated)", both hooks listed, "Read at block N".
2. Honest hook: `/app/swap`, connect the test wallet, pool "steady: DEMA / DEMB, 0.3%", pay 1 DEMA. Simulate: "would execute within the hallmark", baseline 0.996503 DEMB. Approve DEMA (exactly 1). Confirm, execute: "Executed within the hallmark", measurement from the receipt. On chain: 1 DEMA left the trader, 995506739890164752 DEMB arrived (the DEVSTACK.md figure); `steady` still active.
3. Violating hook: `bait`'s fee raised to 75 bp from another Anvil account (the fixture allows anyone). Pool "bait", pay 1 DEMA. Simulate: "would record a violation", 45 bp past the bound. Approve, confirm, execute: "Violation recorded", 1 of 3 strikes, 45 bp past the bound. On chain: the trader's DEMA and DEMB unchanged (the inner swap was undone), one `ViolationRecorded` with the trader as reporter and 1 strike, `statusOf(bait)` 3 (Suspended), `isBonded` false, bond frozen with the trader as reporter. The `bait` hook page shows Suspended, bond frozen, and the violation; the `steady` hook page shows its guarded swap; `/app/activity` shows both swaps (989029468809798315 measured against 993513733403898155, 45 bp past).
4. Refusal: the `bait` pool is listed "(cannot be guarded)", the reason is shown, Simulate is disabled and nothing can be sent; no violation is shown.
5. Stale preview: `steady`, 1 DEMA, simulated (no approval asked: the undone violating swap left its 1 DEMA allowance). Another trader swaps the same pool through the SDK outside the browser. Execute: nothing is sent (block number unchanged), the notice "The chain changed after the last simulation" appears with a new prediction (0.993525 DEMB); confirming again executes.
6. Transaction failure: a wallet that fails to send reports "The approval transaction failed", without protocol meaning.

## F6 evidence (2026-12-05)

| Check | Result |
|---|---|
| SDK status | Checked at the start of F6: no `sdk/` directory locally or on `origin/main` (`314d65f`); `docs/STATUS.md` lists M4.2 to M4.5 as NOT STARTED (Cursor). F6 is built only against `src/protocol/boundary.ts` (unchanged). No competing SDK, no ABI, no encoding or decoding of protocol calls in the console |
| Screen | `/app/swap`, six ruled stages: wallet (account, network, wallet name); pool, direction, exact input or output, amount, own limit, deadline, optional recipient and reporter, input-token balance; hook and hallmark; simulation; confirm and send (exact approval, explicit confirmation checkbox, then "Execute guarded swap"); status and outcome from the receipt. A scope panel lists what is checked and what is not supported. `?pool=` and `?hook=` preselect; supported pools on a hook page link here. Swap added to the application bar |
| Gates | No adapter or `sdk` mode: the unavailable state, no wallet, nothing to sign. Non-local chain or no RPC endpoint (`src/config/networks.ts`): "Swaps are not available on this network" (public networks stay disabled). No guardable pool: explicit empty state. Read errors and loading as in F5 |
| State machine | `src/features/swap/machine.ts`, pure: editing, simulating, simulation-failed, simulated (blocked, stale after 60 s, needs-approval, ready), approving (simulates again after inclusion), signing, pending, done, tx-error (approval or swap). Edits discard the simulation; edits and new simulations are ignored while a transaction is in flight; late simulation results are dropped. Form values live outside the machine and survive every error |
| Wording | `src/features/swap/wording.ts`: every `Refusal` (12) and `NonConformity` (5) and every outcome kind, per `DESIGN_SYSTEM.md` section 4. Predictions are always titled "Simulation: would ...", and the text says a simulation is not a result. Refused and non-conforming swaps are worded as warnings and never as violations; wallet and RPC failures are neutral. A predicted violation is stated before signing (no tokens move, violation recorded, hook suspended, reporter named), and the confirmation checkbox repeats it |
| Pre-checks | Before any simulation: unsupported pools (native ETH, static fee above the hallmark, hook not guardable) are refused with the reason and cannot be simulated; zero amount, malformed amounts, recipient and reporter, missing exact-output limit and deadline range are reported in the form. The console computes no bound, margin, guardability or outcome |
| Wallet | wagmi 3.7.11 and viem 2.58.3, exact pins, both at least two weeks old (published 2026-11-03 and 2026-11-20). Injected connector with EIP-6963 discovery; no WalletConnect and no third-party wallet SDKs (optional peers, not installed). One chain: the deployment's. Connecting from another chain asks the wallet to switch; a later chain change shows "Wrong network" and blocks simulation and sending. No key or recovery phrase is ever requested. The wallet libraries load only on "Connect a browser wallet" or when wagmi remembers a connection (`wallet.ts`, `WalletBridge.tsx`) |
| Fixture mode | Labeled throughout. `src/protocol/fixtures/previews.ts` holds prepared results for nine requests (computed offline; unit tests check D-003 and the hallmark in force); other amounts fail the simulation instead of inventing a result. Scenarios `recording-fails` and `call-only` added. The fixture network now has chain id 31337 so a wallet on local Anvil can connect; approvals and swaps are zero-value, no-data transactions to synthetic addresses on local Anvil, calling no contract; the outcome after inclusion is the prepared result, labeled "Fixture result, prepared in advance. Not measured on a chain." |
| Fixture isolation | `next.config.ts` always defines `NEXT_PUBLIC_ASSAY_DATA` ("none" when unset), so the fixture branch in `loadProtocol` is constant false outside fixture builds and the adapter is not emitted. Before this change the default build carried the fixture adapter as an unrequested on-demand chunk (also true in F5); a foundation test now fails if any fixture code is in `.next/static/chunks` |
| Unit tests | 77 of 77 (`tests/unit/swap.test.ts` adds 31: every machine transition, staleness, live-region sentences, wording for all refusals, non-conformities and outcomes, input parsing and formatting, fixture previews against D-003, fixture adapter swap methods) |
| End to end | 157 of 157 across both builds in one full run (adds 20 in `tests/e2e/swap.spec.ts` and the default-build checks for `/app/swap` and fixture-free chunks). The swap spec uses a keyless EIP-6963 test wallet that forwards to local Anvil (Playwright starts `anvil`, or reuses one on port 8545). It covers: disconnected (wallet code not loaded until asked), no wallet found, connection rejected, connect from another chain, wrong network after connecting, executed (approve, confirm, send, receipt, block), predicted violation announced before signing then recorded, rejected signature keeping the form, failed transaction, refused by own limit, refused by the meter cap, not measured, unsupported pool, simulation failure, measured not recorded, no baseline (call-only), preselect from a hook page with exact output, empty and error data, axe WCAG 2.2 AA in five states, no overflow at 390 and 320 px. After the last layout change (pool field on its own row, balance line) the fixture build and the swap spec were rerun: 20 of 20 |
| JavaScript | `report:js`, both builds: shared 170.8 KB; `/app/swap` 28.6 KB page-specific (199.4 KB total), within 30 KB; other application pages 18.6 to 20.9 KB. The wallet libraries are on-demand chunks, loaded only when the trader connects or a connection is remembered: 57.0 KB (wagmi and the injected connector) and 31.0 KB (viem hashing), plus smaller chunks; the default build has 6 on-demand chunks, 112.0 KB in all, and the F5 fixture chunk is no longer among them. A connected swap page therefore loads up to about 140 KB beyond the shared baseline (28.6 KB plus up to 112 KB). This is reported, not hidden; reducing it means a smaller wallet layer than wagmi, a decision for the maintainer |
| Visual inspection | 1440 px through a recorded violation, 390 and 320 px after a simulation. Fixed: the swap page was 129 KB page-specific with wagmi loaded eagerly (now on demand); the pool select truncated its label (now on its own row); duplicate pool labels (fee added); the generic injected connector appeared even with no wallet (now listed only when no wallet announces itself and `window.ethereum` exists) |

## SDK capabilities F6 needs (provided by M4.2 since 2026-12-05)

Each is a method of the boundary. The SDK in `sdk/` provides all of them, tested against the repository contracts on local Anvil (`docs/STATUS.md`, M4.2). The console does not use them until F7; until then the `sdk` mode still shows the unavailable state.

| Boundary method | What F6 needs from it | State |
|---|---|---|
| `getNetwork` | Chain id, name, router address from the deployment manifest (local Anvil: `contracts/deployments/local.json`) | Provided |
| `listHooks`, `listPools` | Registered hooks with `guardable` and the active hallmark; pools with currencies, fee and `supported` | Provided |
| `getTokenState` | Balance and allowance of the input token for the router | Provided |
| `previewSwap` | Simulation of `AssayRouter.swap` (`eth_simulateV1`, reading `GuardedSwapExecuted.baselineAmount` and violation events), plain `eth_call` fallback with `baselineAvailable: false`; `needsApproval` with the exact amount | Provided. Uses `eth_simulateV1` (approval and swap in one simulated block); no `eth_call` fallback, so `baselineAvailable` is always true. Anvil 1.9.0 supports it; the Sepolia RPC is unverified |
| `buildApproval` | ERC-20 `approve(router, amount)` | Provided |
| `buildSwap` | `GuardedSwap` encoding: pool key from the pool id, sign of `amountSpecified`, price limit, `limitAmount`, deadline, reporter | Provided |
| `decodeSwapReceipt` | Outcome from `GuardedSwapExecuted`, `ViolationRecorded` with `ViolationDetected`, `ViolationRecordingFailed`, or a reverted status | Provided |
| `decodeError` | Router, registry, vault and CurveMeter errors to `Refusal` and `NonConformity`; wallet rejection (EIP-1193 4001); RPC errors with `retryable` | Provided |

Boundary questions found in F6, answered in `SDK_BOUNDARY.md` section 6 (Q1 to Q4):
- `buildApproval(token, amount)` has no account and no spender. The console assumes the spender is the router and the sender is the connected account.
- `HookNotGuardable` is one router error, but `Refusal` splits it into `hook-not-active`, `code-hash-mismatch` and `not-bonded`. The SDK needs registry and vault reads to choose; if it cannot, the boundary needs a combined reason.
- `previewSwap` can report a failure either by resolving with `predicted.kind: "failed"` or by rejecting. The console handles both; the boundary should say which means what (proposal: resolve for protocol outcomes, reject for RPC failures).
- `previewSwap` gives no expiry. The console treats a preview as stale after 60 seconds by the client clock.

## Boundary gaps for M4.2

Answered in `SDK_BOUNDARY.md` section 6: no deployment is a `deployment` error from every method; event scans are complete or rejected (no partial result); reviews are not implemented (`listReviews` is a proposal only). The last two points below are unchanged.


- No signal for "no deployment on this network" (`ROUTES.md` lists it as a state). Proposal: `getNetwork()` resolves with a `deployed: false` network, or a typed error.
- No signal that `listEvents` returned a partial range (rate limit mid-scan). Proposal: return `{ events, complete, toBlock }`.
- No list of reviews: the reviews screen calls `getReviews` once per hook. Proposal: `listReviews()`.
- `canonical` failure is per name, but a broken parent routing affects every name; the console shows it per hook as given.
- Event timestamps are optional; the console shows blocks, and times only when present.

## Known issues and open points

- The stacked demo table below 640 px uses `display: block` on table rows. Chromium keeps table semantics; WebKit may not. Verify in F8 (WebKit run) and add explicit roles if needed.
- The architecture diagram scrolls horizontally below 700 px inside a focusable region, rather than shrinking text below a legible size. Wide documentation tables do the same on narrow screens.
- The docs sidebar does not scroll the current page into view; on long sections the current entry can be below the fold of the sidebar. Candidate for F8.
- Documentation reflects the contracts at this commit. When a contract, parameter or decision changes, update the matching docs page; the link test does not detect content drift.
- Without JavaScript, the collapsed menus stay closed below 960 px. Every destination is also linked from the footer.

- `Readout` and `AddressText` live in `src/features/ui.tsx` with the other application primitives (F5).
- The end-to-end suite needs both builds: `pnpm build && pnpm build:fixture` before `pnpm e2e`.

- The prototype renders found four fixes, applied in the tokens: faint grey is not used for text; control borders get a token; dark code blocks get a border; the network indicator is neutral.
- `eth_simulateV1`: supported by local Anvil 1.9.0 and used by the SDK (M4.2). Support on the Sepolia RPC is unverified; without it `previewSwap` rejects with `deployment`, `unsupported-rpc`.
- Fixture approvals take effect when built, before the wallet signs, because the fixture cannot see the chain; a rejected fixture approval still leaves the fixture allowance set until reload. The SDK path reads real allowances.
- The swap spec needs Foundry's `anvil` on the path (a repository requirement) and port 8545 free or held by a local Anvil.
- The swap screen shows the balance of the input token only; balances of the output token are not shown.
- The hero numbers are measured DevStack values, labeled as a local Anvil run. No invented example values remain on the site.

## Handoff

### 2026-12-06, Claude Code (F7 done for the swap and read paths)

- **Completed**: boundary version 2 in the console, the SDK adapter and `build:sdk`, the stale-preview check before signing, version 2 error wording, read invalidation after a swap, the deployment label in the application bar, `sdk.spec.ts` and the shared test wallet, docs (`developers/local`, `developers/sdk`, `reference/sdk`, `users/swap`, `users/discover`).
- **Demo**: the real end-to-end demonstration can be recorded on local Anvil: `anvil`, DevStack (DEVSTACK.md section 2), `pnpm --filter console build:sdk`, `pnpm --filter console start:sdk`, then `http://localhost:3102/app/swap` with a browser wallet on chain 31337 using Anvil account 1, 2 or 3. Steps in docs `developers/local`. Only on a local chain; nothing is deployed publicly.
- **Not done**: ENS names and canonical checks, reviews, settling a frozen bond from the hook page, operator screens (F9); a real browser wallet extension was not driven by the tests (the test wallet is an EIP-1193 stub); WebKit and Firefox runs are F8.
- **Next**: F8 validation, or F9 operator screens once the SDK has operator builders.

### 2026-12-05, Claude Code (M4.2 SDK, from the frontend side)

- **SDK**: `sdk/` implements boundary version 2, tested against the repository contracts on local Anvil. Details, commands and results in `docs/STATUS.md` (M4.2 handoff).
- **Boundary**: version 2 adds three error kinds, `SwapPreview.stateHash`, `isPreviewCurrent`, and changes `decodeSwapReceipt` to `(receipt with blockNumber, request) => Promise<SwapOutcome>`. `console/` was not changed; `boundary.ts` is still version 1.
- **Next**: F7. Move `boundary.ts` to version 2, update the fixture adapter to match (including `stateHash` and `isPreviewCurrent`), write `sdk-adapter.ts`, and check `isPreviewCurrent` before sending, keeping 60 seconds as the UX ceiling. `buildSwap` is synchronous and needs the pool key, which the SDK caches from `listPools` or `previewSwap`; call one of them first (the swap screen already previews before building).

### 2026-12-05, Claude Code (F6 done against fixtures)

- **Completed**: `/app/swap` and `src/features/swap/` (machine, wording, presentation helpers, outcome panel, form, lazily loaded wallet bridge), `src/config/networks.ts`, fixture previews and swap methods, two scenarios, build-time removal of the fixture adapter from non-fixture builds, Swap in the application bar and links from hook pages, docs `users/swap`, `users/wallet`, `developers/local`, unit and end-to-end tests.
- **Not production-ready**: the guarded swap cannot run against a chain until the SDK provides the capabilities listed above.
- **Remote**: `origin/main` was at `314d65f` (the last F5 commit) when F6 started; local `main` was 0 behind. Verify again before any push.
- **Next**: F7, SDK integration, blocked on M4.2 (Cursor). Raise the F5 boundary gaps and the F6 boundary questions with Cursor first. F8 and F9 can proceed meanwhile where they do not need the SDK.
- **Resume**: as for F5; the e2e suite now also starts `anvil`.

### 2026-12-05, Claude Code (F5 done)

- **Completed**: the read-only application against the fixture adapter: `src/protocol/fixtures/{data,index}.ts`, `src/protocol/index.ts` (`loadProtocol`), `src/features/` (data provider, errors, ui, overview, hooks list and detail, activity, reviews, fixture banner), five routes under `src/app/app`, `build:fixture` and `start:fixture`, two-build Playwright configuration, `tests/unit/app.test.ts`, `tests/e2e/app.spec.ts`.
- **Remote**: `origin/main` was at `c353e1b` (the last F4 commit) when F5 started; local `main` was 0 behind. Verify again before any push.
- **Next**: F6, the guarded swap workflow (wagmi, simulation, outcome panels), with the fixture adapter extended for previews only if the SDK is not ready. Raise the boundary gaps above with Cursor before F7.
- **Resume**: read this file; from `console/`: `pnpm typecheck`, `pnpm test`, `pnpm build`, `pnpm build:fixture`, `pnpm report:js`, then the e2e command in the F1 evidence. Fixture screens: `NEXT_PUBLIC_ASSAY_DATA=fixture pnpm dev`, then `/app`.

### 2026-12-05, Claude Code (F3 and F4 done)

- **Completed**: F3 accepted with the replacement JavaScript budget; `scripts/js-report.mjs` (`pnpm report:js`). F4: 64 MDX pages; `src/docs/content.ts` (parser), `src/docs/search.ts`, the search index route, `DocsSearch`, `DocsPager`, `Source`, the docs header with search; scrollable MDX tables; `tests/unit/docs.test.ts`; extended e2e spec.
- **Remote**: `origin/main` was at `b2cee88` (the last F3 commit) when F4 started, an ancestor of local `main`. Verify again before any push.
- **Next**: F5, application read paths with the fixture adapter (`IMPLEMENTATION_PLAN.md`).
- **Resume**: `git log --oneline -80`; read this file; from `console/`: `pnpm typecheck`, `pnpm test`, `pnpm build`, `pnpm report:js`, then the e2e command in the F1 evidence.

### 2026-12-05, Claude Code (F2 done, F3 in progress)

- **Completed**:
  - F2: `contracts/script/DevStack.s.sol`, `contracts/test/integration/DevStack.t.sol`, `docs/frontend/DEVSTACK.md`; `.gitignore` covers `deployments/local.json`.
  - F3: four site routes, `ArchitectureDiagram`, `Collapsible`, `SiteNavLinks`, `Digits`, the truncating formatter, measured demo data, and the extended e2e spec.
- **Open in F3**: the JavaScript budget decision (above).
- **Next**: F4, documentation content and search (`IMPLEMENTATION_PLAN.md`). F4 can include a DevStack page in the docs, so the landing page can link to it instead of naming the repository path.
- **Resume**: `git log --oneline -60`; read this file; from `console/`: `pnpm build`, then the e2e command in the F1 evidence. For a local chain, see `DEVSTACK.md`.

### 2026-12-05, Claude Code (approval, plan, F1)

- **Completed**: `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md`; Stage 2 documents revised for `console/` and the boundary; F1 complete (evidence above), committed one file per commit, not pushed.
- **Next**: F2, `contracts/script/DevStack.s.sol` and `docs/frontend/DEVSTACK.md`, as specified in `IMPLEMENTATION_PLAN.md`. F3 (public site) can proceed in parallel on example values.
- **Resume**: `git log --oneline -40`; read this file; `pnpm install` at the root; `pnpm --filter console dev` (port 3100).
