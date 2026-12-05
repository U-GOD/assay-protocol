# Assay implementation plan

This is the authoritative technical specification and work plan for Assay v1. It is written so that an agent with no access to earlier conversations can continue the work. Read `AGENTS.md` first. Binding decisions are in `docs/DECISIONS.md` and are referenced here as D-xxx. Current state is in `docs/STATUS.md`.

Interfaces in this document are marked:

- **Frozen**: implemented and REVIEWED. Changing it needs a decision entry.
- **Specified**: to be implemented as written. Small additions are allowed; changes to semantics need a decision entry.
- **Draft**: direction agreed, details to be finalized by the milestone owner, who must update this document.

## Contents

1. Objectives and system boundaries
2. Architecture
3. Lifecycles (registration, hallmark, guarded swap, violation, bond)
4. Protocol invariants
5. Component specifications
6. Parameters
7. Testing strategy
8. Agent ownership matrix
9. Milestones and task packages
10. Sequencing, parallelism and critical path
11. Deployment and demonstration sequence
12. Risks that remain open

---

## 1. Objectives and system boundaries

### 1.1 Objectives (v1)

1. Compute an exact hook-free baseline for a Uniswap v4 swap from on-chain pool state (D-002).
2. Execute guarded single-hop swaps whose total trader cost is within a declared envelope, or which do not execute (D-003).
3. Produce on-chain violation records without an oracle or committee, only from clean and complete measurements (D-011).
4. Give each hook an ENSv2 identity in the Assay namespace with published hallmark and explicit status (D-006, D-007).
5. Back declarations with an operator bond that funds capped bounties and is otherwise burned on violation (D-012).

### 1.2 What is inside the system

- Contracts: `CurveMeter` (library), `AssayRouter`, `AssayRegistry`, `AssayResolver`, `BondVault`. A shared `PermissionedResolver` instance (the live ENS implementation, not Assay code) serves reviewer attestations.
- Off-chain: TypeScript SDK, indexer, and agents (routing, canary, reviewer) built on the SDK.

### 1.3 What is outside the system

- Uniswap v4 `PoolManager` and hooks. Assay never modifies pools or hooks.
- ENSv2 contracts (registrar, registries, Universal Resolver, UniversalHelper, PermissionedResolver implementation, reverse registrars).
- Execution paths that do not go through `AssayRouter`. Assay provides no guarantee for them.

### 1.4 Supported and unsupported behavior (v1)

| Supported | Unsupported (aborts or cannot be registered) |
|---|---|
| Single-hop swaps through `AssayRouter` | Multi-hop routes |
| ERC-20 / ERC-20 pools | Native ETH pairs (open question Q-008) |
| Exact input and exact output | Fee-on-transfer, rebasing, or otherwise non-standard tokens |
| Static and dynamic LP fees, protocol fees | Hooks that fill only part of the specified amount, and pools whose concentrated liquidity cannot fill the swap (non-conforming) |
| Hooks with any permission flags, including custom curves that fully fill, whose effect stays within the envelope relative to the pool's concentrated-liquidity baseline | Proxy or upgradeable hooks (code hash pin; detection open, Q-003) |
| Swaps within `maxSteps` and `maxCrossings` | Swaps that exceed the meter caps |
| Hook data passed through to the hook | Hookless pools (nothing to measure; use a normal router) |

---

## 2. Architecture

### 2.1 Components and responsibilities

| Component | Responsibility | Holds value | Trust level |
|---|---|---|---|
| `CurveMeter` | Pure measurement: exact hook-free amounts from PoolManager state | No | Correctness-critical |
| `AssayRouter` | Pre-swap checks, baseline, measured swap frame, envelope check, settlement, violation reporting | Transiently, during settlement | Security-critical |
| `AssayRegistry` | Hook binding, operator, code hash, hallmarks and timelock, status machine, ENSv2 `IRegistry`, `guardView` for the router | No (owns the parent ENS name token) | Security-critical |
| `BondVault` | Bond deposits, unbonding, freezing, bounty accounting, burning, claims | Yes (native ETH bonds, D-017) | Security-critical |
| `AssayResolver` | ENSIP-10 computed records from registry state; forwarding of review and agent keys | No | Integrity-critical (public truth source) |
| Review resolver | Live ENS `PermissionedResolver` proxy, one record key per reviewer | No | Low (attestations are informational) |

### 2.2 Data flow

```mermaid
flowchart LR
  Trader[Trader or routing agent] -->|swap request| Router[AssayRouter]
  Router -->|guardView hook| Registry[AssayRegistry]
  Registry -->|isBonded| Vault[BondVault]
  Router -->|quote via extsload| Meter[CurveMeter]
  Meter -->|reads| PM[Uniswap v4 PoolManager]
  Router -->|unlock, swap, settle| PM
  PM -->|callbacks| Hook[v4 hook]
  Router -->|recordViolation| Registry
  Registry -->|onViolation| Vault
  Operator[Hook operator] -->|register, proposeHallmark| Registry
  Operator -->|bond, unbond| Vault
  Reporter[Reporter] -->|claimBounty| Vault
  Client[Wallets, agents, SDK] -->|resolve name| UR[ENS Universal Resolver]
  UR -->|getResolver| Registry
  UR -->|resolve| Resolver[AssayResolver]
  Resolver -->|reads| Registry
  Resolver -->|review keys| Review[Review resolver]
```

### 2.3 Contract interactions

- `AssayRouter` calls `AssayRegistry.guardView` (view), `CurveMeter.quote` (internal library call reading PoolManager through `extsload`), `PoolManager.unlock`, `swap`, `sync`, `settle`, `take`, and on violation `AssayRegistry.recordViolation`.
- `AssayRegistry.recordViolation` updates status and calls `BondVault.onViolation`. `AssayRegistry.guardView` calls `BondVault.isBonded`.
- `BondVault` calls `AssayRegistry.operatorOf` for authorization of deposits and unbonding, and nothing else.
- `AssayResolver` reads `AssayRegistry` and forwards specific keys with `staticcall` to the review resolver and to the operator's own records resolver.
- The ENS Universal Resolver calls `AssayRegistry.getResolver` / `getSubregistry` and `AssayResolver.resolve`.

There are no other cross-contract calls. Deployment wires the addresses once; no setter can change them afterwards (constructor arguments or one-time initialization by the deployer).

### 2.4 Trust assumptions

- The Uniswap v4 PoolManager behaves as its source at the pinned commit (verified against a local deployment; equivalence with the deployed Sepolia instance is checked in M2.4).
- The ENSv2 contracts in `docs/DEPLOYMENTS.md` behave as observed in G3.
- The deployer is trusted only during deployment and one-time wiring. After wiring there is no admin.
- Hooks, tokens, traders, operators and reporters are untrusted.
- CurveMeter correctness is assumed only within D-001 scope and caps; differential evidence supports it. A meter bug could cause a false violation; this is the protocol's main residual risk (section 12).

### 2.5 Security boundaries

1. **Measured frame boundary**: only the router's own code may produce a violation result; everything that crosses the frame from the hook or PoolManager is reduced to "succeeded with this delta" or "failed".
2. **Accounting boundary**: only `BondVault` holds bonds; only `AssayRegistry` may trigger freezing, and only from `recordViolation`, which only the router may call.
3. **Declaration boundary**: only the operator may propose hallmarks; loosening is timelocked; hallmarks live in registry storage, not in any resolver the operator controls.
4. **Name boundary**: the parent ENS name is owned by `AssayRegistry`; no account can repoint its subregistry or resolver.

### 2.6 ENS integration

