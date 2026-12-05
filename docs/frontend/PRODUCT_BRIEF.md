# Assay frontend: product brief

Status: Stage 1 deliverable, 2026-12-05. Sources are cited as repository paths. Where this brief and `docs/DECISIONS.md`, `docs/IMPLEMENTATION_PLAN.md` or the contracts disagree, those win and this file is wrong.

## 1. What the product has to communicate

Assay measures what a Uniswap v4 hook actually does to a trade and compares it with what the hook's operator declared (`AGENTS.md` section 2). Everything in the frontend serves one of three jobs:

1. **Explain** that mechanism and its boundaries precisely (public site).
2. **Let people use it**: inspect hooks, execute guarded swaps, read the outcome, follow the history (application).
3. **Let people build on it and operate under it** (documentation).

The single idea every page must carry: a hook's declaration is checked against an exact, independently computed baseline on every guarded swap, and a swap that breaks the declaration does not settle.

## 2. Verified protocol facts the product relies on

| Fact | Source |
|---|---|
| The baseline is the PoolManager's own concentrated-liquidity computation, evaluated on pool state at the start of the measured hop with `lpFee = hallmark.maxLpFeePips`. G1 compared 217,988 swaps with 0 mismatches. | D-002, `contracts/src/meter/CurveMeter.sol` |
| Envelope: exact input requires `actualOut >= floor(baselineOut * (10000 - maxExtraBps) / 10000)`; exact output requires `actualIn <= ceil(baselineIn * (10000 + maxExtraBps) / 10000)`. `maxExtraBps` is per direction. | D-003 |
| A hallmark is `{maxLpFeePips, maxExtraBps0to1, maxExtraBps1to0, version}`. Tightening applies at once; loosening waits `HALLMARK_TIMELOCK` (2 days). | `IAssayRegistry.Hallmark`, D-016 |
| Only single-hop swaps through `AssayRouter`, between two ERC-20 tokens, are guarded. Native ETH pairs, fee-on-transfer and rebasing tokens, multi-hop routes, and every other router are outside the guarantee. | D-001 |
| Hooks with permission bit 3 (`beforeSwapReturnDelta`, custom curves), bit 1 or bit 0 cannot be registered. | D-023, `UnsupportedHookPermissions` |
| A violation is recorded only after a clean, complete measurement: hook Active, code hash matches, bonded, pool fee dynamic or static at most `maxLpFeePips`, baseline full fill within caps, real swap full fill, envelope breached. Everything else is non-conforming and records nothing. | D-011, D-020, `NonConformity` enum |
| On a violation the inner swap is undone, no tokens move, the hook becomes Suspended, its strikes increase, and its whole bond is frozen. After `BOUNTY_DELAY` (1 day) anyone can settle: 20% to the reporter, 80% burned (locked in the vault). The third strike revokes the hook permanently. | `AssayRouter.swap`, `AssayRegistry.recordViolation`, `BondVault`, D-012 |
| The bond is native ETH, at least `MIN_BOND` (0.05 ETH on testnets). It is a deterrent and bounty source, not insurance. Guarded traders are never harmed by a measured violation because the swap is reverted. | D-012, D-017 |
| Each hook gets an ENSv2 name `<label>.<parent>.eth`. Its `assay.*` records (status, hallmark, bond, guardable, code hash, strikes) are computed from registry and vault state at read time; nobody can write them. Labels are first come, first served: a label is not proof of affiliation. | D-006, D-007, D-019, D-024 |
| Reviews are text records `assay.review.<reviewerId>` on the shared review resolver. They are informational. No protocol logic reads them. | Plan 5.6, `docs/reviews/M3-independent-review.md` IR-01 |
| Meter caps: `MAX_STEPS` 256, `MAX_CROSSINGS` 64. A swap beyond them is refused, not slashed. | D-018 |

## 3. What is not true, and must never be implied

- A hallmark is a declaration, not proof of behavior. Proof comes only from guarded execution.
- A bond is not insurance and does not compensate anyone.
- An ENS name is not an audit, and a label is not proof of who operates a hook.
- A successful guarded swap says nothing about the hook's behavior toward other routers.
- A revert is not a violation. Non-conforming outcomes (caps, partial fill, hook revert, out of gas, pool fee above hallmark) record nothing.
- A review record is an attestation by one reviewer, not a certification.
- No external audit has been done. The reviews in `docs/reviews/` are internal and by instances of the same model family.
- Nothing is deployed on any public network yet (`docs/STATUS.md`, M4.4 not started). There are no users, no volume and no integrations to show.

