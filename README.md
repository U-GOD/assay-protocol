# Assay

**On-chain execution assurance for Uniswap v4.**

A Uniswap v4 hook can advertise one cost and impose another. Assay makes the advertised cost enforceable. A hook operator declares a **hallmark**, the most the hook may cost a trader, under an ENSv2 name, and backs it with an ETH bond. Every swap sent through `AssayRouter` is measured, in the same transaction, against an exact hook-free baseline computed from the pool's own state. Within the bound, the swap settles. Past it, the swap is undone, nothing moves, and the violation is recorded on-chain: the hook is suspended and its bond frozen. No oracle, committee or off-chain monitor is involved.

<p align="center">
  <img src="docs/assets/screenshots/sepolia/6-swap-result.png" alt="A guarded swap through steady.assay.eth on Sepolia: delivered amount 20 bp inside the bound, with the transaction and block" width="880">
  <br><sub>A guarded swap on Sepolia, measured 20 bp inside the hook's declared bound.</sub>
</p>

**Status (2026-12-06).** The contracts, the TypeScript SDK and the console are implemented and tested. The full user journey (honest swap, predicted and recorded violation, suspension, frozen bond) runs in a real browser against the repository's contracts on local Anvil, and against a local fork of Sepolia. **Assay is deployed on Sepolia** (2026-12-06): `AssayRouter` `0xe1E3e0db4A969a2695784c8b2E824c4b7386DC2C`, `AssayRegistry` `0x1A0179eBDD7e09A0CF53E65e5BB8f59227f5b48F`, under the ENS name `assay.eth`, with a demo stack whose hooks `steady.assay.eth` and `bait.assay.eth` are registered, bonded and active. All addresses and transactions: [`docs/DEPLOYMENTS.md`](docs/DEPLOYMENTS.md). Nothing is deployed on Ethereum mainnet. No external audit has been performed.

| | |
|---|---|
| ![Landing page](docs/assets/screenshots/sepolia/1-landing.png) | ![Overview on Sepolia: two hooks registered, both guardable, 0.1 ETH in bonds](docs/assets/screenshots/sepolia/2-overview-sepolia.png) |
| The public site | Overview on Sepolia |
| ![Hook registry: bait.assay.eth and steady.assay.eth, both active and bonded](docs/assets/screenshots/sepolia/3-hooks.png) | ![The steady.assay.eth hook page: guardable now, declared hallmark and bond](docs/assets/screenshots/sepolia/4-hook-steady.png) |
| Hooks registered under ENS names | A hook's page: status, hallmark and bond |
| ![Swap simulation before signing: baseline, bound, predicted output, 20 bp inside](docs/assets/screenshots/sepolia/5-swap-simulation.png) | ![Swap result after the Sepolia transaction: delivered amount inside the bound](docs/assets/screenshots/sepolia/6-swap-result.png) |
| Simulation before signing | Result after the transaction |

These screenshots are from the live Sepolia deployment, taken from the demo recording. Screenshots of the full local flow, including a recorded violation, are in [`docs/assets/screenshots/`](docs/assets/screenshots/) (`pnpm screenshots` in `console/`).

## Quick demo (local, about 5 minutes)

Requirements: Foundry 1.9, Node 20 or later, pnpm, and the submodules (`git submodule update --init --recursive`).

```
anvil                                                         # terminal 1
cd contracts                                                  # terminal 2
forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \
  --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
cd .. && pnpm install && cd console && pnpm build:sdk && pnpm start:sdk
```

Open `http://127.0.0.1:3102/app`. DevStack deploys the Assay contracts, a fresh PoolManager, two demo tokens and two hooks, `steady` (takes 10 bp) and `bait`, both declaring at most 30 bp of extra cost. Connect a browser wallet on Anvil (chain 31337, Anvil account 1), swap through `steady`, raise `bait` to 75 bp, and swap through it: the console predicts the violation before signing, and the receipt shows it recorded. The recording guide is [`docs/DEMO.md`](docs/DEMO.md); the stack is described in [`docs/frontend/DEVSTACK.md`](docs/frontend/DEVSTACK.md).

## Contents