- Namespace: one `.eth` parent name (label chosen at deployment, `assay` if available) registered through the live `ETHRegistrar` with owner, subregistry and resolver set to Assay contracts (D-009).
- Hook names: `<label>.<parent>.eth`, leaves in `AssayRegistry` (D-006).
- Records: computed by `AssayResolver` (section 5.5). Explicit status, never a null resolver (D-007).
- Canonical check for clients: `AssayResolver.canonicalHook(name)` (one on-chain call, D-024), or off-chain `UniversalHelper.findParentRegistry(name) == AssayRegistry`, `AssayRegistry.hookOfLabel(label) == addr(name)`. Decide on `assay.guardable`, not on `assay.status` alone.
- Labels are first come, first served (D-019). A label is not proof of affiliation or authenticity; identity is the full ENS name plus the registered hook address. The SDK (5.7) and any interface (M5.5) must state this and show the hook address and the canonical-check result next to every name.
- Reviewers: shared live `PermissionedResolver` proxy; each reviewer gets `setText` rights on `assay.review.<reviewerId>` through `grantSetterRoles`.
- Agent records (ENSIP-25 `agent-registration[...]`, ENSIP-26 `agent-context`, `agent-endpoint[...]`, ENSIP-28 `accounts[...]`, ENSIP-31 `payment-preference`): served from the operator's own records resolver through forwarding. Assay does not validate their content.
- Reverse names: optional, display-only (D-013).

---

## 3. Lifecycles

### 3.1 Hook registration

1. Operator deploys the hook (Assay is not involved in deployment).
2. Operator calls `AssayRegistry.register(label, hook, hallmark, recordsResolver)`. Checks: hook address carries none of the rejected v4 permission bits 3, 1, 0 (D-023; checked first, before any state is written), label syntax, label unused, hook unregistered, hook has code, caller is a namer of the hook (D-010), hallmark valid. Effects: binding stored, operator recorded, code hash pinned, status `Registered`.
3. Operator deposits a bond into `BondVault` (`bond(hook)`, payable).
4. Operator calls `AssayRegistry.activate(hook)`: requires status `Registered` and `BondVault.isBonded(hook)`; status becomes `Active`.

### 3.2 Hallmark changes

`proposeHallmark(hook, newHallmark)` by the operator only, allowed in `Registered`, `Active` and `Suspended`. Tightening (every field less than or equal to the active value) applies immediately and cancels a pending loosening; anything else becomes pending with `eta = now + HALLMARK_TIMELOCK`. `activeHallmark(hook)` returns the pending value once `block.timestamp >= eta` (D-016).

### 3.3 Guarded swap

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
  G-->>R: status, hallmark, codeHash match, bonded
  R->>P: unlock(data)
  P->>R: unlockCallback(data)
  R->>M: quote(state, maxLpFee, caps)
  M-->>R: baseline (or revert: non-conforming)
  R->>R: this.measuredHop(baseline, params)
  R->>P: swap(key, params, hookData)
  P->>H: beforeSwap / afterSwap
  H-->>P: fee override, deltas
  P-->>R: BalanceDelta
  alt within envelope and full fill
    R-->>R: return delta
    R->>P: sync, transferFrom trader, settle, take to recipient
    R-->>T: Executed, amounts
  else envelope breached (clean measurement)
    R-->>R: revert AssayViolation(evidence), swap state rolled back
    R->>G: recordViolation(hook, reporter, evidence)
    G->>G: status Suspended, strikes += 1
    G->>Vault: onViolation(hook, reporter)
    R-->>T: ViolationRecorded, no tokens moved
  else any other failure
    R-->>T: revert (non-conforming), nothing recorded
  end
```

Order of checks in the router (outer frame):

1. `deadline >= block.timestamp`; `amountSpecified != 0`; currencies are not native (D-001).
2. `guardView(hook)`: status `Active`, code hash matches, bonded. Otherwise revert `HookNotGuardable(reason)`.
2a. Pool scope (M2.6 F-01): if the pool's LP fee is static and greater than `hallmark.maxLpFeePips`, revert `NonConforming(PoolFeeAboveHallmark)`. Pool creation is permissionless, so a static fee is chosen by whoever created the pool, not by the hook. Dynamic fees can only be set by the hook and remain measured.
3. Inside `unlockCallback`: compute the baseline with `CurveMeter.quote(manager, key.toId(), tickSpacing, zeroForOne, amountSpecified, sqrtPriceLimitX96, hallmark.maxLpFeePips, MAX_STEPS, MAX_CROSSINGS)`. Revert of the meter, or `fullFill == false`, means non-conforming: revert `NonConforming(reason)`.
4. Call `this.measuredHop(...)` with a low-level call that copies at most `MAX_RETURN_BYTES` of return data.
5. Interpret the result: success means a valid, within-envelope delta. A revert whose data begins with the `AssayViolation` selector and has the exact expected length is a violation. Any other revert is non-conforming.

Inside `measuredHop` (only callable by the router itself during its own unlock):

1. `PoolManager.swap(key, params, hookData)`. If it reverts, revert `SwapFailed()` (the inner revert data is discarded).
2. Check full fill on the specified side: the specified-currency delta equals `amountSpecified`. Otherwise revert `SwapFailed()` (not a violation: partial fills are non-conforming).
3. Envelope check (D-003). If violated, revert `AssayViolation(evidence)`. Else return the delta.
4. No external calls after step 1 except reads of PoolManager state.

Settlement (outer frame, only after a successful measured hop): for the currency the router owes, `sync`, `transferFrom(trader, PoolManager, amount)`, `settle`; for the currency it receives, `take(currency, recipient, amount)`. Then check the trader's own limit (`minAmountOut` for exact input, `maxAmountIn` for exact output); if it fails, revert the whole transaction.

### 3.4 Violation and evidence

Evidence emitted and passed to the registry:

```
struct ViolationEvidence {
  PoolId  poolId;
  address hook;
  bool    zeroForOne;
  int256  amountSpecified;
  uint160 sqrtPriceLimitX96;
  bytes32 hookDataHash;
  uint32  hallmarkVersion;
  uint24  maxLpFeePips;
  uint16  maxExtraBps;
  uint256 baselineAmount;   // baseline out (exact input) or in (exact output)
  uint256 actualAmount;     // actual out or in
  uint256 boundAmount;      // floor/ceil bound from D-003
  uint32  meterVersion;
}
```

Reproduction: an archive node trace of the violation transaction reproduces the pre-swap state; the baseline is deterministic given that state. Recording (`recordViolation`) sets status `Suspended`, increments `strikes`, and calls `BondVault.onViolation`, which freezes the bond and queues the bounty. If `recordViolation` reverts, the router emits `ViolationRecordingFailed(hook, evidenceHash)` and still returns without moving tokens.

### 3.5 Bond lifecycle

```mermaid
stateDiagram-v2
  [*] --> Empty
  Empty --> Bonded: bond() by operator, amount >= MIN_BOND
  Bonded --> Bonded: bond() top-up
  Bonded --> Unbonding: beginUnbond() by operator
  Unbonding --> Bonded: cancelUnbond()
  Unbonding --> Empty: withdraw() after UNBOND_DELAY
  Bonded --> Frozen: onViolation() via registry
  Unbonding --> Frozen: onViolation() via registry
  Frozen --> Settled: settle() after BOUNTY_DELAY, bounty credited, remainder burned
  Settled --> Empty
```

A bond in `Unbonding` keeps counting toward `isBonded`, and can still be frozen, until `unbondingAt + UNBOND_DELAY`; from that moment it is withdrawable and no longer counts (D-021, M2.6 F-03). Starting or cancelling unbonding therefore changes neither guardability nor reportability. Until M2.6 an unbonding bond stopped counting at once, which let an operator dodge a pending report.

### 3.6 Status machine

```mermaid
stateDiagram-v2
  [*] --> None
  None --> Registered: register()
  Registered --> Active: activate() with bond
  Active --> Suspended: recordViolation() by router
  Suspended --> Registered: reinstate() after REINSTATE_DELAY, strikes < MAX_STRIKES
  Suspended --> Revoked: strikes reach MAX_STRIKES
  Registered --> Revoked: retire() by operator
  Active --> Revoked: retire() by operator
