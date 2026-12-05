# Assay frontend: feature matrix

Status: Stage 1 deliverable, 2026-12-05. Verified against `contracts/src` at `35664a1` and `docs/STATUS.md`.

## 1. Status categories

| Category | Meaning |
|---|---|
| **Available** | Implemented in the contracts, tested, and usable by the frontend through a contract call or event (on local Anvil; no public network yet). |
| **Contract only** | Implemented in the contracts but with no SDK support. The frontend needs the integration layer to use it. Today every protocol feature is in this state, because `sdk/` does not exist (M4.2 NOT STARTED). |
| **Planned** | Specified in `docs/IMPLEMENTATION_PLAN.md`, not implemented. Shown only as "planned" or not at all. |
| **Unsupported** | Out of scope for v1 by decision. Shown only as a limitation. |

"Contract only" applies to every row marked Available below until the integration layer exists; the column "Frontend source" names what the layer must call.

## 2. Protocol capabilities

### Hook identity and registry (`AssayRegistry`)

| Feature | State | Frontend source | Notes |
|---|---|---|---|
| List registered hooks | Available (logs only) | `HookRegistered(hook, label, operator, codeHash)` | No enumeration function. Read logs from the deployment block. |
| Hook record | Available | `record(hook)` returns `HookRecord` | label, operator, codeHash, status, strikes, suspendedAt, recordsResolver, active and pending hallmark, eta |
| Guard precondition | Available | `guardView(hook)` returns status, active hallmark, codeMatches, bonded | Same check the router makes. The app's "guardable" indicator must use this, not status alone. |
| Active and pending hallmark | Available | `activeHallmark`, `pendingHallmark` | `activeHallmark` returns the pending value once its ETA has passed (D-016). |
| Label lookup | Available | `hookOfLabel(keccak256(label))` | |
| Hook permission eligibility | Available | `REJECTED_HOOK_FLAGS` (`0xB`) against the address bits | Can be checked client-side before `register`. |
| Register, activate, propose hallmark, set records resolver, reinstate, retire | Available | operator transactions | Operator must be a namer of the hook (D-010): `isNamer(account, hook)`. |
| Status history | Available (logs) | `HookActivated`, `HallmarkActivated`, `HallmarkQueued`, `ViolationRecorded`, `HookReinstated`, `HookRetired`, `HookRevoked`, `RecordsResolverSet` | |
| Parameters | Available | `HALLMARK_TIMELOCK`, `REINSTATE_DELAY`, `MAX_STRIKES` (public constants) | |

### Bonds (`BondVault`)

| Feature | State | Frontend source | Notes |
|---|---|---|---|
| Bond state | Available | `bondOf(hook)` returns amount, unbondingAt, frozenAt, reporter; `isBonded(hook)` | Native ETH. |
| Bond, begin and cancel unbonding, withdraw | Available | operator transactions | `withdraw` after `UNBOND_DELAY` (3 days). |
| Settle a frozen bond | Available | `settle(hook)`, anyone, after `frozenAt + BOUNTY_DELAY` | 20% to the reporter, 80% burned. |
| Claim bounty | Available | `claimable(account)`, `claim()`, `claimTo(to)` | |
| Totals | Available | `totalBonded`, `totalClaimable`, `burned` | Real protocol-wide figures; show only when non-zero data exists. |
| Bond events | Available (logs) | `Bonded`, `UnbondStarted`, `UnbondCancelled`, `Withdrawn`, `Frozen`, `Settled`, `Claimed` | |

### Guarded execution (`AssayRouter`)

| Feature | State | Frontend source | Notes |
|---|---|---|---|
| Guarded single-hop swap, exact input and exact output | Available | `swap(GuardedSwap)` | Trader approves the router for the input token (no Permit2; M2.8 optional, not built). |
| Outcome | Available | return `(Outcome, amountIn, amountOut, inputRefund)`; events | `Executed` or `ViolationRecorded`. |
| Baseline of an executed swap | Available (logs) | `GuardedSwapExecuted.baselineAmount` | The bound is derived from the hallmark with the D-003 formula. |
| Violation evidence | Available (logs) | `ViolationDetected(poolId, hook, reporter, evidenceHash, evidence)` | Full `ViolationEvidence`: declared limits, baseline, actual, bound, hook data hash, meter version. |
| Recording failure | Available (logs) | `ViolationRecordingFailed(hook, evidenceHash)` | Violation measured but not recorded; still no tokens moved. Must be shown distinctly. |
| Refusal reasons | Available | errors `HookNotGuardable(GuardFailure)`, `NonConforming(NonConformity)`, `LimitNotMet`, `DeadlineExpired`, `ZeroAmount`, `UnsupportedCurrency`, `InvalidRecipient`, CurveMeter errors | Decode every one to a precise message. None of them is a violation. |
| Pre-trade preview | Contract only, via simulation | `eth_simulateV1` of approve plus `swap`, reading the simulated `GuardedSwapExecuted` | No quote view exists. Availability of `eth_simulateV1` must be verified per network; fallback is `eth_call` (outcome and amounts, no baseline). |
| Off-chain baseline quote | Planned | SDK quote port (M4.3) | Not started. |
| Meter caps | Available | `maxSteps()`, `maxCrossings()` (256, 64) | |
| Bounty recipient | Available | `GuardedSwap.reporter` (zero means caller) | The UI must explain that a violating swap names the caller (or the chosen address) as reporter. |

