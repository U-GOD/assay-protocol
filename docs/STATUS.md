# Assay status

This file is the only place where task state is tracked. Task definitions, owners and acceptance criteria are in `docs/IMPLEMENTATION_PLAN.md` section 9. Status meanings are in `AGENTS.md` section 13. Update a row and commit this file on its own whenever a task changes state.

Last updated: 2026-12-05 by Claude Code.

## Task board

| ID | Task | Owner | Status | Since | Evidence or note |
|---|---|---|---|---|---|
| G1 | CurveMeter feasibility | Claude Code | COMPLETE | 2026-12-03 | `docs/feasibility/G1-curvemeter.md` (pass with restrictions) |
| G3 | ENSv2 feasibility | Claude Code | COMPLETE | 2026-12-03 | `docs/feasibility/G3-ensv2.md` (pass with restrictions, fork only) |
| M0.1 | Repository documentation | Claude Code | COMPLETE | 2026-12-04 | AGENTS, CLAUDE, README, plan, decisions, deployments, feasibility records |
| M0.2 | Foundry scaffold | Claude Code | COMPLETE | 2026-12-04 | `forge build` passes; v4-core submodule at `bea7f6d`, nested pins match `docs/DEPLOYMENTS.md` |
| M0.3 | CI workflow | Cursor | NOT STARTED | | ready (depends on M0.2) |
| M0.4 | Deployment checker script | Cursor | NOT STARTED | | ready (depends on M0.2) |
| M1.1 | CurveMeter | Claude Code | REVIEWED | 2026-12-05 | `contracts/src/meter/CurveMeter.sol`; covered by the M2.6 review, accepted 2026-12-05 |
| M1.2 | CurveMeter differential and bounds suites | Claude Code | REVIEWED | 2026-12-05 | see "Test results" below; covered by the M2.6 review, accepted 2026-12-05 |
| M1.3 | Meter coverage extension | Cursor | NOT STARTED | | waits for M1.2 REVIEWED |
| M2.1 | AssayRegistry | Claude Code | REVIEWED | 2026-12-05 | 50 tests; covered by the M2.6 review, accepted 2026-12-05 |
| M2.2 | BondVault | Claude Code | REVIEWED | 2026-12-05 | 31 unit tests, 5 invariants (256 x 50 and deep 1,000 x 100); covered by the M2.6 review, accepted 2026-12-05 |
| M2.3a | Adversarial hook fixtures | Claude Code (reassigned from Cursor) | REVIEWED | 2026-12-05 | `contracts/test/fixtures/`; exercised by the G2 suite; covered by the M2.6 review, accepted 2026-12-05 |
| M2.3 | AssayRouter and G2 gate | Claude Code | REVIEWED | 2026-12-05 | G2 passed against `MockBondVault`; real vault in M2.5; DS-4 can start; covered by the M2.6 review, accepted 2026-12-05 |
| M2.4 | Gas, caps, deployed PoolManager equivalence | Claude Code | REVIEWED | 2026-12-05 | `docs/feasibility/G4-gas-and-caps.md`: 0 mismatches in 10,000 cases on the deployed bytecode; worst case 1.95M meter, 4.67M guarded; D-018 final; covered by the M2.6 review, accepted 2026-12-05 |
| M2.5 | Core integration tests | Claude Code | REVIEWED | 2026-12-05 | `test/integration/Lifecycle.t.sol`, 11 tests on the deployed PoolManager bytecode; live ENSv2 resolution not included (M3.3); covered by the M2.6 review, accepted 2026-12-05 |
| M2.6 | Phase 2 security review | Claude Code | REVIEWED | 2026-12-05 | Accepted on the maintainer's instruction (`docs/reviews/M2.6-remediation-review.md` 12.8): no unresolved blocker; residual T-01, N-02, N-03 by design; evidence gaps P-01 (historical) and same-agent review; no external audit |
| M3.1 | AssayResolver | Claude Code | REVIEWED | 2026-12-05 | 41 unit tests plus 14 review tests; internal review (R-01, R-02) and independent review `docs/reviews/M3-independent-review.md` (IR-02 to IR-05 fixed, fixes re-reviewed; IR-01 is Q-006); reviewer is a separate instance of the same model; no external audit |
| M3.2 | Review resolver setup | Claude Code (reassigned from Cursor on 2026-12-05; Cursor had not started, so Cursor must not start it) | TESTED | 2026-12-05 | `contracts/script/SetupReviewResolver.s.sol` (now composable steps, admin hand-off), `ReviewResolverForkTest` 6 tests; covered by the independent review (IR-01); not deployed; Q-006 open |
| M3.3 | ENS fork suite | Claude Code (reassigned from Cursor by the M3 brief) | REVIEWED | 2026-12-05 | `AssayEnsForkTest` 16 tests at block 12275583 (IR-05 reproduced on live ENS); independent review as M3.1; pinned block 12265490 needs an archive endpoint (not run) |
| M3.4 | Parent name renewal (Q-002) | Claude Code | COMPLETE | 2026-12-05 | D-025: permissionless renewal through the live registrar, long registration, monitoring; no registry change; fork tests for renewal, grace recovery and re-registration |
| M4.1 | Deployment scripts | Claude Code (reassigned from Cursor by the maintainer's 2026-12-05 brief; Cursor must not start it) | REVIEWED | 2026-12-05 | `contracts/script/Deploy.s.sol`; `DeployConfigTest` 1 and `DeployForkTest` 8 tests; independent review `docs/reviews/M4.1-deployment-review.md` (fresh agent instance, same model; no external audit): no Critical or High; DR-01 (Medium), DR-02 and DR-03 fixed in the operator procedure in `docs/DEPLOYMENTS.md`; DR-04 to DR-07 (Low) and DR-10 open for later code changes; nothing deployed |
| M4.2 | SDK core (`sdk/`), implementing `docs/frontend/SDK_BOUNDARY.md` | Claude Code (reassigned from Cursor by the maintainer, 2026-12-05) | TESTED (boundary scope; not COMPLETE) | 2026-12-05 | Boundary version 2 implemented; 56 unit and 45 integration tests pass against the repository contracts on isolated local Anvil (DevStack). Not done: `canonical.ts` (ENS), reviews, operator builders, a Sepolia-fork run, independent review. See the handoff entry |
| M4.3 to M4.5 | SDK quote port, live deployment, indexer | Cursor | NOT STARTED | | M4.4 blocked on B3 and B9 |
| M5.1 to M5.6 | Agents, MCP, console, submission | Cursor, DeepSeek | NOT STARTED | | |
| FE | Frontend: public site, application, documentation (maintainer brief 2026-12-05; supersedes the M5.5 console scope) | Claude Code | IN PROGRESS | 2026-12-05 | Decisions approved 2026-12-05 (`console/`; SDK consumed through `docs/frontend/SDK_BOUNDARY.md`). F1 to F7 done (foundation, local DevStack, public site, documentation, read-only application, guarded swap, and SDK integration verified in the browser on local Anvil); next F8. Tracked in `docs/frontend/STATUS.md` |
| DS-1 | Specification consistency check | DeepSeek | NOT STARTED | | ready |
| DS-2 | Glossary | DeepSeek | NOT STARTED | | ready |
| DS-3 | Reproduction guide | DeepSeek | NOT STARTED | | ready |
| DS-4 | Router specification review | DeepSeek | NOT STARTED | | ready (M2.3 implemented) |
| DS-5 | Integration examples | DeepSeek | NOT STARTED | | ready (M3.1 REVIEWED 2026-12-05) |
| DS-6 | Uniswap feedback draft | DeepSeek | NOT STARTED | | waits for M2.6 |

## Blockers

| ID | Blocker | Affects | Decision needed from |
|---|---|---|---|
| B1 | Resolved 2026-12-04: G2 passed locally, and its non-slashable cases pass again with the real `BondVault` on the deployed PoolManager bytecode (M2.5) | | |
| B2 | Resolved 2026-12-04: G4 passed, D-018 final (256 steps, 64 crossings). Live-fork campaign limited by the public RPC (see G4 record section 1); full campaign run on the hash-verified deployed bytecode | | |
| B3 | Live Sepolia deployment requires approval | M4.4, M5.x | maintainer |
| B4 | Resolved 2026-12-05 by D-025 (renewal path); the initial registration duration is set by the maintainer at M4.4 | | |
| B6 | Resolved 2026-12-05: M2.6 accepted (review 12.8) | | |
| B7 | Resolved 2026-12-05: independent review `docs/reviews/M3-independent-review.md`, fixes re-reviewed after implementation | | |
| B8 | Resolved 2026-12-05: `PARENT_LABEL` `assay` (available at preflight), `PARENT_DURATION` 315,360,000 s (10 years), `REVIEW_ADMIN` `0x2deC9a68C72F6157D367E84f9bA414F2ab80AF7D`, a separate wallet from the deployer `0x277DcB2e1130711029ba35d7bdf414328d5105EC` | | |
| B9 | M4.4 operator checks: (1) confirm the keystore account's address equals `DEPLOYER` (`cast wallet address --account <name>`, needs the password); (2) confirm control of the `REVIEW_ADMIN` wallet, for example by signing a message (DR-06); (3) a Sepolia RPC endpoint that does not rate-limit, because Infura returned HTTP 429 repeatedly on 2026-12-05 and a failure mid-broadcast is a DR-02 case; (4) at verification, read `isOnlyAssignee` by hand (DR-05) | M4.4 | maintainer |
| B5 | BUSL-1.1 constraint on CurveMeter for any mainnet use (Q-001) | mainnet only | maintainer |

## Open questions

| ID | Question | Owner | State |
|---|---|---|---|
| Q-001 | Mainnet path for the BUSL-1.1 meter before 2027-06-15: clean-room rewrite or licensor confirmation (D-004) | maintainer | open; testnet-only until resolved |
| Q-002 | How is a contract-held `.eth` name renewed on the live ENSv2 deployment, and does `AssayRegistry` need a renewal entry point? | Claude Code (M3.4) | resolved: D-025 (`ETHRegistrar.renew` is permissionless; no entry point needed) |
| Q-003 | Can proxy or `DELEGATECALL` hooks be detected at registration beyond the code-hash pin? | Claude Code | open; proxies documented as unsupported |
| Q-004 | Values of `MAX_STEPS` and `MAX_CROSSINGS` | Claude Code (M2.4) | resolved: 256 and 64 (D-018 final) |
| Q-005 | Is the parent label `assay` available on Sepolia ENSv2 at deployment time? Fallback label to be chosen by the maintainer | maintainer | resolved: `assay` chosen; available at the 2026-12-05 preflight (recheck at phase 1) |
| Q-006 | Review resolver admin: keep, move to another account (for example a multisig), or renounce after onboarding reviewers. While held, the admin can write any reviewer's key (IR-01). `REVIEW_ADMIN` in `Deploy.s.sol` | maintainer (M3.2) | resolved 2026-12-05: kept by a separate maintainer wallet `0x2deC…AF7D`; renouncing later remains possible |
| Q-007 | Confirm D-006 (minimal `IRegistry` subregistry, hook names not tokens) as final | maintainer | provisionally accepted |
| Q-008 | Native ETH pairs in a later version | Claude Code | deferred (v1 unsupported) |
| Q-009 | Burn mechanism: lock in the vault (draft, implemented) or transfer to a burn address | maintainer | open; M2.6 found no security reason to change the locked counter |
| Q-010 | Meter fault proof that voids bounties of a faulty meter version (M2.7, optional) | Claude Code | deferred |
| Q-011 | Label squatting | maintainer | decided 2026-12-04: first come, first served, no reservation; labels are not proof of affiliation (D-019) |
| Q-013 | Router lint: Solmate `SafeTransferLib` does not check that a token has code | Claude Code (M2.6) | closed 2026-12-04: not exploitable, demonstrated (`test_Q013_*`) |
| Q-014 | Live-fork campaign against an archive RPC (the public endpoint serves only recent state). Not needed for G4, whose campaign ran on the hash-verified deployed bytecode | maintainer | optional |
| Q-012 | A hook can behave honestly toward the router and differently on other paths, or depend on `tx.origin`/gas. Accepted v1 limitation (README section 11); revisit if a canary strategy can detect it | Claude Code | open |

## Test results

Recorded results. Commands run from `contracts/`.

| Date | Command | Result |
|---|---|---|
| 2026-12-06 | from `console/`: `pnpm typecheck`, `pnpm test`, `pnpm build`, `pnpm build:fixture`, `pnpm build:sdk`, `pnpm e2e` | typecheck passes; unit 81 of 81; three builds pass; e2e 163 of 163 (6.5 min), including `sdk.spec.ts` against local Anvil with DevStack (honest swap executes, violation recorded with hook suspended and bond frozen, refusal, stale preview, failed transaction); SDK project rerun alone after adding activity checks: 6 of 6. SDK integration suite not rerun (no SDK code change; one comment line in `sdk/src/types.ts`) |
| 2026-12-05 | from `sdk/`: `pnpm typecheck`, `pnpm build` | both pass (TypeScript 6.0.3, strict) |
| 2026-12-05 | from `sdk/`: `pnpm test` (unit, no network) | 56 of 56, 5 files |
| 2026-12-05 | from `sdk/`: `pnpm test:integration` (starts `anvil` 1.9.0 on 127.0.0.1:8555, deploys `DevStack.s.sol` with `--unlocked`, reverts to a snapshot after each test) | 45 of 45, 5 files, 206.7 s; includes ABIs checked against `forge inspect` for AssayRouter, AssayRegistry and BondVault. Anvil stopped afterwards (port 8555 free) |
| 2026-12-04 | `forge build` | success (solc 0.8.26, via_ir) |
| 2026-12-05 | `.env.example` and deployment configuration checks | `DeployConfigTest` 1 of 1 offline (placeholders, malformed and oversized values rejected); `DeployForkTest` 8 of 8 at block 12275897; CLI: missing `DEPLOYER` fails before simulation, the unedited template fails on `DEPLOYER`, a filled copy passes `preflight()` (writes nothing), a taken label and a 1-day duration are rejected; forge does not load the repository-root `.env` from `contracts/` (it must be sourced) |
| 2026-12-05 | `forge test` (grouped build) after the independent-review fixes and M4.1 | 378 of 378, 3 suites skipped (AssayEns, ReviewResolver, Deploy fork suites, no `SEPOLIA_RPC_URL`), 25 suites; deep: resolver and review fuzzes 5,000 runs each, 55 of 55 |
| 2026-12-05 | fork suites with the public endpoint at the current block | `AssayEnsForkTest` 16 of 16 (block 12275583), `ReviewResolverForkTest` 6 of 6 and `DeployForkTest` 9 of 9 (block 12275776); `DeployedPoolManagerBoundsTest` not rerun (unaffected); block 12265490 not run (archive) |
| 2026-12-05 | `forge script script/Deploy.s.sol --tc Deploy --sig "commit()"` against Sepolia, no `--broadcast`, throwaway deployer and secret | simulation complete: one transaction (ENS commitment), manifest written to the ignored `deployments/dry-run/` |
| 2026-12-05 | independent-review fix mutations (each fix reverted alone) | IR-05, IR-02, IR-03, IR-04: each caught by its regression test; source restored byte for byte |
| 2026-12-05 | M4.1 readiness and independent review (no broadcast, no signer) | `DeployConfigTest` 1 of 1, `DeployForkTest` 8 of 8; `preflight()` against Sepolia with the real configuration passed (firstNonce 1, price 45.000118 MockUSDC); reviewer's scratch reproductions 13 of 13 (not committed); Infura HTTP 429 made `DeployedPoolManagerDifferentialTest` fail 20 of 36 in a combined run; two of the failing tests rerun alone passed, so the failures were rate limits, not regressions |
| 2026-12-05 | `forge test` after the M3 review fixes and M3.2 | 363 of 363, 2 suites skipped (AssayEns and ReviewResolver fork suites, no `SEPOLIA_RPC_URL`), 22 suites; deep: resolver fuzzes 5,000 each, registration fuzz 10,000, vault invariants 1,000 x 100 |
| 2026-12-05 | fork suites at block 12275366 with the public endpoint (`SEPOLIA_FORK_BLOCK=12275366`) | `AssayEnsForkTest` 14 of 14, `ReviewResolverForkTest` 6 of 6, `DeployedPoolManagerBoundsTest` 11 of 11; the live-fork differential campaign was stopped (too slow on the public endpoint, G4 section 1; it passes offline on the recorded bytecode); block 12265490 not run (archive) |
| 2026-12-05 | `forge test` after M3.1 (`AssayResolver`) | 360 of 360, 1 skipped (live ENS fork suite without `SEPOLIA_RPC_URL`), 21 suites; deep: resolver fuzzes 5,000 runs each; resolver mutations: 6 of 7 caught, the seventh equivalent |
| 2026-12-05 | `SEPOLIA_RPC_URL=https://ethereum-sepolia-rpc.publicnode.com SEPOLIA_FORK_BLOCK=12273310 forge test --mp test/fork/AssayEns.fork.t.sol` | 10 of 10; at block 12265490 the public endpoint refuses archive state (HTTP 403) |
| 2026-12-05 | `forge test` after N-01 registration scope (D-023) | 323 of 323, 19 suites (compiled in groups with `--skip`: a single full via_ir compile is killed for memory on this machine); deep: registration fuzz 10,000, capped afterSwap fuzz 5,000, F-01 fuzzes 5,000, router invariant 5,000, vault invariants 1,000 x 100 |
| 2026-12-04 | `forge test` at `ce59c3c` plus remediation review tests | 311 of 311, 17 suites; deep: review fuzz (F-01 5,000, F-04 2,000, F-03 1,000), router invariant 5,000, vault invariants 1,000 x 100 |
| 2026-12-04 | `forge test` after M2.6 remediation | 297 of 297, 15 suites; deep: router invariant 5,000 runs, vault invariants 1,000 x 100, F-01 fuzz 5,000 runs; 10 mutations each caught (review section 10) |
| 2026-12-04 | `forge test` (default profile) | 46 passed, 0 failed: CurveMeterBoundsTest 11, CurveMeterDifferentialTest 35 (64 fuzz runs, 20 campaign batches of 25 cases, 3 negative controls, 11 deterministic cases) |
| 2026-12-04 | `FOUNDRY_PROFILE=deep forge test --mt test_campaign_ -vv -j 4` | 20 passed, 0 failed; 100,000 cases in 21 min 11 s (see below) |

Deep differential campaign, production `CurveMeter` (forge 1.9.0, 2026-12-04, 20 batches of 5,000 seeded cases):

| Metric | Value |
|---|---|
| Cases / swaps attempted | 100,000 / 249,860 |
| Compared (both succeeded) | 217,988 |
| Amount mismatches / maximum difference | 0 / 0 wei |
| Both reverted | 31,872 |
| One-sided reverts (PoolManager only / meter only) | 0 / 0 |
| Meter out of gas | 0 |
| Full fills / partial fills | 150,624 / 67,364 |
| Exact output attempted | 62,454 |
| With protocol fee / dynamic-fee cases | 150,620 / 75,211 |
| Swaps with crossings / total crossings / maximum in one swap | 64,366 / 231,428 / 65 |
| Maximum steps in one swap | 6,944 |
| Maximum meter gas in one swap | 51,881,035 |

The generator and seeds are those of G1, so the counts reproduce the spike campaign exactly; the production meter agrees with the PoolManager on every compared swap. M1.2's acceptance threshold (at least 20,000 cases) is met.

### G2 gate (2026-12-04, `forge test --mc AssayRouterAdversarialTest`)

16 of 16 passed. Router tested against `MockBondVault`.

| Fixture | Expected | Observed |
|---|---|---|
| BaitHook, 50 bps `afterSwap` fee, declared 10 bps, exact input and exact output | violation, nothing moved | violation recorded; pool price, trader, recipient and PoolManager balances unchanged; evidence exact (bound = floor(B x 0.999), actual = B - floor(B x 0.005)) |
| FeeOnlyHook override 1% against a declared 0.3% maximum | violation | violation recorded, nothing moved |
| InHookSandwichHook (front-runs 50e18, trader 5e18) | violation | violation recorded; the hook's own trades also undone |
| CustomCurveHook at a 1:2 rate | violation | violation recorded |
| BaitHook 5 bps within 10 bps; honest dynamic fee 0.2% under 0.3% with 0 bps tolerance; CustomCurveHook at 1:1 | execute | executed, nothing recorded |
| GasBurnerHook | non-conforming | `NonConforming(SwapFailed)`, nothing recorded |
| ReturnBombHook (200 kB revert data) | non-conforming, cheap | `NonConforming(SwapFailed)`; router returns 36 bytes; 308k gas in total |
| FakeViolationHook (exact `AssayViolation` payload) | not recorded | `NonConforming(SwapFailed)`, nothing recorded |
| PartialFillHook | non-conforming | `NonConforming(ActualPartialFill)`, nothing recorded |
| ReentrantHook (swap, unlockCallback, measuredHop) | all re-entries fail | 3 attempts, 0 successes; swap executed |
| ReentrantToken (re-enters `swap` during settlement) | re-entry fails | attempts > 0, 0 successes; swap executed |
| Registry recording reverts | nothing moved | `ViolationRecordingFailed` emitted, nothing moved |
| Hook code replaced after registration | not guardable | `HookNotGuardable(CodeHashMismatch)` |

Boundary fuzz (`AssayRouterInvariantTest`, deep profile, 5,000 runs): for a hook fee of 0 to 200 bps and a declared tolerance of 0 to 200 bps, both directions, exact input and output, the router's outcome equals the arithmetic prediction from the bit-exact baseline in every run; on violation no trader balance moved.

Functional (`AssayRouterTest`, 22 tests): guarded execution of an honest hook pays and delivers exactly the amounts of a plain PoolManager swap in all four direction and amount modes.

### Gas (2026-12-04, `forge test --mc AssayRouterGasTest -vv`, cold reads, local PoolManager)

| Scenario | Steps / crossings | Plain swap | Guarded swap | Overhead | Meter alone |
|---|---|---|---|---|---|
| small (tick spacing 60) | 2 / 0 | 134,833 | 202,443 | 67,610 | 34,148 |
| crossings (tick spacing 60) | 43 / 40 | 1,373,403 | 1,702,077 | 328,674 | 371,807 |
| steps (tick spacing 1, 40,000 ticks) | 158 / 0 | 1,010,002 | 1,798,955 | 788,953 | 1,058,944 |

`guardView` costs about 21.5k gas warm (includes `vault.isBonded`). Cap proposal and rationale: D-018.

Negative controls (default profile, 150 cases each, perturbation applied between quote and swap):

| Control | Compared | Detected |
|---|---|---|
| LP fee off by one | 318 | 216 mismatches, 1 one-sided revert |
| Protocol fee changed after quote | 318 | 225 mismatches |
| Liquidity added after quote | 323 | 200 mismatches |

## Handoff log

Template:

```
### YYYY-MM-DD, <agent>
- Last completed: <task IDs and status>
- Files changed: <paths>
- Commits: <first hash>..<last hash>
- Tests run: <commands and results>
- Failures: <none, or description and seed>
- Decisions made: <D-xxx or none>
- Open questions: <Q-xxx>
- Next task for Claude Code: <ID and first step>
- Ready for Cursor: <IDs>
- Ready for DeepSeek: <IDs>
- Notes: <anything the next agent must know>
```

### 2026-12-04, Claude Code
- Last completed: M0.1 COMPLETE, M0.2 COMPLETE, M1.1 TESTED, M1.2 TESTED.
- Files changed: `.gitattributes`, `.gitignore`, `AGENTS.md`, `CLAUDE.md`, `README.md`, `.hackathonos/project-context.md`, `docs/DECISIONS.md` (D-001 to D-017), `docs/DEPLOYMENTS.md`, `docs/IMPLEMENTATION_PLAN.md`, `docs/feasibility/G1-curvemeter.md`, `docs/feasibility/G3-ensv2.md`, `research/feasibility/**` (archived spikes), `.gitmodules`, `contracts/lib/v4-core`, `contracts/foundry.toml`, `contracts/src/meter/CurveMeter.sol`, `contracts/test/utils/{SwapExecutor,FeeOnlyHook,MeterHarness}.sol`, `contracts/test/meter/{CurveMeterDifferential,CurveMeterBounds}.t.sol`, this file.
- Commits: `3528c1d` .. the commit adding this entry (one file per commit).
- Tests run: default profile 46/46 passed; deep campaign 20/20 batches, 100,000 cases, 0 mismatches (tables above).
- Failures: two deterministic tests initially used an input larger than the available liquidity (partial fill where a full fill was asserted); test inputs corrected, meter unchanged.
- Decisions made: D-017 (native ETH bonds, pull payouts); D-005 milestone reference corrected to M2.4.
- Open questions: Q-001 to Q-010 above.
- Next task for Claude Code: M2.1 AssayRegistry. First step: write `contracts/src/interfaces/IAssayRegistry.sol` from plan section 5.2, using `research/feasibility/g3/AssayRegistrySpike.sol` as the validated starting point (add `Registered` status, strikes, `recordViolation` restricted to the router, vault `isBonded` check, `recordsResolver`, `operatorOf`).
- Ready for Cursor: M0.3 (CI), M0.4 (deployment checker), M2.3a (adversarial hook fixtures).
- Ready for DeepSeek: DS-1, DS-2, DS-3.
- Notes: `CurveMeter` is BUSL-1.1 (testnet only). Run forge from `contracts/`. The repository lives on a Windows drive under WSL; builds are slower than on a Linux filesystem. M1.1 and M1.2 move to REVIEWED in M2.6.

### 2026-12-04, Claude Code (second entry)
- Last completed: M2.1 TESTED; M2.3a and M2.3 TESTED (G2 gate passed against a mock vault); M2.4 IN PROGRESS (local gas measured, caps proposed).
- Files changed: `contracts/src/interfaces/{IENSv2Registry,IBondVault,IAssayRegistry,IAssayRouter}.sol`, `contracts/src/registry/AssayRegistry.sol`, `contracts/src/router/AssayRouter.sol`, `contracts/test/utils/{NamerStubs,MockBondVault}.sol`, `contracts/test/registry/AssayRegistry.t.sol`, `contracts/test/fixtures/hooks/*.sol` (8), `contracts/test/fixtures/tokens/ReentrantToken.sol`, `contracts/test/router/{RouterTestBase,AssayRouter.t,AssayRouterAdversarial.t,AssayRouterInvariant.t,AssayRouterGas.t}.sol`, `docs/IMPLEMENTATION_PLAN.md`, `docs/DECISIONS.md`, `AGENTS.md`, `README.md`, this file.
- Commits: `1d66c8c` .. the commit adding this entry.
- Tests run: `forge test` 144 of 144 passed (7 suites); registry hallmark fuzz 5,000 runs and router boundary fuzz 5,000 runs under the deep profile.
- Failures: test-only. Under `via_ir`, a test contract's `block.timestamp` read can be reused or reordered across `vm.warp`; registry tests now compute times from a constant `T0`. Two deterministic meter tests had wrong inputs earlier (recorded in the first entry).
- Decisions made: D-001 amended (custom curves are measured, not excluded); D-018 proposed (caps 256 steps, 64 crossings). M2.3a reassigned to Claude Code; router moved ahead of the vault.
- Open questions: Q-004 (D-018 acceptance), Q-011 (label squatting), Q-012 (path-dependent hook behavior).
- Next task for Claude Code: M2.4 fork run: `contracts/test/fork/DeployedPoolManagerEquivalence.t.sol`, creating fresh pools on the deployed Sepolia PoolManager at a pinned block and comparing CurveMeter with real swaps (needs `SEPOLIA_RPC_URL`). Then M2.2 BondVault.
- Ready for Cursor: M0.3 (CI), M0.4 (deployment checker). M2.3a is no longer available.
- Ready for DeepSeek: DS-1, DS-2, DS-3, DS-4 (router specification review).
- Notes: test-writing rule for all agents: do not read `block.timestamp` in a test contract after `vm.warp` under via_ir; compute times from constants. Router tests use hooks that register themselves (the namer rule allows an account to name itself).

### 2026-12-04, Claude Code (third entry: M2.4)
- Last completed: M2.4 TESTED (G4 passed). D-018 final; Q-011 decided (D-019).
- Files changed: `contracts/test/fork/{SepoliaPoolManager.sol,DeployedPoolManagerEquivalence.t.sol,data/sepolia-pool-manager.runtime.hex}`, `contracts/test/router/AssayRouterWorstCaseGas.t.sol`, `contracts/test/meter/{CurveMeterDifferential,CurveMeterBounds}.t.sol` (`setUp` made virtual), `contracts/foundry.toml` (read permission for `test/fork/data`), `docs/feasibility/G4-gas-and-caps.md`, `docs/DECISIONS.md`, `docs/IMPLEMENTATION_PLAN.md`, `README.md`, this file.
- Tests run: deployed-bytecode suites 47 of 47; campaign 10,000 cases, 0 mismatches; live fork at block 12269900: bounds 11 of 11 and 2 deterministic cases passed; worst-case gas suite 20 of 20.
- Failures: a live-fork campaign batch failed after 19 minutes because the public RPC stopped serving the aging fork block (HTTP 403, archive token required). Not a meter mismatch; documented in the G4 record.
- Remaining risks: the live-fork campaign needs an archive RPC; the deployed-bytecode run covers the same code (hash-verified).
- Next task for Claude Code: M2.2 BondVault, then M2.5 integration with the real vault.

### 2026-12-04, Claude Code (fourth entry: M2.2 and M2.5)
- Last completed: M2.2 TESTED (BondVault); M2.5 TESTED (core lifecycle with the real registry, vault and router).
- Files changed: `contracts/src/interfaces/IBondVault.sol`, `contracts/src/vault/BondVault.sol`, `contracts/test/vault/{BondVault.t,BondVaultInvariant.t}.sol`, `contracts/test/fixtures/hooks/OwnedBaitHook.sol`, `contracts/test/integration/Lifecycle.t.sol`, `docs/IMPLEMENTATION_PLAN.md`, `README.md`, this file.
- Commits this session: `2450876` to the commit adding this entry (one file each).
- Tests run: `forge test` 255 of 255 (13 suites, offline). Vault invariants also under the deep profile (1,000 runs, depth 100). Mutation check: removing the freeze, paying a 100% bounty, or allowing withdrawal of a frozen bond each fails the vault and lifecycle suites (17, 10 and 4 failures); source restored.
- Failures: two test mistakes during writing (an unfinished reentrancy test, an event expectation placed before the wrong call) and a per-run coverage assertion that was too strict; fixed in the tests, no source change.
- Decisions made: none new. Implementation choices within the 5.3 specification are recorded in the plan (empty or already-frozen bond: `onViolation` does nothing; zero reporter: everything burned; the burn is the draft locked counter, Q-009 still open).
- What the integration establishes: register, bond, activate, honest swap, clean violation with full rollback (price and all balances), suspension and strike, whole-bond freeze with the trader as reporter, settlement 20/80, claim, reinstate, re-bond, retire, unbond and withdraw; three strikes revoke; gas burner, return bomb, forged payload, partial fill, baseline partial fill and the step cap leave status and bond untouched; I-6 and I-14 negative checks; a hook acting as its own operator inside a violating swap cannot unbond or retire (its calls are rolled back); a reporter re-entering on claim is paid once.
- What remains unverified: the security review (M2.6); ENSv2 name resolution through the live root and `AssayResolver` (M3.1, M3.3); behavior with real third-party tokens (only mock ERC20 and the reentrant token were used); economic adequacy of `MIN_BOND` and `BOUNTY_BPS`.
- Open questions: Q-009 (burn mechanism), Q-013, Q-014.
- Next task for Claude Code: M2.6 Phase 2 security review (`docs/reviews/`), then M3.1 AssayResolver.
- Ready for Cursor: M0.3, M0.4. Ready for DeepSeek: DS-1 to DS-4.

### 2026-12-04, Claude Code (fifth entry: M2.6 review)
- Reviewed commit: `98e9a6e` (clean, equal to `origin/main`). Baseline `forge test` 255 of 255.
- Files changed: `docs/reviews/M2.6-security-review.md`, `contracts/test/review/M26Findings.t.sol`, `contracts/test/fixtures/hooks/GasStarvingBaitHook.sol`, `contracts/test/fixtures/tokens/NoOpTransferToken.sol`, this file. No production contract changed.
- Tests run: `forge test --mc M26FindingsTest` 7 of 7 (F-tests pass while the weakness exists and must be inverted after fixes).
- Findings: F-01 Critical (attacker-created pool with a static fee above the hallmark slashes an honest hook; attacker earns the bounty), F-02 Medium (guarantee wording broader than enforcement), F-03 Low (unbond/cancel dodges a pending report), F-04 Low (exact-output `amountIn` wrap), F-05 Low (reporter is always `msg.sender`). Q-013 and the gas-starvation question resolved as not exploitable, with tests.
- Blocked on: maintainer approval of the F-01 production fix and of the F-02 wording (B6). Deployment is blocked.
- Next task for Claude Code after approval: implement F-01 (router reason code and check), regression tests, then F-03 to F-05 as approved; re-run the review tests and move M1.1 to M2.5 to REVIEWED.

### 2026-12-04, Claude Code (sixth entry: M2.6 remediation)
- Approved by the maintainer: fixes for F-01 to F-05.
- Production files changed: `src/interfaces/IAssayRouter.sol`, `src/router/AssayRouter.sol`, `src/interfaces/IBondVault.sol`, `src/vault/BondVault.sol`. `AssayRegistry` and `CurveMeter` unchanged.
- Decisions added: D-020 (pool scope), D-021 (unbonding bond counts until withdrawable), D-022 (explicit bounty recipient). Economic parameters unchanged.
- Docs: README guarantees, lifecycle and limitations; new `docs/OPERATORS.md`; plan checks, I-15, I-16, interfaces; review section 10 (original findings unchanged).
- Tests: new `test/router/AssayRouterRemediation.t.sol` (20) and `test/fixtures/hooks/RebateHook.sol`; F-03 and F-05 tests in the vault and integration suites; M2.6 reproductions inverted. Full suite 297 of 297.
- Remaining risk: F-05 front-running by independent reports (documented, private submission); hookData and hook per-pool state are the operator's responsibility (documented, not enforceable).
- Blocked on: a fresh security review of the remediation (B6). Do not start M3.1 or any deployment work before it.

### 2026-12-04, Claude Code (seventh entry: M2.6 remediation review)
- Reviewed commit: `ce59c3c` (clean, equal to `origin/main`). Baseline `forge test` 297 of 297.
- Files changed: `docs/reviews/M2.6-remediation-review.md` (new), `docs/reviews/M2.6-security-review.md` (section 11 appended; earlier sections unchanged), `contracts/test/review/M26RemediationReview.t.sol` (new, 14 tests), this file. No production contract changed.
- Results: F-01, F-03, F-04 resolved; F-05 mitigated (N-02 Low: reporter field not authenticated); F-02 partially resolved. New N-01 (High): third-party liquidity frames honest custom-curve hooks even in their own pools, reproduced by `test_N01_thirdPartyLiquidityFramesCustomCurveHookInItsOwnPool`.
- Process exception (P-01): remediation commits `bf44e13` to `5d4aa65` (12 commits) do not compile on their own, contrary to AGENTS.md section 14, and did not say so. `3084ca3` is the first coherent commit. History is pushed and is not rewritten.
- Blocked on: maintainer decision for N-01 (B6). Do not start M3.1 or deployment work.
- Next task for Claude Code after the decision: implement the chosen N-01 option with N-02 and I-01 wording, then a short re-review.

### 2026-12-05, Claude Code (eighth entry: N-01 permission analysis)
- Maintainer decision: custom-curve hooks get no slashable assurance in v1; enforce at registration if permission bits are a reliable boundary.
- Result: `BEFORE_SWAP_RETURNS_DELTA_FLAG` (bit 3) is necessary and sufficient for the N-01 mechanism, and address bits are immutable. Proposal: `AssayRegistry.register` rejects bits 3, 1 and 0 with `UnsupportedHookPermissions`; `AFTER_SWAP_RETURNS_DELTA` and `BEFORE_SWAP` stay allowed (decisions A to C in the analysis).
- Files changed: `docs/reviews/M2.6-N01-permission-analysis.md` (new), this file. No production contract changed.
- Blocked on: maintainer confirmation of decisions A to C. M2.6 stays BLOCKED. No naming migration, deployment or M3 work.

### 2026-12-05, Claude Code (ninth entry: N-01 implementation and re-review)
- Maintainer approved decisions A, B, C. Implemented D-023: `AssayRegistry.register` rejects hook addresses with v4 permission bits 3, 1 or 0 (`UnsupportedHookPermissions`), before any state is written. Router, vault and `CurveMeter` logic unchanged (one router comment corrected for N-02).
- Tests: new `test/registry/AssayRegistryHookScope.t.sol`, `test/router/AssayRouterHookScope.t.sol`; helpers `test/utils/HookStubDeployer.sol` (stubs at explicit permission addresses) and `test/utils/ScopeFreeRegistryStub.sol` (test-only, keeps custom-curve router evidence). Registry, vault and invariant tests moved their stubs to controlled addresses; custom-curve tests converted. Full suite 323 of 323.
- Docs: D-023, D-001 amendment superseded, D-011 and D-022 corrected, README, `docs/OPERATORS.md` (scope, outcomes, T-01, afterSwap cap, N-02), plan (check, I-17), review section 12, analysis outcome.
- Commit-order note: between the registry commit and the custom-curve test commits that follow it, three custom-curve tests fail at runtime (they still expect registration to succeed); every commit compiles.
- Environment: a full via_ir compile of all tests in one run is killed for memory (7 GB WSL); compile in groups with `forge build --skip` first.
- Blocked on: maintainer acceptance of the re-review. Do not start M3, deployment or the naming migration.

### 2026-12-05, Claude Code (tenth entry: M3 ENSv2 integration)
- Last completed: M3.1 TESTED, M3.3 TESTED (reassigned to Claude Code by the maintainer's M3 brief). M2.6 acceptance (B6) still pending; the maintainer directed M3 to start regardless.
- Files changed: `contracts/src/registry/AssayResolver.sol` (new), `contracts/test/registry/AssayResolver.t.sol` (new), `contracts/test/utils/RecordsResolverStubs.sol` (new), `contracts/test/fork/AssayEns.fork.t.sol` (new), `docs/DECISIONS.md` (D-024), `docs/IMPLEMENTATION_PLAN.md` (2.6, 5.5, I-18, M3.1, M3.3, risks), `docs/DEPLOYMENTS.md` (expiry and archive facts), `docs/OPERATORS.md` (section 8), `README.md`. No change to registry, router, vault or meter.
- Tests run: full suite 360 of 360 (1 skipped: fork suite without RPC); deep resolver fuzzes 5,000 runs; fork suite 10 of 10 at block 12273310 with the public endpoint; resolver mutations: 6 of 7 caught (forwarding `assay.` keys, hallmark in any status, node check removed, canonical check ignoring parent routing, guardable ignoring the bond, unbounded return size); the surviving one (removing a length check made redundant by the suffix comparison) is equivalent.
- Failures: none open. The pinned fork block 12265490 could not be run (archive state refused by the public endpoint).
- Decisions made: D-024 (resolver records, `assay.guardable`, `assay.revocation`, forwarding bounds, `canonicalHook`). Status vocabulary unchanged.
- Open questions: Q-002 is now evidenced as deployment-blocking: an expired parent stops every hook name, and 28 days later anyone can register the label and serve forged records; canonical checks reject them, but clients that skip the check do not.
- Next task for Claude Code: M3.4 (parent renewal path on the live `ETHRegistrar`/`.eth` registry; whether `AssayRegistry` needs a renewal entry point), after the maintainer reviews M3.1.
- Ready for Cursor: M3.2 (review resolver setup script; forwarding already proven on the fork).
- Ready for DeepSeek: none until M3.1 is REVIEWED (DS-5).
- Notes: the fork suite skips itself without `SEPOLIA_RPC_URL`. Building all tests in one via_ir run is still killed for memory; build in groups with `--skip`.

### 2026-12-05, Claude Code (eleventh entry: M2.6 acceptance, M3 review, renewal, M3.2)
- Last completed: M2.6 REVIEWED (and M1.1 to M2.5) on the maintainer's instruction; M3.2 TESTED; M3.4 COMPLETE (D-025); M3.1 and M3.3 TESTED with an internal review (`docs/reviews/M3-resolver-review.md`).
- Files changed: `contracts/src/registry/AssayResolver.sol` (constructor takes the ENS root; `canonicalHook` checks root routing and parent ownership), `contracts/test/registry/AssayResolver.t.sol`, `contracts/test/utils/RecordsResolverStubs.sol`, `contracts/test/fork/AssayEns.fork.t.sol`, `contracts/script/SetupReviewResolver.s.sol` (new), `contracts/test/fork/ReviewResolver.fork.t.sol` (new), `docs/reviews/M3-resolver-review.md` (new), `docs/reviews/M2.6-remediation-review.md` (12.8), `docs/DECISIONS.md` (D-024 amendment, D-025, D-009 note), `docs/IMPLEMENTATION_PLAN.md`, `docs/DEPLOYMENTS.md`, `README.md`.
- Tests run: see Test results (363 of 363 offline; fork suites 14 + 6 + 11 at block 12275366; deep fuzz and vault invariants). Mutations on the new canonical checks: owner check, root check, revert-as-true each caught.
- Failures: one transient public-RPC error during a fork run (the renewal test reverted once, passed on three reruns). Block 12273310 became archive state on the public endpoint within hours.
- Decisions made: D-025 (renewal); D-024 amended (R-01, R-02).
- Open questions: Q-006 (review resolver admin: keep or renounce) for the maintainer.
- Next task for Claude Code: none on the critical path until B7; then review of M4.1 when Cursor delivers it.
- Ready for Cursor: M4.1 deployment scripts (updated package in the plan: review resolver first, `AssayResolver(registry, RootRegistry, reviewResolver)`, parent duration and expiry in the deployment record), M0.3, M0.4.
- Ready for DeepSeek: none until M3.1 is REVIEWED (DS-5).
- Commit-order note: the `AssayResolver` commit changes the constructor, so `test/registry/AssayResolver.t.sol` and `test/fork/AssayEns.fork.t.sol` do not compile between that commit and their own two commits that follow it; the commit message says so. Every other commit compiles.
- Notes: next exact milestone is independent review of M3.1 and M3.3 (B7), then M4.1. Do not start the Candor rename or frontend work until B7 is closed (maintainer instruction).

### 2026-12-05, Claude Code (twelfth entry: B7 closed, M4.1)
- Last completed: independent M3 review (B7 resolved), M3.1 and M3.3 REVIEWED; M4.1 TESTED (reassigned to Claude Code by the maintainer's brief).
- Review: a fresh agent instance with no M3 involvement, barred from the earlier review, found IR-01 to IR-05 (no Critical, High or Medium). Claude Code verified each against contracts-v2 `0f10caf` before fixing; the same independent reviewer then reviewed the fix commits and added `M3PostFixReview.t.sol`. Limit: same model, not an external audit.
- Files changed: `contracts/src/registry/AssayResolver.sol` (sole-assignee check, low-level ENS reads, review record gating, `FORWARD_GAS` 300,000), resolver tests and stubs, `test/review/M3IndependentReview.t.sol` and `M3PostFixReview.t.sol` (new), `test/fork/AssayEns.fork.t.sol`, `script/SetupReviewResolver.s.sol` (split into steps, admin hand-off), `script/Deploy.s.sol` and `test/fork/Deploy.fork.t.sol` (new), `foundry.toml` (manifest write permission), `.gitignore` (dry-run manifests), docs (review record, D-024 amendment, D-025 recovery note, plan, operators, deployments, README).
- Commit-order note: between `3891753` (resolver fix) and `b090f66`, two unit tests fail at runtime (they assumed the old behavior); every commit compiles.
- Decisions made: none of the maintainer's. Parent duration and review admin are required inputs of the script with no default.
- Open: B8 (parent duration, Q-006, Q-005), B3 (approval for M4.4), review of M4.1 by someone other than Claude Code.
- Recommendations for B8: parent duration 10 years (315,360,000 s; 45 MockUSDC at current prices; a lapse is the main identity risk and longer costs nothing on Sepolia); `REVIEW_ADMIN` a maintainer multisig or hardware-wallet account rather than the deploying key, renouncing with `revokeRootRoles` once the reviewer set is final (the M5.4 reviewer agent comes after M4.4, so renouncing at deployment would prevent onboarding it).
- Next milestone (plan section 10): M4.4 live Sepolia deployment, after M4.1 review, B8 and approval (B3). M4.2 SDK can start in parallel (Cursor).
- Ready for DeepSeek: DS-5 (M3.1 REVIEWED).
- Addendum (same day, maintainer request): `.env.example` at the repository root lists every key the deployment reads (derived from `vm.env*` calls and the documented commands; no Etherscan key, since nothing verifies contracts). `Deploy.s.sol` gained a read-only `preflight()` and rejects a `PARENT_DURATION` that does not fit `uint64` instead of truncating it. Instructions in `docs/DEPLOYMENTS.md`, "Configuration". Signing stays with a Foundry keystore (`--account`); no key in `.env`.

### 2026-12-05, Claude Code (thirteenth entry: M4.1 review and readiness)
- Last completed: independent review of M4.1, `docs/reviews/M4.1-deployment-review.md`, by a fresh agent instance that did not write the scripts. The DR-01 to DR-03 fixes are documentation only: `docs/DEPLOYMENTS.md` gained "Simulations: always use a separate manifest", "Live run: `--slow` is required" and "After phase 2: `check()` and recovery". M4.1 is REVIEWED.
- Findings:
  - DR-01 (Medium): the batched broadcast could register the label to a codeless address. Fixed by `--slow` and nonce discipline.
  - DR-02 (Low): no recovery steps. Fixed by a mandatory `check()` and a recovery table.
  - DR-03 (Low): simulations overwrite the manifest. Fixed by a dry-run `DEPLOYMENT_FILE`.
  - Open for later code changes: DR-04 (`config()` prints the secret), DR-05 (`check()` gaps), DR-06 (configuration validation), DR-07 (no margin before commitment expiry), DR-10 (test gaps).
  - DR-08, DR-09 and DR-11 are informational.
- Readiness checks: `.env` complete, LF line endings, git-ignored; `.env.example` placeholders only; the keystore account exists; the deployer has 0.09 ETH at nonce 0; phase 2 needs about 9 to 10M gas, so the balance is enough below about 7 gwei.
- Decisions recorded: B8, Q-005 and Q-006 resolved (see the Blockers table).
- Open: B3 (approval for M4.4) and B9 (operator checks: keystore address, control of `REVIEW_ADMIN`, an RPC endpoint without rate limits, the `isOnlyAssignee` read). No contract or test code changed. Nothing deployed or pushed.
- Next: M4.4, after B3 and B9, following `docs/DEPLOYMENTS.md` exactly. The maintainer has asked to keep the remaining budget for frontend work.

### 2026-12-05, Claude Code (fourteenth entry: M4.2 SDK core)
- Last completed: M4.2 TESTED for the boundary scope, not COMPLETE. `sdk/` implements `docs/frontend/SDK_BOUNDARY.md` version 2: `getNetwork`, `listHooks`, `getHook`, `listPools`, `getTokenState`, `getProtocolTotals`, `getClaimable`, `listEvents`, `previewSwap`, `isPreviewCurrent`, `buildApproval`, `buildSwap`, `buildSettle`, `decodeSwapReceipt`, `decodeError`. `getReviews` rejects with `deployment`, `not-configured`.
- Files changed: `sdk/` (package, configs, `src/` 10 files, `test/` 5 unit and 7 integration files), `pnpm-lock.yaml`, `docs/frontend/SDK_BOUNDARY.md`, `docs/frontend/STATUS.md`, `docs/IMPLEMENTATION_PLAN.md`, this file. `console/` and `contracts/` unchanged.
- Commits: 4028979 (claim) to this entry, one file per commit.
- Tests run: see Test results (2026-12-05, `sdk/`). Integration tests use the real contracts deployed by DevStack and exercise: executed exact-input and exact-output swaps (preview equal to the decoded receipt; baseline 996503243133298050 and bound 993513733403898155, as in `DEVSTACK.md`); a recorded violation (margin -45 bp, strikes 1, hook suspended, bond frozen, then settled with a 20% bounty to the chosen reporter); a violation whose recording failed (vault code replaced); every refusal reachable on the stack, including the three `HookNotGuardable` reasons; `swap-failed`, `baseline-partial-fill`, `pool-fee-above-hallmark`; stale previews; a reverted transaction; a failed event chunk and its resumed retry; wrong chain, missing code, broken wiring; HTTP 429.
- Failures: none outstanding. Fixed during the work: margin rounding past the bound (now rounded up, matching the 45 bp DevStack figure); viem's built-in `Error(string)` hid `TRANSFER_FROM_FAILED`; retryable detection for wrapped RPC errors.
- Decisions made: recorded in `SDK_BOUNDARY.md` section 6 (Q1 spender and sender, Q2 `GuardFailure` enum, Q3 resolve for reverts and reject when simulation is impossible, Q4 `stateHash` and `isPreviewCurrent`, no-deployment errors, complete-or-rejected scans, hallmark-in-force replay for receipts). No D-xxx entry.
- Open questions: review listing (proposal only, needs the ENSv2 review resolver); `eth_simulateV1` on the Sepolia RPC is unverified and there is no `eth_call` fallback; the Sepolia manifest has no deployment block (M4.4 must record one); `listPools` covers only pools initialized from the deployment block whose hook is registered.
- Next task for Claude Code: F7 (console migration to boundary version 2, then `sdk-adapter.ts`).
- Ready for Cursor: M4.3 (quote port) can build on `sdk/`; independent review of M4.2.
- Ready for DeepSeek: none.
- Notes: no private key in the SDK or its tests (Anvil unlocked accounts only); nothing broadcast to a public network; nothing pushed. Integration tests overwrite the git-ignored `contracts/deployments/local.json` with DevStack's deterministic content and need port 8555 free.

### 2026-12-06, Claude Code (fifteenth entry: F7 SDK integration)
- Last completed: F7 done for the swap and read paths. The console uses the real SDK through boundary version 2; verified in the browser against local Anvil with DevStack and the repository contracts. Details and the exact journey in `docs/frontend/STATUS.md` (F7 evidence).
- Files changed: `console/` (boundary, SDK adapter, loader, swap form, machine, wallet, wording, read errors, application layout, fixture adapter, `next.config.ts`, `package.json`, `tsconfig.json`, Playwright configuration, unit and end-to-end tests, five docs pages), `pnpm-lock.yaml`, `.gitignore` (`.next-sdk/`), `docs/frontend/SDK_BOUNDARY.md` (statements about the console's version), `sdk/src/types.ts` (header comment only), both STATUS files.
- Commits: from the F7 boundary commit to this entry, one file per commit.
- Tests run: see Test results (2026-12-06).
- Failures: none outstanding. Found and fixed: the application bar said "No protocol data" in SDK builds.
- Decisions made: the deployment manifest is inlined at build time (`ASSAY_MANIFEST`); every console build builds the SDK first; the SDK end-to-end project runs after the fixture project. No D-xxx entry.
- Open questions: none new. Still open from M4.2: reviews, ENS, operator builders, `eth_simulateV1` on Sepolia, the Sepolia manifest's deployment block.
- Next task for Claude Code: F8 validation.
- Ready for Cursor: review of M4.2 and F7.
- Ready for DeepSeek: none.
- Notes: the real end-to-end demo can be recorded on local Anvil (steps in the frontend handoff). Nothing deployed, broadcast to a public network, or pushed.

### 2026-12-06, Claude Code (sixteenth entry: M4.4 preparation and release)
- Last completed: M4.4 prepared and rehearsed, not deployed. `Deploy.s.sol` writes `deploymentBlock` and has the DR-04, DR-05 (a) and DR-07 fixes; `SepoliaDemo.s.sol` with `AssayDemoHook` builds the Sepolia demo stack; `sepolia-fork-rehearsal.sh` runs the whole sequence on a local fork; the console has Sepolia builds (PublicNode, `eth_simulateV1`); the SDK reports ENS names on public deployments with the deployed resolver's canonical check. Release checklist, command sheet and test results: `docs/RELEASE.md`. Demo guide: `docs/DEMO.md`.
- Commits: deferred while Cursor's Git extension (Windows) ran Sync Changes after each commit (`git.confirmSync` false). After the maintainer closed Cursor on 2026-12-06, the release work was committed one file per commit on local `main`; nothing was pushed by Claude Code.
- Correction to the fourteenth and fifteenth entries: they say nothing was pushed. Commits up to `f4af200` were pushed to `origin/main` by that Cursor sync, not by Claude Code (Cursor log `vscode.git/Git.log`, 2026-12-05 22:43, 23:41 and 2026-12-06 00:50).
- Open: B3 (approval for the Sepolia transactions). B9 closed: the maintainer confirmed the keystore address equals `DEPLOYER` and control of `REVIEW_ADMIN`. The deployer is funded (0.4049 ETH); the demo trader needs about 0.01 Sepolia ETH for gas.
- Notes: nothing broadcast to a public network.