```

`Revoked` is terminal. A revoked hook's label stays bound (the name keeps resolving with `status=revoked`), so the label can never be reused for a different hook.

---

## 4. Protocol invariants

Each invariant names the tests that must cover it.

| ID | Invariant | Covered by |
|---|---|---|
| I-1 | For any supported swap, `CurveMeter.quote` returns exactly the amounts the PoolManager returns for the same state, fee and parameters, or reverts in exactly the cases the PoolManager reverts (excluding cap reverts, which are meter-only). | M1.2 differential suite |
| I-2 | The meter never exceeds `maxSteps` loop iterations or `maxCrossings` initialized-tick crossings; exceeding either reverts with its dedicated error. | M1.2 bounds tests |
| I-3 | A guarded swap either settles with trader cost within the envelope and the trader's own limit, or moves no tokens. | M2.3 invariant and adversarial tests |
| I-4 | A violation is recorded only under the conditions of D-011. No hook revert, out-of-gas, cap, partial fill or malformed return data can produce one. | M2.3 adversarial tests |
| I-5 | After every `unlock` the router started, PoolManager currency deltas for the router are zero. | M2.3 invariant tests |
| I-6 | Only the router can call `recordViolation`; only the registry can call `BondVault.onViolation`. | M2.1, M2.2 negative tests |
| I-7 | Only the operator can propose hallmarks, activate, reinstate or retire; only a namer can register. | M2.1 negative tests |
| I-8 | A loosening never becomes active before its `eta`; a tightening is active immediately. | M2.1 fuzz tests |
| I-9 | `BondVault` balance equals the sum of all bonded, unbonding and frozen amounts, plus unclaimed bounties, plus the burned amount, which stays locked in the vault (draft burn mechanism, Q-009). | M2.2 invariant tests |
| I-10 | A frozen bond can never be withdrawn by the operator; at most `BOUNTY_BPS` of it is paid to reporters; the rest is burned. | M2.2 tests |
| I-11 | A hook's pinned code hash is checked on every guarded swap; a mismatch makes the hook unguardable. | M2.1, M2.3 tests |
| I-12 | A registered label resolves to `AssayResolver` in every status; suspended and revoked hooks publish no hallmark. | M3.1, M3.3 fork tests |
| I-13 | `AssayResolver` returns Assay records only for exact `<label>.<parent>.eth` names bound in the registry, and only when the calldata node equals the namehash of the name. | M3.1 tests |
| I-14 | No address, including the deployer, can change wiring (router, registry, vault, resolver, parent name subregistry/resolver) after deployment. | M2.1, M2.2, M3.3 tests |
| I-15 | A guarded swap on a pool whose static LP fee exceeds the hallmark never records a violation; no pool configuration a third party can choose records a violation against a hook that takes nothing and sets no fee. | M2.6 remediation tests (`AssayRouterRemediationTest`) |
| I-16 | A bond counts toward `isBonded` exactly while it is at least `MIN_BOND`, not frozen and not withdrawable; `beginUnbond` and `cancelUnbond` never change `isBonded` at the time of the call. | M2.2 invariant, M2.6 remediation tests |
| I-17 | No hook whose address carries v4 permission bit 3 (beforeSwapReturnDelta), 1 or 0 (liquidity return deltas) ever has a registry record, an operator, a bond, an Active status or a recorded violation (D-023). | `AssayRegistryHookScopeTest`, `AssayRouterHookScopeTest`, `M26RemediationRouterReview.test_N01_*` |
| I-18 | Every record `AssayResolver` serves is computed from registry and vault state at read time; no address can write one, and no operator-chosen contract is ever consulted for an `assay.` key. | `AssayResolverTest`, `AssayEnsForkTest` |

---

## 5. Component specifications

### 5.1 CurveMeter (`contracts/src/meter/CurveMeter.sol`)

Status: **Specified**, implemented in M1.1.

- Purpose: exact hook-free baseline (D-002) with bounded work (D-005).
- Form: Solidity `library` with `internal view` functions; license BUSL-1.1 (D-004).
- Public surface:

```
struct Quote {
  int128 amount0;     // caller delta in currency0 (negative: owed by caller)
  int128 amount1;     // caller delta in currency1
  uint24 swapFee;     // combined LP + protocol fee used, in pips
  uint32 steps;       // loop iterations executed
  uint32 crossings;   // initialized ticks crossed
  bool   fullFill;    // amountSpecified fully consumed
}

function quote(
  IPoolManager manager, PoolId id, int24 tickSpacing,
  bool zeroForOne, int256 amountSpecified, uint160 sqrtPriceLimitX96,
  uint24 lpFee, uint32 maxSteps, uint32 maxCrossings
) internal view returns (Quote memory)
```

- Errors: `AmountSpecifiedZero`, `InvalidCaps`, `InvalidLpFee(uint24)`, `PoolNotInitialized`, `PriceLimitAlreadyExceeded(uint160,uint160)`, `PriceLimitOutOfBounds(uint160)`, `InvalidFeeForExactOut()`, `StepLimitExceeded(uint32)`, `CrossingLimitExceeded(uint32)`.
- State read: `getSlot0`, `getLiquidity`, `getTickBitmap`, `getTickLiquidity` from v4-core `StateLibrary`.
- Failure behavior: reverts; callers treat any revert as non-conforming.
- Security: pure function of state; must match `Pool.swap` exactly. Any deviation is a protocol-critical bug.
- Tests: M1.2.

### 5.2 AssayRegistry (`contracts/src/registry/AssayRegistry.sol`)

Status: **Specified and implemented** (M2.1, TESTED). Interfaces: `contracts/src/interfaces/IAssayRegistry.sol`, `IENSv2Registry.sol`, `IBondVault.sol`. Implementation notes: `statusOf(hook)` was added as a cheap status read; `register` requires `initialize` to have run; `setRecordsResolver` rejects the Assay resolver and the registry itself (forwarding would recurse); `onERC1155Received` and `onERC1155BatchReceived` accept only the `.eth` registry; `guardView` queries the vault only for registered hooks. The namer rule copies ENSv2 `AccountNamerLib.isNamer` at `0f10caf` exactly.

Storage:

```
enum Status { None, Registered, Active, Suspended, Revoked }

struct Hallmark {
  uint24 maxLpFeePips;      // <= 1_000_000
  uint16 maxExtraBps0to1;   // <= 10_000
  uint16 maxExtraBps1to0;   // <= 10_000
  uint32 version;           // assigned by the registry
}