### ENS (`AssayResolver`, ENSv2)

| Feature | State | Frontend source | Notes |
|---|---|---|---|
| Computed records | Available on networks with ENSv2 | `resolve(name, data)`; keys `assay.status`, `assay.hallmark`, `assay.pending`, `assay.hook`, `assay.operator`, `assay.codehash`, `assay.strikes`, `assay.bond`, `assay.guardable`, `assay.revocation` | Through the Universal Resolver on Sepolia, or by calling the resolver directly. |
| Canonical check | Available on networks with ENSv2 | `canonicalHook(name)` returns hook and status | Show next to every name (plan 2.6). |
| Operator-provided records | Available | non-`assay.` keys forwarded to the hook's records resolver | Content is not validated by Assay; label it as operator-provided. |
| Reverse names | Unsupported in v1 UI | optional, display only (D-013) | Not needed. |

### Reviews

| Feature | State | Frontend source | Notes |
|---|---|---|---|
| Read a review | Available after deployment | `text(node, "assay.review.<id>")` through `AssayResolver` | Forwarded only from a record on the hook's own name. |
| List reviewers | Contract only | review resolver role events, or the deployment configuration (`REVIEWERS`, `REVIEWER_IDS`) | The planned Sepolia configuration has no reviewers. |
| Write a review | Available to onboarded reviewers, outside Assay contracts | ENS `PermissionedResolver.setText` | The app does not need to write reviews in v1. |
| Ratings, scores, certifications | Unsupported | none | Must never be shown. |

### Off-chain components

| Feature | State | Notes |
|---|---|---|
| SDK (`sdk/`): addresses, canonical check, registry reads, router build, simulate and decode | Planned (M4.2) | Needed by the frontend. |
| SDK quote port | Planned (M4.3) | |
| Indexer (`indexer/`) | Planned (M4.5) | The frontend reads logs directly until it exists. |
| Agents (routing, canary, reviewer), MCP server | Planned (M5.1 to M5.4) | Mention only as planned. |
| Sepolia deployment | Planned (M4.4, needs approval) | No addresses exist. |
| Local development stack (Anvil, demonstration hooks and pools) | Planned (frontend milestone) | No script exists. `test/integration/Lifecycle.t.sol` shows the full local wiring. |

## 3. Unsupported in v1 (show as limitations only)

Multi-hop routes; native ETH pairs; fee-on-transfer, rebasing and other non-standard tokens; custom-curve hooks (`beforeSwapReturnDelta`) and liquidity-return-delta hooks; proxy or upgradeable hooks (the code hash pin makes an upgraded hook unguardable; proxy detection is open, Q-003); swaps beyond the meter caps; hookless pools; protection of any execution path other than `AssayRouter`; partial fills; Permit2.

## 4. Decisions needed from the maintainer

Resolved 2026-12-05 (see `STATUS.md`): FD-1, the SDK stays with Cursor and the console uses `SDK_BOUNDARY.md`; FD-2, the folder is `console/`; FD-3 and FD-4 approved as recommended. The recommendations below are kept as the record of what was proposed.

| ID | Question | Recommendation |
|---|---|---|
| FD-1 | Where the integration layer lives. M4.2 (`sdk/`) is assigned to Cursor and not started. | Reassign the parts of M4.2 the frontend needs to Claude Code and build them in `sdk/` per plan 5.7, so nothing is duplicated later. |
| FD-2 | Top-level folder for the frontend. `AGENTS.md` section 5 allows `console/` (M5.5). The frontend now includes a public site and documentation, not only a console. | Use one application in `web/` with a decision entry (D-026), or keep the name `console/` to avoid a decision. Recommendation: `web/`. |
| FD-3 | A local development stack script (Anvil deployment of PoolManager, Assay, demonstration hooks and pools). It touches `contracts/script/` but no contract code. | Approve it as a frontend milestone. |
| FD-4 | Operator screens (register, bond, activate, hallmark changes, unbond, reinstate, retire) are real functions but not in the suggested route list. | Include them as `/app/operate` in a later milestone, after the trader journeys. |