## 4. Users and their jobs

| Role | Who | Jobs in the product |
|---|---|---|
| Trader | A person or agent swapping through a hooked pool | Check a hook's declaration and status; execute a guarded swap; understand the outcome, including why a swap was refused. |
| Hook operator | Deployer of a v4 hook who wants assurance | Learn whether the hook qualifies; register a label and hallmark; bond; activate; change the hallmark; monitor status; reinstate, unbond, retire. |
| Reporter | Anyone whose guarded swap records a violation (canary agents, traders) | See that a violation was recorded and that they are the bounty recipient; settle the frozen bond after the delay; claim the bounty. |
| Integrator | Wallet, aggregator, agent or protocol developer | Read hook records through ENS; run the canonical check; build and decode guarded swaps; handle every outcome and error. |
| Reviewer | An onboarded reviewer with a `assay.review.<id>` key | Publish an informational review on a hook name. (Writing happens through the ENS resolver; the app shows reviews and explains them.) |
| Evaluator | Judges, security researchers, ecosystem partners | Understand the mechanism, its evidence and its limits quickly, and verify claims against source. |

## 5. Core journeys

1. **Understand Assay** (evaluator, trader): landing hero, problem, mechanism, boundaries, demonstration, then documentation.
2. **Inspect a hook** (trader, integrator): hook list, hook detail: name and canonical check, operator, declared hallmark (active and pending with ETA), bond state, status and strikes, history of guarded swaps and violations, reviews.
3. **Guarded swap** (trader): choose a registered pool and direction, choose exact input or exact output, enter an amount and limit, see the active hallmark and the bound it implies, simulate, approve, sign, read the result: executed (amounts, baseline, bound, margin), violation recorded (declared, measured, bound, swap undone, hook suspended, bounty recipient), non-conforming (which check failed, nothing recorded), or refused before the swap (hook not guardable, deadline, limit).
4. **Operate a hook** (operator): eligibility check of the hook address bits, register, bond, activate, propose a hallmark (with the tighten/loosen rule shown before signing), monitor, unbond, reinstate, retire.
5. **Collect a bounty** (reporter): settle after `BOUNTY_DELAY`, then claim or claim to another address.
6. **Integrate** (developer): documentation, reference, examples.

## 6. Scope of this frontend

- Three experiences with one identity: public site, application, documentation (`ROUTES.md`).
- Local development against Anvil first. A public network appears in the product only after it is deployed and recorded in `docs/DEPLOYMENTS.md`.
- No fabricated data. Every number in the application comes from chain state or logs. Examples on the public site and in documentation are labeled as examples and use the real formulas.

## 7. Dependencies and gaps that shape the product

| Gap | Effect on the frontend | Plan |
|---|---|---|
| No SDK yet (M4.2 not started) | ABIs, addresses, typed reads, swap building and outcome decoding must come from somewhere | Build the minimal integration layer in `sdk/` following plan 5.7 (decision needed, see `FEATURE_MATRIX.md` section 4). |
| The registry cannot enumerate hooks | The hook list needs `HookRegistered` logs | Read logs from the deployment block once, cache them, refresh on demand. The indexer (M4.5) can replace this later. |
| No on-chain quote view (`CurveMeter` is an internal library) | A pre-trade baseline cannot be read directly | Simulate `AssayRouter.swap` with `eth_simulateV1` and read `GuardedSwapExecuted.baselineAmount` from the simulated logs; fall back to a plain `eth_call` (amounts and outcome only). The TypeScript meter port (M4.3) is the long-term answer. |
| No deployment on any network | No live data to show | Local Anvil stack with real contracts and the repository's test fixtures (an honest fee hook and a bait hook) as demonstration hooks. |
| ENS exists only on Sepolia | A purely local chain has no Universal Resolver | Two local modes: a Sepolia fork (real ENSv2, full fidelity) and an isolated chain (names shown from registry labels, clearly marked as not ENS-resolved). |
| Review resolver exists only after deployment, with no reviewers in the planned configuration | The reviews screen has nothing to show at first | Honest empty state that explains what a review is and how reviewers are onboarded. |