struct HookRecord {
  string   label;
  address  operator;
  bytes32  codeHash;
  Status   status;
  uint8    strikes;
  uint64   suspendedAt;
  address  recordsResolver;  // operator's resolver for agent records; may be zero
  Hallmark active;
  Hallmark pending;
  uint64   eta;              // 0 when no pending loosening
}
```

Functions (operator-facing):

- `register(string label, address hook, Hallmark h, address recordsResolver)`: namer only (D-010). Reverts `UnsupportedHookPermissions(uint160 rejectedFlags)` if `uint160(hook) & REJECTED_HOOK_FLAGS != 0`, where `REJECTED_HOOK_FLAGS` (public constant, `0xB`) is `Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG | Hooks.AFTER_ADD_LIQUIDITY_RETURNS_DELTA_FLAG | Hooks.AFTER_REMOVE_LIQUIDITY_RETURNS_DELTA_FLAG` from the pinned v4-core (D-023).
- `activate(address hook)`: operator; requires `Registered` and bonded.
- `proposeHallmark(address hook, Hallmark h)`: operator; D-016.
- `setRecordsResolver(address hook, address r)`: operator.
- `reinstate(address hook)`: operator; requires `Suspended`, `block.timestamp >= suspendedAt + REINSTATE_DELAY`, `strikes < MAX_STRIKES`; status becomes `Registered` (the operator must re-bond and `activate`).
- `retire(address hook)`: operator; status `Revoked`.

Functions (protocol):

- `recordViolation(address hook, address reporter, bytes32 evidenceHash)`: router only; requires `Active`; sets `Suspended`, `suspendedAt`, `strikes += 1` (and `Revoked` if `strikes == MAX_STRIKES`), calls `vault.onViolation(hook, reporter)`. Emits `ViolationRecorded`.

Views:

- `guardView(address hook) returns (Status status, Hallmark memory hallmark, bool codeMatches, bool bonded)`.
- `activeHallmark(address hook)`, `pendingHallmark(address hook) returns (Hallmark, uint64 eta)`, `record(address hook)`, `hookOfLabel(bytes32 labelHash)`, `isNamer(address account, address namer)`.
- ENSv2 `IRegistry`: `getSubregistry(string) returns (address)` always zero; `getResolver(string label)` returns the resolver for any bound label in every status (D-007, I-12), zero for unbound labels; `getParent() returns (address parent, string label)`.
- `supportsInterface`, `onERC1155Received` (accept only from the `.eth` registry).

Wiring: constructor takes the `.eth` registry address and the deployer; one-time `initialize(parentLabel, resolver, router, vault)` callable by the deployer once. No other privileged function (I-14).

Label rules: 1 to 63 bytes of `[a-z0-9-]`, not starting or ending with `-`.

Events: `HookRegistered`, `HookActivated`, `HallmarkActivated`, `HallmarkQueued`, `ViolationRecorded`, `HookReinstated`, `HookRetired`, `HookRevoked`, `RecordsResolverSet`.

Open: Q-003 proxy detection; Q-002 parent renewal.

### 5.3 BondVault (`contracts/src/vault/BondVault.sol`)

Status: **Implemented and tested** (M2.2, 2026-12-04). Asset: native ETH (D-017).

```
struct Bond {
  uint128 amount;
  uint64  unbondingAt;   // 0 if not unbonding
  uint64  frozenAt;      // 0 if not frozen
  address reporter;      // set when frozen
}
```

- `bond(address hook) payable`: operator only (via `registry.operatorOf(hook)`); not frozen; cancels nothing.
- `beginUnbond(address hook)`, `cancelUnbond(address hook)`, `withdraw(address hook)` after `UNBOND_DELAY`: operator only; not frozen.
- `onViolation(address hook, address reporter)`: registry only; freezes the whole bond (bonded or unbonding).
- `settle(address hook)`: anyone, after `frozenAt + BOUNTY_DELAY`: credits `amount * BOUNTY_BPS / 10_000` to `claimable[reporter]`, burns the remainder, and resets the bond. Draft burn mechanism: add the remainder to a `burned` counter and leave the ETH permanently locked in the vault, which has no function that can move it (open question Q-009).
- `claim()`: pull payment of `claimable[msg.sender]`. `claimTo(address to)`: the same, paid to `to` (M2.6 F-05). Event `Claimed(account, to, amount)`.
- `isBonded(address hook) returns (bool)`: `amount >= MIN_BOND && frozenAt == 0 && (unbondingAt == 0 || block.timestamp < unbondingAt + UNBOND_DELAY)` (D-021).
- Reentrancy: all external value transfers are pull-based (`claim`, `withdraw`), checks-effects-interactions, plus a reentrancy guard on both.

Implementation choices within this specification (M2.2):

- `bond` requires the resulting total to be at least `MIN_BOND` (the `Empty --> Bonded` transition); a top-up while unbonding keeps the bond unbonding.
- `cancelUnbond` clears `unbondingAt`, so a later `beginUnbond` restarts the full delay.
- `onViolation` never reverts for the registry: a bond that is empty or already frozen is left unchanged (neither is reachable through the registry). A revert there would stop the registry recording the violation.
- `settle` with a zero reporter (not produced by the router) credits no bounty and burns the whole bond.
- `withdraw`, `claim` and `bond` share one transient-storage reentrancy lock; `settle` and the violation path move no value.
- Views: `bondOf`, `claimable`, `burned`, `totalBonded`, `totalClaimable`.

Open: Q-009 burn mechanism (lock in vault, implemented as the draft, versus send to a burn address); Q-010 fault-proof voiding of bounties (optional milestone M2.7).

### 5.4 AssayRouter (`contracts/src/router/AssayRouter.sol`)

Status: **Specified and implemented** (M2.3, TESTED against `MockBondVault`). Interface: `contracts/src/interfaces/IAssayRouter.sol`.

```
struct GuardedSwap {
  PoolKey key;
  bool    zeroForOne;
  int256  amountSpecified;      // < 0 exact input, > 0 exact output
  uint160 sqrtPriceLimitX96;
  uint256 limitAmount;          // minAmountOut (exact input) or maxAmountIn (exact output)
  address recipient;
  uint256 deadline;
  bytes   hookData;
  address reporter;             // bounty recipient on a violation; zero means msg.sender (D-022)
}

enum Outcome { Executed, ViolationRecorded }
enum GuardFailure { NotActive, CodeHashMismatch, NotBonded }
enum NonConformity { BaselinePartialFill, SwapFailed, ActualPartialFill, UnexpectedFailure, PoolFeeAboveHallmark }

constructor(IPoolManager manager, IAssayRegistry registry, uint32 maxSteps, uint32 maxCrossings) // caps non-zero
function swap(GuardedSwap calldata p) external returns (Outcome outcome, uint256 amountIn, uint256 amountOut, uint256 inputRefund);
// amountIn: input paid by the trader; amountOut: output delivered; inputRefund: input currency delivered to the
// recipient when the hook pays more than the whole input of an exact-output swap (then amountIn is 0) (M2.6 F-04)
function unlockCallback(bytes calldata data) external returns (bytes memory);   // PoolManager only
function measuredHop(PoolKey key, SwapParams params, bytes hookData,
                     uint256 baselineAmount, uint256 boundAmount) external returns (BalanceDelta); // self only