1. [Project introduction](#1-project-introduction)
2. [The problem Assay addresses](#2-the-problem-assay-addresses)
3. [Protocol objectives](#3-protocol-objectives)
4. [How Assay works](#4-how-assay-works)
5. [Core architectural components](#5-core-architectural-components)
6. [Detailed architecture](#6-detailed-architecture)
7. [Architecture diagram](#7-architecture-diagram)
8. [Guarded swap sequence](#8-guarded-swap-sequence)
9. [Bond and violation lifecycle](#9-bond-and-violation-lifecycle)
10. [ENS identity and suspension flow](#10-ens-identity-and-suspension-flow)
11. [Trust assumptions and limitations](#11-trust-assumptions-and-limitations)
12. [Supported and unsupported behavior](#12-supported-and-unsupported-behavior)
13. [Repository structure](#13-repository-structure)
14. [Technology stack](#14-technology-stack)
15. [Development setup](#15-development-setup)
16. [Build and test](#16-build-and-test)
17. [Current implementation status](#17-current-implementation-status)
18. [Roadmap](#18-roadmap)
19. [Security considerations](#19-security-considerations)
20. [Contribution and development guidelines](#20-contribution-and-development-guidelines)

## 1. Project introduction

Uniswap v4 hooks can run code before and after every swap, change the LP fee per swap, and take or give tokens through return deltas. That flexibility makes hooks useful and also makes them hard to evaluate from outside: two hooks with the same interface can treat a trader very differently, and a hook can behave one way in a quote and another way in execution.

Assay gives a trader, or an agent trading on someone's behalf, a narrow and checkable guarantee: through the Assay router, the total cost of a swap on a registered hook is within the hook's declared envelope relative to a hook-free baseline, or the swap does not happen. Hooks are identified by ENSv2 names whose records (status, hallmark, operator, bond) are computed from on-chain Assay state.

## 2. The problem Assay addresses

- **Opaque execution.** A v4 hook can charge more than its advertised fee through a dynamic fee override, an `afterSwap` return delta, or by trading against the pool inside its own callbacks. Off-chain quotes do not reveal this, because quotes can be made to look normal.
- **No shared baseline.** There is no standard, on-chain way to say what a swap "should" have cost without the hook, so complaints about hook behavior are not verifiable by third parties.
- **Identity without accountability.** A hook can carry a name and a description, but nothing ties the description to consequences.

## 3. Protocol objectives

For v1 (single-hop swaps on ERC-20 pairs):

1. Compute an exact hook-free baseline for a swap from PoolManager state (implemented: `CurveMeter`).
2. Execute guarded swaps whose trader cost is within the declared envelope, or revert (implemented).
3. Record violations only from clean, complete measurements, so a hook is never slashed for measurement noise, its own reverts or gas use, partial fills, or a pool's static LP fee above its hallmark (implemented). Custom-curve hooks (`beforeSwapReturnDelta`) cannot register, because third-party liquidity could frame them (D-023). A hook remains responsible for its behavior in every pool that uses it, for every `hookData` a trader can pass, and for any action it takes before a swap; see [`docs/OPERATORS.md`](docs/OPERATORS.md).
4. Publish each hook's identity, hallmark and status through ENSv2, with an explicit suspended status (implemented; tested through the live Universal Resolver on a Sepolia fork).
5. Back hallmarks with operator bonds that fund capped bounties for reporters and are otherwise burned (implemented; burned ETH stays locked in the vault until Q-009 is decided).

Non-goals: protecting swaps that do not go through the Assay router, multi-hop routes, native ETH pairs, upgradeable contracts, and governance.

## 4. How Assay works

1. **Declare.** An operator registers a hook under `<label>.<parent>.eth` and declares a hallmark: the maximum LP fee in pips and the maximum extra cost in basis points for each direction. Loosening a hallmark takes effect only after a two-day timelock; tightening is immediate.
2. **Bond.** The operator deposits a bond. A hook without an adequate bond cannot be used through the router.
3. **Measure.** For each guarded swap, the router computes the baseline with `CurveMeter`: the exact amounts the PoolManager would return if the pool had no hook and charged the hallmark's maximum LP fee.
4. **Execute.** The router performs the real swap inside an inner call frame and compares the actual amounts to the baseline:
   - exact input: `actualOut >= floor(baselineOut * (10000 - maxExtraBps) / 10000)`
   - exact output: `actualIn <= ceil(baselineIn * (10000 + maxExtraBps) / 10000)`
5. **Settle or record.** Within the envelope, the swap settles. Outside it, the inner frame reverts, so the swap's effects are undone, and the router records a violation with evidence. The hook is suspended and its bond frozen. Any other failure (a hook revert, out-of-gas, a cap being exceeded, a partial fill, or a pool whose static LP fee exceeds the hallmark) is treated as non-conforming: the swap does not execute and nothing is recorded against the hook.

## 5. Core architectural components

| Component | Purpose | State |
|---|---|---|
| `CurveMeter` | Library: exact hook-free baseline from PoolManager state via `extsload` | Implemented and tested |
| `AssayRouter` | Guarded execution, measured inner frame, envelope check, settlement, violation reporting | Implemented and tested (G2 passed) |
| `AssayRegistry` | Hook binding, operator, pinned code hash, hallmarks with timelock, status; ENSv2 `IRegistry` for hook names | Implemented and tested, including on a Sepolia fork |
| `BondVault` | Native ETH bonds, unbonding, freezing, bounty accounting, burn | Implemented and tested |
| `AssayResolver` | ENSIP-10 resolver serving records computed from registry and vault state | Implemented and tested, including on a Sepolia fork; reviewed (internal and independent; no external audit) |
| Review resolver | An instance of the live ENS `PermissionedResolver`, one record key per reviewer | Deployed on Sepolia with the protocol (2026-12-06); no reviewers configured yet |
| SDK (`sdk/`) | TypeScript reads, simulation (`eth_simulateV1`), transaction builders and receipt decoding, from a deployment manifest | Implemented and tested |
| Console (`console/`) | Site, documentation and application: hooks, activity, guarded swap with a browser wallet | Implemented and tested in a browser |
| Indexer, agents | Off-chain tooling built on the contracts | Planned |

## 6. Detailed architecture

**Measurement.** `CurveMeter.quote` reads `slot0`, active liquidity, tick bitmap words and the `liquidityNet` of crossed ticks, and repeats the amount computation of v4-core's `Pool.swap` step by step. It ignores fee growth and the LP/protocol fee split, which do not affect trader amounts, and includes the protocol fee, which does. Every quote requires two non-zero caps, `maxSteps` and `maxCrossings`, because a swap that walks many empty bitmap words can otherwise exceed the block gas limit. In the G1 feasibility campaign, the spike version of the meter matched the PoolManager exactly in 217,988 of 217,988 compared swaps; the production meter is checked by the same method (section 16).

**Guarded execution.** The router checks the hook's status, code hash and bond, computes the baseline, then calls itself (`measuredHop`) to perform the real swap. The inner frame returns the delta only if the swap fully filled the specified amount and met the envelope. Otherwise it reverts with either a typed `AssayViolation` payload or a generic failure. Because every effect of the inner frame, including transient storage, is undone on revert, a violation leaves pool state and balances unchanged. The outer frame distinguishes "violation" from "failure" only by a payload of the exact expected shape and bounded return data, and the inner frame makes no external call after the swap that could fake it.

**Accountability.** On a violation the router calls `AssayRegistry.recordViolation`, which suspends the hook, increments its strike count, and asks `BondVault` to freeze the bond. After a delay, a capped share of the bond is credited to the reporter (pull payment) and the rest is burned. Three strikes revoke the hook permanently.

**Identity.** The parent `.eth` name is owned by `AssayRegistry`, whose `getSubregistry` and `getResolver` functions make it the ENSv2 subregistry for hook names. Records are computed by `AssayResolver` from registry state, so `assay.status` reads `suspended` as soon as a violation is recorded, without any off-chain update.

Full specification: [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md). Binding decisions: [`docs/DECISIONS.md`](docs/DECISIONS.md).

## 7. Architecture diagram

All Assay contracts in this diagram are implemented.

```mermaid
flowchart LR
  Trader[Trader or agent] -->|swap| Router[AssayRouter]
  Router -->|guardView| Registry[AssayRegistry]
  Registry -->|isBonded| Vault[BondVault]
  Router -->|quote| Meter[CurveMeter library]
  Meter -->|extsload reads| PM[Uniswap v4 PoolManager]
  Router -->|unlock, swap, settle, take| PM
  PM -->|beforeSwap, afterSwap| Hook[v4 hook]
  Router -->|recordViolation| Registry
  Registry -->|onViolation| Vault
  Operator[Hook operator] -->|register, proposeHallmark| Registry
  Operator -->|bond, unbond| Vault
  Client[Wallet, agent, SDK] -->|resolve| UR[ENS Universal Resolver]
  UR -->|getResolver| Registry
  UR -->|resolve| Resolver[AssayResolver]
  Resolver -->|reads| Registry
```

## 8. Guarded swap sequence

Implemented behavior of `AssayRouter.swap` (milestone M2.3).

```mermaid
sequenceDiagram
  participant T as Trader
  participant R as AssayRouter
  participant G as AssayRegistry
  participant M as CurveMeter
  participant P as PoolManager
  participant H as Hook
  T->>R: swap(params)
  R->>G: guardView(hook)
  G-->>R: status, hallmark, code hash match, bonded
  R->>P: unlock
  P->>R: unlockCallback
  R->>M: quote(pool state, max LP fee, caps)
  M-->>R: baseline, or revert (non-conforming)
  R->>R: measuredHop (inner frame)
  R->>P: swap
  P->>H: beforeSwap, afterSwap
  P-->>R: BalanceDelta
  alt full fill and within envelope
    R->>P: settle input, take output to recipient
    R-->>T: executed
  else envelope exceeded
    Note over R: inner frame reverts with AssayViolation, swap undone
    R->>G: recordViolation(hook, reporter, evidence)
    R-->>T: violation recorded, no tokens moved
  else any other failure
    R-->>T: revert, nothing recorded
  end
```

## 9. Bond and violation lifecycle

Hook status is implemented in `AssayRegistry` (M2.1) and the bond lifecycle in `BondVault` (M2.2).

Hook status:

```mermaid
stateDiagram-v2
  [*] --> Registered: register (namer of the hook)
  Registered --> Active: activate (bond at least MIN_BOND)
  Active --> Suspended: violation recorded by router
  Suspended --> Registered: reinstate after delay, strikes below 3
  Suspended --> Revoked: third strike
  Registered --> Revoked: retire
  Active --> Revoked: retire
  Revoked --> [*]
```

Bond:

```mermaid
stateDiagram-v2
  [*] --> Bonded: bond
  Bonded --> Unbonding: beginUnbond
  Unbonding --> Bonded: cancelUnbond
  Unbonding --> Withdrawable: UNBOND_DELAY elapsed
  Withdrawable --> [*]: withdraw
  Bonded --> Frozen: violation
  Unbonding --> Frozen: violation
  Frozen --> [*]: settle after BOUNTY_DELAY (bounty to reporter, remainder burned)
```

A bond counts toward `isBonded` in `Bonded` and `Unbonding`, and stops counting only when it becomes withdrawable. Starting or cancelling unbonding therefore cannot be used to dodge a report (M2.6 finding F-03).

## 10. ENS identity and suspension flow

The ENS integration was first validated with spike contracts (G3, [`docs/feasibility/G3-ensv2.md`](docs/feasibility/G3-ensv2.md)). The production `AssayRegistry` and `AssayResolver` are tested through the live Universal Resolver on a Sepolia fork, with violations recorded by the production router on the deployed PoolManager (`contracts/test/fork/AssayEns.fork.t.sol`).

```mermaid
sequenceDiagram
  participant C as Client
  participant UR as Universal Resolver
  participant E as ETHRegistry (.eth)
  participant G as AssayRegistry
  participant A as AssayResolver
  C->>UR: resolve(bait.assay.eth, text assay.status)
  UR->>E: getSubregistry("assay")
  E-->>UR: AssayRegistry
  UR->>G: getResolver("bait")
  G-->>UR: AssayResolver (in every status)
  UR->>A: resolve(name, text(node, assay.status))
  A->>G: status of hook bound to "bait"
  A-->>C: "active", later "suspended"
```

Design points confirmed on the fork:

- A suspended hook keeps its resolver and publishes `assay.status = suspended` with no hallmark. Removing the resolver instead would make the Universal Resolver fall back to the parent's resolver, which was shown to leak a stale `active` status.
- Records for `<label>.<parent>.eth`: `addr` (the hook), and text keys `assay.status` (`registered`, `active`, `suspended`, `revoked`), `assay.hallmark` and `assay.pending` (only while Active), `assay.guardable`, `assay.hook`, `assay.operator`, `assay.codehash`, `assay.strikes`, `assay.bond`, `assay.revocation` (`retired` or `violations`), and ENSIP-24 `data(assay.hallmark)`. All are computed when read; nobody can write them (D-024).
- `assay.guardable` is `true` only when the router would accept the hook (Active, matching code, bond counting). A hook can read `active` while its bond is already withdrawable; decide on `assay.guardable`.
- Other text keys (for example agent records) are forwarded to a resolver the operator chooses. Keys starting with `assay.`, in any casing, are never forwarded; failures and malformed answers become empty values.
- Anyone can publish a name with fake `assay.*` text records elsewhere. Clients must check the name: `AssayResolver.canonicalHook(name)` returns the hook only for a bound name under the Assay parent while the ENS root and the live `.eth` registry route that parent to Assay and `AssayRegistry` owns it and alone holds the roles that could re-route it; off-chain, `UniversalHelper.findParentRegistry(name)` must be the Assay registry and the registry's binding must agree with the name's address.
- Labels are first come, first served (decision D-019). A label such as `uniswap.assay.eth` is not proof of affiliation with anyone. The identity of a hook is its full name together with its registered hook address.
- Reviewers can be given write access to exactly one record key each (`assay.review.<id>`) on a shared `PermissionedResolver` instance.

## 11. Trust assumptions and limitations

- The guarantee applies only to swaps executed through `AssayRouter`. A hook can behave differently on other execution paths.
- The baseline is only as correct as `CurveMeter`. A meter defect could cause a false violation; mitigations are the differential evidence, the equivalence tests against the deployed Sepolia PoolManager (G4), and an optional fault-proof milestone.
- The ENSv2 Sepolia deployment has changed before. Addresses are pinned with code hashes in [`docs/DEPLOYMENTS.md`](docs/DEPLOYMENTS.md) and must be re-checked before use.
- The parent ENS name is held by `AssayRegistry`. Anyone can renew it through the ENS registrar, and it will be registered for several years at deployment (D-025). If it still lapsed, every hook name would stop resolving, and after the 28-day grace period anyone could register the label and serve forged records under the same names. Canonical checks reject them; clients that skip the check do not. Guarded swaps, bonds and slashing do not depend on ENS.
- Anyone can create a Uniswap v4 pool that uses a registered hook, and traders choose `hookData`. The router refuses pools whose static LP fee exceeds the hallmark, but it measures everything else the hook does in any pool with any `hookData`. Operators must restrict unsupported pools in `beforeInitialize` and cap every input-dependent cost (fees from `hookData`, oracles, volatility, public configuration) inside the hallmark. Otherwise a third party can cause a violation and earn the bounty. See [`docs/OPERATORS.md`](docs/OPERATORS.md).
- A report transaction is public, and its `reporter` field is not authenticated. Anyone who sees it pending can send the same swap naming itself as reporter, at no token cost, and the first report recorded wins; only a byte-for-byte replay still pays the original reporter. Private transaction submission reduces exposure to the public mempool but does not guarantee the bounty.
- No admin exists after deployment wiring. Bugs cannot be patched in place; a new deployment would be needed.

## 12. Supported and unsupported behavior

| Supported (v1) | Unsupported (aborts, or cannot be registered) |
|---|---|
| Single-hop swaps through the Assay router | Multi-hop routes |
| ERC-20 / ERC-20 pools | Native ETH pairs |
| Exact input and exact output | Fee-on-transfer and rebasing tokens |
| Dynamic LP fees, static LP fees up to the hallmark's maximum, protocol fees | Hooks that fill only part of the amount, pools whose concentrated liquidity cannot fill the swap, and pools whose static LP fee exceeds the hallmark |
| Hooks with any permissions except those listed opposite, including `beforeSwap` (dynamic-fee overrides, pre-swap actions) and `afterSwapReturnDelta` (fee adjustments), whose effect stays within the envelope | Custom-curve hooks (`beforeSwapReturnDelta`) and hooks with liquidity return deltas: refused at registration (D-023). Proxy or upgradeable hooks (pinned code hash) |
| Swaps within the meter's step and crossing caps | Swaps that exceed the caps (non-conforming, nothing recorded) |

## 13. Repository structure

```
AGENTS.md, CLAUDE.md         rules for coding agents and contributors (read first)
contracts/                   Foundry project
  src/meter/CurveMeter.sol   hook-free baseline library (BUSL-1.1)
  src/registry/              AssayRegistry, AssayResolver
  src/router/                AssayRouter
  src/vault/                 BondVault
  src/interfaces/            registry, router, vault and minimal ENSv2 interfaces
  script/Deploy.s.sol        two-phase Sepolia deployment (ENS commit, then create, wire, register)
  script/SepoliaDemo.s.sol   Sepolia demo stack: tokens, two AssayDemoHooks, pools, register, bond, activate
  script/DevStack.s.sol      local Anvil stack for development and the console
  script/sepolia-fork-rehearsal.sh   the whole Sepolia sequence on a local fork, nothing sent
  test/                      meter, registry, router, vault, integration, fork, review and script suites
  lib/v4-core/               Uniswap v4-core submodule (pinned)
sdk/                         TypeScript SDK (@assay/sdk): reads, simulation, transaction builders, receipt decoding
console/                     Next.js site, documentation (64 pages) and application
docs/
  IMPLEMENTATION_PLAN.md     specification, invariants, milestones
  DECISIONS.md               binding architectural decisions
  STATUS.md                  task status and test log
  DEPLOYMENTS.md             pinned external addresses, deployment runbook, gas and funding
  RELEASE.md                 release checklist and the Sepolia command sheet
  DEMO.md                    demo recording guide
  OPERATORS.md               operator guarantees, obligations and bond rules
  frontend/                  console architecture, DevStack, SDK boundary, frontend status
  reviews/                   security and deployment reviews
  assets/screenshots/        README screenshots
research/feasibility/        archived spike sources and logs (not built)
```

## 14. Technology stack

- Contracts: Solidity 0.8.26, EVM `cancun`, `via_ir`; Foundry 1.9.0; Uniswap v4-core at `bea7f6d1c11cd5dc4f0d5151ffa37a1c239feee6` (also provides forge-std, solmate and OpenZeppelin).
- ENSv2 on Ethereum Sepolia (live contracts, pinned by code hash; no ENS source is imported).
- SDK: TypeScript 6, viem 2.58. Previews use `eth_simulateV1`.
- Console: Next.js 16, React 19, wagmi 3 (injected and EIP-6963 wallets only), TanStack Query; Playwright and Vitest for tests.
- pnpm workspace; Node 20 or later.

## 15. Development setup

```
git clone https://github.com/U-GOD/assay-protocol.git
cd assay-protocol
git submodule update --init --recursive
pnpm install
cd contracts && forge build
```

Fork suites and Sepolia scripts read `SEPOLIA_RPC_URL` from `.env` (template: `.env.example`; `.env` is ignored by git). Never commit RPC keys or private keys. Deployments sign with a Foundry keystore, never a key in `.env`.

## 16. Build and test

```
cd contracts
forge test                                        # offline suites
forge test --match-path "test/fork/*"             # Sepolia fork suites (need SEPOLIA_RPC_URL)
FOUNDRY_PROFILE=deep forge test --mt test_campaign_ -vv -j 4   # 100,000-case meter campaign

cd ../sdk
pnpm test                                         # unit
pnpm test:integration                             # against local Anvil and the repository contracts

cd ../console
pnpm typecheck && pnpm test                       # types, unit
pnpm build && pnpm build:fixture && pnpm build:sdk && pnpm e2e   # browser suite (163 tests)
pnpm build:sepolia-fork && pnpm e2e:sepolia-fork  # Sepolia build against a local fork (see docs/DEPLOYMENTS.md)
```

### Testing evidence

Results recorded in [`docs/STATUS.md`](docs/STATUS.md) and [`docs/RELEASE.md`](docs/RELEASE.md):

| What | Result |
|---|---|
| `CurveMeter` against the PoolManager | 217,988 of 217,988 swaps matched in the G1 campaign; 100,000-case campaign with 0 mismatches; equivalence with the deployed Sepolia PoolManager |
| Contract suites | Offline suite, fork suites (live ENSv2 through the Universal Resolver, deployed PoolManager), adversarial router gate (G2), vault invariants, deployment dry runs |
| Sepolia deployment | Both phases, `check()`, and the demo stack rehearsed on a local fork of Sepolia: 37 transactions, all successful |
| SDK | Unit suite and integration suite against local Anvil |
| Console | Unit tests, 163 browser tests (site, documentation, application, real swaps on Anvil), and 4 browser tests of the Sepolia build on a Sepolia fork |

## 17. Current implementation status

| Milestone | Description | Status |
|---|---|---|
| G1 to G4 | Feasibility and gates | Passed (G1 and G3 with restrictions, `docs/feasibility/`) |
| M1 | `CurveMeter` and its differential suites | Tested |
| M2 | `AssayRegistry`, `BondVault`, `AssayRouter`, lifecycle, security review | Tested; reviewed internally |
| M3 | `AssayResolver`, ENS fork suite, review resolver setup, parent renewal | Tested; reviewed internally and by a separate model instance |
| M4.1 | Deployment scripts and review | Tested on a fork |
| M4.2 | SDK | Tested (unit and local Anvil integration) |
| F1 to F7 | Console: design system, DevStack, site, documentation, read-only screens, guarded swap, real SDK integration | Tested in a real browser on local Anvil |
| M4.4 | Sepolia deployment and demo stack | **Deployed on Sepolia** (2026-12-06): protocol, `assay.eth`, demo stack; `check()` passed |
| M4.5, M5.x | Indexer, agents | Not started |

The authoritative status, with test results, is [`docs/STATUS.md`](docs/STATUS.md).

## 18. Roadmap

1. Sepolia deployment and demo stack (M4.4), after the maintainer's approval: [`docs/RELEASE.md`](docs/RELEASE.md).
2. Reviews and operator transaction builders in the SDK.
3. Indexer and agents.

## 19. Security considerations

- No audit has been performed. Do not use this code with real value. An internal review (M2.6, [`docs/reviews/M2.6-security-review.md`](docs/reviews/M2.6-security-review.md)) found five issues, including one critical. Four are fixed with regression tests; the fifth (bounty front-running) is mitigated, with a documented residual risk. The fixes were re-reviewed internally ([`docs/reviews/M2.6-remediation-review.md`](docs/reviews/M2.6-remediation-review.md)). An internal review of the ENS integration ([`docs/reviews/M3-resolver-review.md`](docs/reviews/M3-resolver-review.md)) found two Low issues in the canonical check, both fixed. An independent review ([`docs/reviews/M3-independent-review.md`](docs/reviews/M3-independent-review.md)) found three Low issues and one informational issue, fixed and re-reviewed, and one Low issue that depends on a maintainer decision (the review resolver administrator can write any reviewer's record while it holds the role). The independent reviewer was a separate instance of the same AI model, not an external auditor.
- `CurveMeter` is derived from v4-core `Pool.sol`, licensed BUSL-1.1 until its Change Date (the earlier of 2027-06-15 or a licensor-specified date). Assay deploys it to testnets only before then (decision D-004).
- Protocol invariants I-1 to I-18 are listed in [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) section 4; each milestone names the tests that cover them.
- Measurement failures are never evidence. A violation can only come from a complete, clean measurement made by the router's own code.
- Please report vulnerabilities privately to the maintainer through GitHub rather than in a public issue.

## 20. Contribution and development guidelines

Read [`AGENTS.md`](AGENTS.md) before contributing; it applies to people and coding agents alike. In short:

- Work from a task in `docs/IMPLEMENTATION_PLAN.md` section 9 and record its state in `docs/STATUS.md`.
- Do not change frozen interfaces or decisions without a new entry in `docs/DECISIONS.md`.
- Every change to contracts comes with tests, including negative tests for every access-controlled function.
- One file per commit, with a conventional commit message. Never stage with `git add .` or `git add -A`.
- Never commit secrets, private keys or `.env` files.

## License

MIT, except `contracts/src/meter/CurveMeter.sol` (BUSL-1.1, see section 19) and the archived spike files under `research/feasibility/` derived from v4-core. Third-party code under `contracts/lib/` keeps its own licenses.