```

Rules: section 3.3, with these implementation details:

- `measuredHop` wraps `PoolManager.swap` in `try`/`catch` without a parameter, so hook-controlled revert data is never copied by the router; every swap failure becomes `MeasuredSwapFailed`. A full-fill mismatch becomes `MeasuredPartialFill`. An envelope breach becomes `AssayViolation(baselineAmount, actualAmount, boundAmount)`.
- The outer frame copies at most `MAX_RETURN_BYTES` (256) of the measured frame's return data. It records a violation only for a payload of exactly 100 bytes with the `AssayViolation` selector whose baseline and bound equal the values it passed in.
- A `CurveMeter` revert (caps, price limit, fee) propagates unchanged and reverts the transaction; no wrapping is needed because nothing is recorded.
- Violation recording happens after `unlock` returns, through `try registry.recordViolation(...)`; on failure the router emits `ViolationRecordingFailed` and still returns `ViolationRecorded` with no tokens moved.
- Token pull: `SafeTransferLib.safeTransferFrom` from `msg.sender` (trader approves the router). Permit2 is deferred (M2.8, optional). The reporter of a violation is `msg.sender`.

Errors: `DeadlineExpired`, `ZeroAmount`, `UnsupportedCurrency`, `InvalidRecipient`, `InvalidCaps`, `HookNotGuardable(GuardFailure)`, `NonConforming(NonConformity)`, `LimitNotMet(amount, limit)`, `NotPoolManager`, `NotSelf`, and the measured-frame errors `AssayViolation`, `MeasuredSwapFailed`, `MeasuredPartialFill`.

Events: `GuardedSwapExecuted(poolId, hook, trader, amountIn, amountOut, inputRefund, baselineAmount)`, `ViolationDetected(poolId, hook, reporter, evidenceHash, evidence)` (reporter is the bounty recipient), `ViolationRecordingFailed(hook, evidenceHash)`.

Custom-curve hooks: a hook that replaces the curve through a `beforeSwap` return delta and fully fills is measured against the pool's concentrated-liquidity baseline like any other hook (test `test_customCurve_*`). If the pool has no concentrated liquidity able to fill the swap, the baseline is a partial fill and the swap is non-conforming.

Open: cap values (D-018, Proposed; confirmed in M2.4).

### 5.5 AssayResolver (`contracts/src/registry/AssayResolver.sol`)

Status: **Implemented** in M3.1 (`contracts/src/registry/AssayResolver.sol`), details in D-024; reviewed by the implementing agent (`docs/reviews/M3-resolver-review.md`) and independently (`docs/reviews/M3-independent-review.md`, fixes reviewed again). Constructor `(AssayRegistry registry, IENSv2Registry rootRegistry, address reviewResolver)`; no owner, no setter.

- `resolve(bytes name, bytes data) returns (bytes)` (ENSIP-10, interface `0x9061b923`). Reverts `NodeMismatch` if the node in `data` is not the namehash of `name`.
- Records for a bound hook name `<label>.<parent>.eth`:

| Selector | Key | Value |
|---|---|---|
| `addr(bytes32)` | | hook address (every status) |
| `addr(bytes32,uint256)` | coin type 60 | hook address bytes; empty otherwise |
| `text(bytes32,string)` | `assay.status` | `registered`, `active`, `suspended`, `revoked` |
| | `assay.hallmark` | `v<version>;maxLpFeePips=<n>;maxExtraBps0to1=<n>;maxExtraBps1to0=<n>` if Active, else empty |
| | `assay.pending` | same format plus `;eta=<unix>` if Active and a loosening is pending, else empty |
| | `assay.hook`, `assay.operator` | lowercase hex address |
| | `assay.codehash` | `0x`-prefixed hex |
| | `assay.strikes` | decimal |
| | `assay.bond` | decimal wei of the bond while it counts (`isBonded`), else `0` |
| | `assay.guardable` | `true` if Active, code hash matches and bond counts (the router's precondition), else `false` |
| | `assay.revocation` | `retired` or `violations` if revoked, else empty |
| | `assay.review.<id>` | forwarded to the review resolver |
| | any other `assay.` key | empty |
| | any other key | forwarded to the hook's `recordsResolver` if set (ENSIP-10 `resolve`, then `text`), else empty; never for keys starting with `assay.` in any casing |
| `data(bytes32,string)` (ENSIP-24) | `assay.hallmark` | `abi.encode(Hallmark)` if Active, else empty |

- Parent name: `text(description)` only; no Assay records.
- Any other name (unbound sibling, deeper name): empty results, never forwarded.
- Forwarding uses `staticcall` with 300,000 gas, at most 4,096 return bytes and a validated string encoding; failures return empty values. `assay.review.<id>` is forwarded only if the name has its own record in the review resolver (`getRecordId`), never from its default record.
- Other record types revert `UnsupportedSelector`; malformed names revert `InvalidName`.
- `canonicalHook(bytes name) returns (address hook, Status status)`: nonzero only for an exact bound hook name while the ENS root routes `eth` to the registry's `.eth` registry, that registry routes the parent to this registry and resolver, `AssayRegistry` owns the parent token, and it is the only holder of the parent's routing roles; any ENS revert or malformed answer counts as not canonical (D-024).

### 5.6 Review resolver

Status: **Implemented** in M3.2 (`contracts/script/SetupReviewResolver.s.sol`, library `ReviewResolverSetup`): the code hash of the implementation is checked first; no account receives `ROLE_UPGRADE`, so the proxy cannot be upgraded; reviewer ids are 1 to 32 bytes of `[a-z0-9-]`, unique. Must be deployed before `AssayResolver`, which takes its address at construction. A proxy of the live `PermissionedResolver` implementation (`docs/DEPLOYMENTS.md`). The deployer is initial admin with `ROLE_SET_TEXT_ADMIN`; each reviewer is granted `setText` for `assay.review.<reviewerId>` via `grantSetterRoles`. After onboarding the initial reviewers, the admin role is either kept by the maintainer (documented) or renounced; decision recorded in M3.2.

### 5.7 SDK (`sdk/`)

Status: **Draft**, M4.2 and M4.3. TypeScript, viem.

- `addresses.ts`: generated from `docs/DEPLOYMENTS.md` plus Assay deployment output.
- `canonical.ts`: `isCanonicalHookName(client, name) -> {ok, hook, reason}` using `UniversalHelper.findParentRegistry`, `hookOfLabel`, and `addr`.
- `registry.ts`: typed reads (`guardView`, `record`, hallmarks).
- `quote.ts`: TypeScript port of CurveMeter for off-chain worst-case quotes, differential-tested against on-chain `CurveMeter` via a test harness contract.
- `router.ts`: build and simulate `AssayRouter.swap`, decode outcomes and violation evidence.

### 5.8 Indexer (`indexer/`)

Status: **Draft**, M4.5. Consumes registry, vault and router events; stores hooks, hallmark history, statuses, violations with evidence, guarded swap statistics per hook. Technology chosen by the milestone owner (a small viem log poller writing SQLite is sufficient for v1); must document reorg handling.

### 5.9 Agent-facing interfaces

Status: **Draft**, milestones M5.x. Agents use only the SDK. Each agent has an ENS name under a separate agents namespace (stock ENS registry and resolver), with ENSIP-26 records. Routing agent: ranks pools by guaranteed worst case and executes through `AssayRouter`. Canary agent: probes registered hooks with small guarded swaps; a recorded violation earns the bounty. Reviewer agent: writes its own `assay.review.<id>` key. MCP server exposes `assay_inspect`, `assay_quote_worst_case`, `assay_swap`. None of these may require privileges in the contracts.

---

## 6. Parameters

| Name | Value | Status |
|---|---|---|
| `HALLMARK_TIMELOCK` | 2 days | Specified |
| `REINSTATE_DELAY` | 2 days | Specified |
| `MAX_STRIKES` | 3 | Specified |
| `MIN_BOND` | 0.05 ether (testnet) | Implemented, constructor argument |
| `UNBOND_DELAY` | 3 days (must be >= `HALLMARK_TIMELOCK`) | Implemented |
| `BOUNTY_DELAY` | 1 day | Implemented |
| `BOUNTY_BPS` | 2000 (20%) | Implemented |
| `MAX_STEPS` | 256 (constructor argument) | Final, D-018 (G4 record) |
| `MAX_CROSSINGS` | 64 (constructor argument) | Final, D-018 (G4 record) |
| `MAX_RETURN_BYTES` | 256 (router constant) | Implemented |
| `METER_VERSION` | 1 | Specified |

---

## 7. Testing strategy

- Location: `contracts/test/<component>/`. Shared helpers in `contracts/test/utils/`.
- Profiles in `contracts/foundry.toml`: `default` (fast; differential suite runs a few hundred cases), `deep` (long campaigns, 100k cases), `ci` (as default plus fork tests when `SEPOLIA_RPC_URL` is set).
- Differential: CurveMeter versus a real PoolManager deployed from the pinned commit (M1.2), and versus the deployed Sepolia PoolManager on a fork (M2.4). SDK meter port versus CurveMeter (M4.3).
- Negative controls: every differential suite must include perturbation tests proving it detects errors (wrong fee, state changed between quote and swap, wrong protocol fee).
- Adversarial fixtures (M2.3a): `BaitHook` (honest under quote, takes a fee via afterSwap return delta), `FeeSpikeHook` (dynamic fee above declared max), `InHookSandwichHook` (swaps its own pool in `beforeSwap` and back in `afterSwap`), `GasBurnerHook`, `ReturnBombHook` (reverts with huge data), `FakeViolationHook` (reverts with data that mimics `AssayViolation`), `PartialFillHook` (front-runs the trader to just short of the price limit, forcing a partial fill), `CustomCurveHook` (replaces the curve via a `beforeSwap` return delta), `ReentrantHook` (re-enters every router entry point), `ReentrantToken` (re-enters during settlement). `FeeSpikeHook` and `HonestDynamicFeeHook` are both covered by `contracts/test/utils/FeeOnlyHook.sol` with different override fees.
- Invariants (Foundry `invariant_`): I-3, I-5, I-9, I-10.
- Fork: G3 suite ported to production contracts (M3.3); deployed PoolManager equivalence (M2.4).
- Gas: `forge snapshot` for guarded swap paths; records in `docs/STATUS.md` (M2.4).

---

## 8. Agent ownership matrix

| Workstream | Primary agent | Supporting agent | Dependencies | Verification |
|---|---|---|---|---|
| Architecture, decisions, specifications | Claude Code | none | none | maintainer |
| Foundry scaffold and dependency pinning (M0.2) | Claude Code | none | none | build passes |
| CurveMeter and differential suite (M1.1, M1.2) | Claude Code | none | M0.2 | differential + controls |
| Meter coverage extension (M1.3) | Cursor | Claude Code review | M1.2 | Claude review |
| AssayRegistry (M2.1) | Claude Code | none | M0.2 | unit, fuzz, negative tests |
| BondVault (M2.2) | Claude Code | none | M2.1 interfaces | invariant tests |
| Adversarial hook fixtures (M2.3a) | Claude Code (reassigned 2026-12-04: on the G2 critical path) | none | M1.2, fixture specs in section 7 | G2 suite |
| AssayRouter and G2 gate (M2.3) | Claude Code | none | M1.2, M2.1, M2.3a (M2.2 replaced by `MockBondVault` until M2.5) | adversarial + boundary fuzz |
| Gas characterization, caps, deployed-PM equivalence (M2.4) | Claude Code | Cursor (scripts) | M2.3 | fork tests, snapshots |
| Phase 2 security review (M2.6) | Claude Code | DeepSeek (independent spec check) | M2.5 | contract-audit checklist |
| AssayResolver (M3.1) | Claude Code | none | M2.1 | unit tests |
| Review resolver setup (M3.2) | Cursor | Claude Code review | M3.1 | fork tests |
| ENS fork suite (M3.3) | Cursor | Claude Code review | M3.1, M3.2 | fork tests |
| Parent renewal investigation (M3.4) | Claude Code | none | none | written finding + test |
| CI workflow (M0.3) | Cursor | none | M0.2 | workflow runs |
| Deployment checker script (M0.4) | Cursor | none | M0.2 | fork run |
| Deployment scripts (M4.1) | Cursor | Claude Code review | M2.5, M3.1 | fork dry run |
| SDK (M4.2, M4.3) | Cursor | Claude Code review of quote port | M2.5, M3.1 | vitest + differential |
| Live Sepolia deployment (M4.4) | Cursor executes | Claude Code verifies | M4.1, maintainer approval | on-chain checks |
| Indexer (M4.5) | Cursor | none | M4.2 | integration test |
| Agents and MCP (M5.1 to M5.4) | Cursor | DeepSeek (docs) | M4.2, M4.4 | live demo |
| Console (M5.5) | Cursor | none | M4.5 | frontend-evidence skill |
| Documentation, examples, glossary (DS tasks) | DeepSeek | Claude Code spot check | frozen interfaces | review |
| Submission material (M5.6) | DeepSeek drafts | Claude Code verifies claims | M5.x | maintainer |

---

## 9. Milestones and task packages

Each milestone lists: phase, owner, complexity (L/M/H), dependencies, files, requirements, invariants, tests, acceptance criteria, deliverables, handoff notes. "Do not change" lists decisions the owner must preserve.

### Phase 0: Foundation

#### M0.1 Repository documentation
- Owner: Claude Code. Complexity: M. Dependencies: none.
- Files: `AGENTS.md`, `CLAUDE.md`, `README.md`, `.hackathonos/project-context.md`, `docs/*`, `research/feasibility/*`.
- Acceptance: documents exist, consistent with each other and with D-001 to D-017; one commit per file.

#### M0.2 Foundry scaffold
- Owner: Claude Code. Complexity: L. Dependencies: M0.1.
- Files: `.gitmodules`, `contracts/lib/v4-core` (submodule at `bea7f6d`), `contracts/foundry.toml` (remappings are kept in this file, not in a separate `remappings.txt`).
- Requirements: settings per D-015; profiles `default`, `deep`, `ci`; `fs_permissions` none beyond defaults.
- Acceptance: `forge build` succeeds in `contracts/` after `git submodule update --init --recursive`.

#### M0.3 CI workflow (task package for Cursor)
- Owner: Cursor. Complexity: L. Dependencies: M0.2.
- Objective: GitHub Actions workflow that checks out submodules recursively, installs Foundry, runs `forge build` and `forge test` (default profile) in `contracts/`.
- Files: `.github/workflows/contracts.yml` (create).
- Scope: do not add fork tests to CI unless a `SEPOLIA_RPC_URL` secret exists; skip them otherwise.
- Acceptance: workflow file is valid YAML; documented in `README.md` development section by a separate commit; the maintainer confirms the first run.
- Do not change: compiler settings in `contracts/foundry.toml`.

#### M0.4 Deployment checker (task package for Cursor)
- Owner: Cursor. Complexity: L. Dependencies: M0.2.
- Objective: a Foundry script that, against an RPC, asserts each address in `docs/DEPLOYMENTS.md` has the recorded code hash and logs mismatches.
- Files: `contracts/script/CheckDeployments.s.sol` (create).
- Acceptance: `forge script script/CheckDeployments.s.sol --fork-url $SEPOLIA_RPC_URL` passes at the current block; a deliberately wrong hash makes it fail (shown in the handoff note, not committed).
- Do not change: `docs/DEPLOYMENTS.md` values (report discrepancies as an open question).

### Phase 1: Measurement

#### M1.1 CurveMeter
- Owner: Claude Code. Complexity: H. Dependencies: M0.2.
- Files: `contracts/src/meter/CurveMeter.sol`.
- Requirements: section 5.1; D-002, D-004, D-005. Mirror `Pool.swap` amount logic line for line; port `nextInitializedTickWithinOneWord` to `extsload` reads; mandatory non-zero caps; revert on `amountSpecified == 0` and on an uninitialized pool.
- Invariants: I-1, I-2.
- Acceptance: compiles; M1.2 passes.

#### M1.2 CurveMeter differential suite
- Owner: Claude Code. Complexity: H. Dependencies: M1.1.
- Files: `contracts/test/utils/MeterHarness.sol`, `contracts/test/utils/SwapExecutor.sol`, `contracts/test/utils/FeeOnlyHook.sol`, `contracts/test/meter/CurveMeterDifferential.t.sol`, `contracts/test/meter/CurveMeterBounds.t.sol`.
- Requirements: methodology of G1 (exact `int128` comparison against a real PoolManager swap, executor that returns the swap delta unchanged, sequences of swaps, all fee modes); deterministic cases; seeded random campaign with case count from `ASSAY_DIFF_CASES` (default small, `deep` profile 100k); negative controls by perturbation (no mutant code in `src/`); bounds tests for both caps, zero amount, invalid fee, uninitialized pool; out-of-gas and cap failures counted separately from mismatches.
- Acceptance: default profile passes; a recorded `deep` run of at least 20,000 cases with zero mismatches (100k campaign already recorded in G1 for the spike; the production meter must reproduce at least 20k before REVIEWED).
- Handoff: record commands, counts and wall time in `docs/STATUS.md`.

#### M1.3 Meter coverage extension (task package for Cursor)
- Owner: Cursor. Reviewer: Claude Code. Complexity: M. Dependencies: M1.2 REVIEWED.
- Objective: extend differential coverage to (a) amounts up to the `int128` limit, (b) positions near `tickSpacingToMaxLiquidityPerTick`, (c) revert-reason parity when both sides revert.
- Files: `contracts/test/meter/CurveMeterExtended.t.sol` (create only). Do not modify `CurveMeter.sol` or existing tests; if a mismatch is found, stop, set BLOCKED, and record the failing seed.
- Acceptance: new tests pass with the default profile and a recorded run of 10,000 cases.

### Phase 2: Guarded execution core

#### M2.1 AssayRegistry
- Owner: Claude Code. Complexity: H. Dependencies: M0.2.
- Files: `contracts/src/registry/AssayRegistry.sol`, `contracts/src/interfaces/IAssayRegistry.sol`, `contracts/test/registry/AssayRegistry.t.sol`.
- Requirements: section 5.2; D-006, D-007, D-009, D-010, D-016.
- Invariants: I-6, I-7, I-8, I-11, I-14.
- Tests: every function's happy path and every revert; namer variants (self, Ownable, IContractNamer, none); timelock boundaries (eta - 1, eta); fuzz of tighten/loosen classification; status transitions including forbidden ones.
- Acceptance: all tests pass; interface documented; REVIEWED by Claude Code after a fresh read.

#### M2.2 BondVault
- Owner: Claude Code. Complexity: H. Dependencies: M2.1 interface.
- Files: `contracts/src/vault/BondVault.sol`, `contracts/src/interfaces/IBondVault.sol`, `contracts/test/vault/BondVault.t.sol`, `contracts/test/vault/BondVaultInvariant.t.sol`.
- Invariants: I-6, I-9, I-10.
- Acceptance: unit and invariant tests pass (invariant runs >= 256 with depth >= 50); reentrancy tests on `claim` and `withdraw`.

#### M2.3a Adversarial hook fixtures (reassigned to Claude Code on 2026-12-04; done with M2.3)
- Owner: Cursor. Reviewer: Claude Code. Complexity: M. Dependencies: M1.2.
- Objective: implement the fixtures listed in section 7 as test contracts. Each fixture documents in NatSpec what it does and which router outcome it must produce.
- Files: `contracts/test/fixtures/hooks/<Name>.sol`, one file per fixture; `contracts/test/fixtures/tokens/ReentrantToken.sol`.
- Context: hooks are deployed at flag-bearing addresses with `deployCodeTo` (see v4-core `test/utils/Deployers.sol`). Permission flags must match the callbacks implemented.
- Scope: fixtures only; no router code; no changes to `src/`.
- Acceptance: each fixture compiles and has a smoke test in `contracts/test/fixtures/FixturesSmoke.t.sol` showing its behavior against a plain `PoolSwapTest` router.

#### M2.3 AssayRouter and the G2 gate
- Owner: Claude Code. Complexity: H. Dependencies: M1.2, M2.1, M2.3a. M2.2 is not required: router tests use `contracts/test/utils/MockBondVault.sol`; the real vault is exercised in M2.5.
- Files: `contracts/src/router/AssayRouter.sol`, `contracts/src/interfaces/IAssayRouter.sol`, `contracts/test/router/AssayRouter.t.sol`, `contracts/test/router/AssayRouterAdversarial.t.sol`, `contracts/test/router/AssayRouterInvariant.t.sol`.
- Requirements: sections 3.3, 3.4, 5.4; D-003, D-011.
- Invariants: I-3, I-4, I-5, I-11.
- Acceptance (G2): BaitHook, FeeSpikeHook and InHookSandwichHook produce `ViolationRecorded` with correct evidence, trader balances unchanged, PoolManager deltas zero; GasBurner, ReturnBomb, FakeViolation, PartialFill and ReentrantToken produce non-conforming reverts with nothing recorded; HonestDynamicFeeHook executes within envelope; trader limit enforced.
- Blocks if: any path can record a violation from hook-controlled data, or leave the PoolManager with non-zero deltas. Stop and record.

#### M2.4 Gas characterization and caps (G4)
- Owner: Claude Code. Complexity: M. Dependencies: M2.3.
- Files: `contracts/test/fork/DeployedPoolManagerEquivalence.t.sol`, `contracts/test/router/AssayRouterGas.t.sol`, `contracts/.gas-snapshot`, update `docs/IMPLEMENTATION_PLAN.md` section 6 and D-005 follow-up decision.
- Acceptance: CurveMeter matches the deployed Sepolia PoolManager on a fork for at least 1,000 sampled swaps on freshly created pools; guard overhead with zero crossings measured and recorded; `MAX_STEPS` and `MAX_CROSSINGS` chosen with a written rationale.

#### M2.5 Core integration tests
- Owner: Claude Code. Complexity: M. Dependencies: M2.3.
- Files: `contracts/test/integration/Lifecycle.t.sol`.
- Acceptance: full lifecycle: register, bond, activate, guarded swap, violation, suspension, bounty settlement, claim, reinstate, re-bond, activate, retire.
- Implemented 2026-12-04 on the deployed Sepolia PoolManager bytecode (`test/fork/SepoliaPoolManager.sol`). Name resolution through the live ENSv2 root and `AssayResolver` records are not part of M2.5; they are covered by M3.1 and M3.3.

#### M2.6 Phase 2 security review
- Owner: Claude Code (with `contract-audit` skill). Supporting: DeepSeek task DS-4. Complexity: H. Dependencies: M2.5.
- Files: `docs/reviews/2026-xx-phase2.md`.
- Acceptance: every checklist item answered with a test or argument; findings fixed or recorded; milestones M1.1 to M2.5 moved to REVIEWED.

#### M2.7 Meter fault proof (optional)
- Owner: Claude Code. Dependencies: M2.6. Voids pending bounties of a meter version shown to disagree with the PoolManager on a hookless pool. Only if time allows.

#### M2.8 Permit2 support (optional)
- Owner: Cursor, Claude Code review. Dependencies: M2.6.

### Phase 3: ENS integration

#### M3.1 AssayResolver
- Owner: Claude Code. Complexity: M. Dependencies: M2.1.
- Files: `contracts/src/registry/AssayResolver.sol`, `contracts/test/registry/AssayResolver.t.sol`.
- Invariants: I-12, I-13.
- Acceptance: every record in section 5.5 tested in every status; node mismatch; deeper and sibling names; forwarding failure returns empty; `assay.*` keys never forwarded.
- Implemented 2026-12-05: `AssayResolverTest` (41 tests, real registry and vault). Review `docs/reviews/M3-resolver-review.md`: R-01 and R-02 (Low) fixed. Independent review `docs/reviews/M3-independent-review.md`: IR-02 to IR-05 fixed and re-reviewed (`M3IndependentReviewTest`, `M3PostFixReviewTest`); IR-01 is decision Q-006.

#### M3.2 Review resolver setup (task package for Cursor)
- Owner: Cursor. Reviewer: Claude Code. Complexity: M. Dependencies: M3.1.
- 2026-12-05: done by Claude Code at the maintainer's direction (Cursor had not started): `ReviewResolverForkTest`, 6 tests. Admin retention (Q-006) is still the maintainer's decision.
- Objective: script that deploys an `ERC1967Proxy` of the live PermissionedResolver implementation, initializes it with the deployer as `ROLE_SET_TEXT_ADMIN`, and grants reviewer keys; fork test proving isolation (G3 `test_reviewResolver_perKeyRoles`).
- Files: `contracts/script/SetupReviewResolver.s.sol`, `contracts/test/fork/ReviewResolver.fork.t.sol`.
- Do not change: AssayResolver forwarding rules.

#### M3.3 ENS fork suite (task package for Cursor)
- Owner: Cursor. Reviewer: Claude Code. Complexity: M. Dependencies: M3.1, M3.2, M2.1.
- Objective: port the G3 fork tests (`research/feasibility/g3/G3Fork.t.sol`) to the production registry and resolver, including the null-resolver hazard as a documented regression (testing that the production design does not leak).
- Files: `contracts/test/fork/AssayEns.fork.t.sol`.
- Acceptance: passes at fork block `12265490` and at a current block.
- 2026-12-05: written by Claude Code at the maintainer's direction (M3 brief) as `AssayEnsForkTest`, with the production router on the deployed PoolManager. 16 tests (including IR-05 on live ENS and IR-02/IR-03 on the live review resolver), passing at block 12275583. Block 12265490 needs an archive endpoint (the public endpoint refuses state older than a few thousand blocks); not yet run there.

#### M3.4 Parent name renewal (Q-002)
- Owner: Claude Code. Complexity: M. Dependencies: none.
- Objective: determine how a contract-held `.eth` name is renewed on the live deployment (renewal function location, who may call it, payment), and whether `AssayRegistry` needs a renewal entry point.
- Deliverable: decision entry and, if needed, a registry change with a fork test.
- Resolved 2026-12-05 by D-025: renewal is permissionless through the live registrar; no registry change. Fork tests `test_renewal_*` and `test_recovery_afterRelease_reRegisterToRegistry`.

### Phase 4: Tooling and deployment

#### M4.1 Deployment scripts (Cursor)
- Files: `contracts/script/Deploy.s.sol`. Deploys the review resolver (`ReviewResolverSetup`, M3.2) first, then registry, vault, `AssayResolver(registry, RootRegistry, reviewResolver)`, router; registers the parent name (commit, wait 60 s, register) with owner and subregistry `AssayRegistry` and resolver `AssayResolver`, for the duration the maintainer sets (D-025); wires everything; writes `deployments/sepolia.json` including the parent expiry. Acceptance: full dry run on a fork, ending with `canonicalHook` true for a test hook name.
- 2026-12-05: implemented by Claude Code at the maintainer's direction. `contracts/script/Deploy.s.sol` (library `AssayDeployment`, script `Deploy`), fork dry run `contracts/test/fork/Deploy.fork.t.sol` (9 tests).
  - Two phases. `commit()` checks the chain, every external code hash, root routing and the configuration, predicts the five addresses from the deployer's next nonce, and sends only the ENS commitment (which binds owner, subregistry and resolver). `deployAndRegister()` (60 s to 1 day later) refuses to start unless the deployer's nonce, the commitment age, the configuration and the label still match; creates the review resolver proxy, registry, vault, resolver and router (all creations first, so the prediction holds), initializes the registry, registers the parent to `AssayRegistry`, grants reviewer keys, hands the review admin role to `REVIEW_ADMIN` (or renounces it), and runs `verify`.
  - `check()` re-runs every post-deployment check at any time: wiring, constructor values, router caps, review resolver implementation and root roles, ENS routing, ownership and sole routing roles, canonical name, parent expiry.
  - Required inputs with no default: `PARENT_LABEL` (Q-005), `PARENT_DURATION` and `REVIEW_ADMIN` (maintainer decisions, D-025 and Q-006), `PARENT_SECRET`, `DEPLOYER`. Signing is by `--account` or `--ledger`; the script never reads a private key. The manifest records deployer, first nonce, addresses, commitment, parent token and expiry, and never the secret.

#### M4.2 SDK core (Cursor)
- Files: `sdk/package.json`, `sdk/tsconfig.json`, `sdk/src/*.ts`, `sdk/test/*.test.ts`. Acceptance: section 5.7 functions with vitest tests against an anvil fork.
- 2026-12-05: the console (`console/`) consumes the SDK through the interface in `docs/frontend/SDK_BOUNDARY.md` (maintainer decision FD-1). The SDK should export what that file's section 3 lists, with the semantics in its section 4; changes to the boundary are recorded there first.
- 2026-12-05: reassigned to Claude Code by the maintainer. Implemented for boundary version 2 (`SDK_BOUNDARY.md` sections 3 and 6): registry and router reads and builders, outcome and error decoding, deployment validation, chunked event scans. Tested against the repository contracts on an isolated local Anvil with the DevStack deployment, not on a Sepolia fork. Not yet covered from section 5.7: `canonical.ts` (ENS name checks), and an `addresses.ts` generated from `docs/DEPLOYMENTS.md` (the SDK reads deployment manifests through `parseManifest`). `quote.ts` is M4.3.

#### M4.3 SDK quote port (Cursor, Claude review)
- Acceptance: TypeScript quote equals on-chain CurveMeter for 10,000 generated states (vectors produced by a Foundry script).

#### M4.4 Live Sepolia deployment
- Requires the maintainer's explicit approval. Owner: Cursor executes, Claude Code verifies code hashes and records them in `docs/DEPLOYMENTS.md`.

#### M4.5 Indexer (Cursor)
- Section 5.8.

### Phase 5: Agents and demonstration

M5.1 agent ENS names and records; M5.2 routing agent and MCP server; M5.3 canary agent; M5.4 reviewer agent; M5.5 console; M5.6 submission material (`FEEDBACK.md`, README contract references, demo script). Owners in section 8. Each requires M4.4.

### DeepSeek task packages

These are isolated and safe. Each produces one or more new files; none touches contracts.

#### DS-1 Specification consistency check
- Objective: read `docs/DECISIONS.md`, this plan, and `AGENTS.md`; list every inconsistency (names, parameters, statuses, file paths) with exact quotes and locations.
- Deliverable: `docs/reviews/spec-consistency-<date>.md`. Do not edit the specification itself.
- Acceptance: each finding cites both locations; Claude Code triages.

#### DS-2 Glossary
- Deliverable: `docs/GLOSSARY.md` defining hallmark, baseline, envelope, measured frame, non-conforming, violation, operator, namer, strike, guardable, canonical name, using only definitions present in this plan and the decisions.

#### DS-3 Reproduction guide
- Deliverable: `docs/REPRODUCING.md` explaining how to re-run the G1 and G3 spikes from `research/feasibility/` and the production suites, using only commands documented in the repository.

#### DS-4 Independent router specification review (after M2.3 IMPLEMENTED)
- Objective: compare `AssayRouter.sol` against sections 3.3, 3.4 and 5.4 and D-011; list every divergence.
- Deliverable: `docs/reviews/router-spec-check-<date>.md`. No code changes.

#### DS-5 Integration examples (after M3.1 REVIEWED)
- Deliverable: `docs/examples/reading-hook-records.md` with viem snippets that resolve `assay.status` and run the canonical check.

#### DS-6 Uniswap feedback draft (after M2.6)
- Deliverable: draft `FEEDBACK.md` content in `docs/reviews/feedback-draft.md` describing concrete developer experience findings recorded in `docs/STATUS.md` and `docs/feasibility/`. Claude Code verifies every claim before it becomes `FEEDBACK.md`.

---

## 10. Sequencing, parallelism and critical path

Critical path (Claude Code): M0.2, M1.1, M1.2, M2.1, M2.3 (with M2.3a), M2.4, M2.2, M2.5, M2.6, then M3.1. As of 2026-12-05 M3 is reviewed and M4.1 is tested; the next milestone is M4.4 (live Sepolia deployment), which needs the maintainer's approval and the two deployment decisions (parent duration, Q-006), after review of M4.1. M4.2 (SDK) can proceed in parallel. These are done first and in this order. On 2026-12-04 the router (G2) and gas characterization (G4) were moved ahead of the vault because they were the largest open risks; the router depends only on the vault's `isBonded`/`onViolation`, provided by a mock until M2.5. M3.4 can be done by Claude Code whenever it is waiting on review or reaching a natural break.

Work that can run in parallel without touching Claude-owned files:

| When this is done | These can start | Agent |
|---|---|---|
| M0.2 | M0.3, M0.4 | Cursor |
| M0.1 | DS-1, DS-2, DS-3 | DeepSeek |
| M1.2 | (M2.3a fixtures: taken by Claude Code) | |
| M1.2 REVIEWED | M1.3 | Cursor |
| M2.3 IMPLEMENTED | DS-4 | DeepSeek |
| M3.1 | M3.2, then M3.3 | Cursor |
| M2.5 and M3.1 | M4.1, M4.2, then M4.3 | Cursor |
| M3.1 REVIEWED | DS-5 | DeepSeek |

If Claude Code is unavailable: Cursor takes the highest unblocked Cursor task in this table. Cursor must not start a Claude-owned milestone unless the maintainer reassigns it in `docs/STATUS.md`. If the maintainer reassigns a Claude-owned milestone, the incoming agent follows the milestone's requirements exactly and leaves it at TESTED for later review.

---

## 11. Deployment and demonstration sequence

All live steps require approval.

1. Run `CheckDeployments.s.sol` against Sepolia.
2. Deploy vault, registry, resolver, router; wire them (`initialize`).
3. Register the parent `.eth` name with owner, subregistry and resolver set to Assay contracts.
4. Deploy and configure the review resolver; grant reviewer keys.
5. Deploy demonstration hooks at mined addresses (honest dynamic-fee hook, bait hook); create pools; add liquidity.
6. Register, bond and activate the hooks.
7. Register agent names; publish ENSIP-26 records.
8. Demonstration: the bait hook's ordinary quote looks favorable; a guarded swap records a violation (trader balance unchanged); `assay.status` becomes `suspended` through the Universal Resolver; the honest hook executes within its envelope; the canary's bounty becomes claimable after `BOUNTY_DELAY`.

---

## 12. Risks that remain open

- A CurveMeter defect would cause false violations. Mitigations: differential evidence, deployed-PoolManager equivalence (M2.4), optional fault proof (M2.7).
- Hooks can behave honestly toward `AssayRouter` and differently elsewhere. Not mitigated in v1; documented.
- Honest operators must cap their own dynamic fees in hook code; otherwise external state manipulation could push their fee over the declared maximum.
- BUSL-1.1 constraint on CurveMeter before 2027-06-15 (D-004).
- The ENSv2 Sepolia deployment set has changed before and may change again; the deployment checker detects it.
- Parent name expiry would stop resolution of every hook name, and after the 28-day grace period anyone could re-register the label and serve forged records that only canonical checks reject. Mitigated by D-025 (long registration, permissionless renewal, monitoring, tested recovery); the residual risk is that nobody pays in time.
