# Release checklist and Sepolia command sheet

The release state for the ETHGlobal submission, and the exact commands for the Sepolia deployment. This file holds no secrets: never paste `.env` values, keystore passwords, RPC keys or `PARENT_SECRET` here.

Status words: **COMPLETE** (done), **TESTED** (done and verified by an executed test), **REQUIRES USER APPROVAL**, **BLOCKED**, **NOT STARTED**.

## 1. Checklist

| Item | Status | Evidence |
|---|---|---|
| Contracts (M1 to M3), SDK (M4.2), console (F1 to F7) | TESTED | `docs/STATUS.md`, `docs/frontend/STATUS.md` |
| Offline Foundry suite (all non-fork tests) | TESTED | 2026-12-06: 333 passed, 0 failed, 0 skipped, 22 suites (`forge test --no-match-path "test/fork/*"`) |
| Full Foundry suite | TESTED | 2026-12-06, after the frontend integration: `forge test`, 28 suites, 380 passed, 0 failed, 4 skipped (the 333 offline tests plus the fork suites; the 4 skips need a fork RPC) |
| SDK unit and Anvil integration tests | TESTED | 2026-12-06, after the frontend integration: unit 61 of 61 (58 plus 3 for the lagging-node retry in `LogScanner`), integration 46 of 46 (the integration run includes the resolver ABI against `forge inspect`) |
| Console typecheck and unit tests | TESTED | 2026-12-06, after the frontend integration: `pnpm typecheck` clean, `pnpm test` 81 of 81 |
| Console browser suite (default, fixture and SDK builds, axe checks at 1440, 768, 390 and 320 px, both themes) | TESTED | 2026-12-06, on the integrated redesign: 163 of 163 (default, fixture and SDK builds; the SDK project runs real guarded swaps on local Anvil) |
| JavaScript budget | TESTED | 2026-12-06, after the frontend integration: all four builds within 30 KB page-specific; the swap page is 29.5 KB in the Sepolia build (`scripts/js-report.mjs`) |
| Deployment safety fixes: `deploymentBlock`, `config()` hides the secret (DR-04), sole routing roles in `check()` (DR-05a), 1-hour commitment margin (DR-07) | TESTED | `test/fork/Deploy.fork.t.sol` 9 of 9, `test/script/DeployConfig.t.sol` 1 of 1 |
| Sepolia demo stack (`SepoliaDemo.s.sol`, `AssayDemoHook`) | TESTED | `test/fork/SepoliaDemo.fork.t.sol` |
| Full rehearsal on a fresh Sepolia fork (both phases, `check()`, demo stack) | TESTED | 2026-12-06, twice: forks near blocks 12,279,725 and 12,280,910, 37 transactions each, all successful, identical gas (section 3) |
| Console Sepolia build against the rehearsed fork | TESTED | 2026-12-06, after the second rehearsal: `pnpm e2e:sepolia-fork` 4 of 4 (chain read from the deployment block, honest swap executed and decoded, owner-only fee change then violation recorded and bond frozen, bait pool refused afterwards). The spec's pool labels were updated to the full ENS names (`steady.assay.eth: …`) that the console now shows on networks with ENS |
| SDK ENS names with the deployed resolver's canonical check | TESTED | SDK unit tests, `e2e:sepolia-fork` |
| Broadcast logs, `.env` and secrets kept out of git | COMPLETE | `.gitignore` covers `contracts/broadcast/*/11155111/`; no secret value in tracked files or history (scan on 2026-12-06, counts only) |
| README screenshots | TESTED | Show the current design. Nine PNGs in `docs/assets/screenshots/`, recaptured 2026-12-06 by `pnpm screenshots` (5 of 5 capture steps passed, reduced motion so the hero is captured settled) from the SDK build on local Anvil with DevStack; every README image link resolves |
| README, demo guide | COMPLETE | `README.md`, `docs/DEMO.md` |
| Deployer funded | COMPLETE | 0.4049 ETH, nonce 0, read through PublicNode at Sepolia block 12,280,910 on 2026-12-06 (needs about 0.1002 ETH) |
| Keystore address equals `DEPLOYER` | COMPLETE | The maintainer ran `cast wallet address --account assay-sepolia-deployer` on 2026-12-06: `0x277DcB2e1130711029ba35d7bdf414328d5105EC`, equal to `DEPLOYER` in `.env` (compared read-only) |
| Control of `REVIEW_ADMIN` `0x2deC9a68C72F6157D367E84f9bA414F2ab80AF7D` | COMPLETE | Confirmed by the maintainer on 2026-12-06, who accepts that it cannot be changed after deployment |
| `DEMO_OPERATOR`, `DEMO_TRADERS` in `.env` | COMPLETE | Validated read-only on 2026-12-06: `DEMO_OPERATOR` equals `DEPLOYER`; `DEMO_TRADERS` is one checksummed address, an externally owned account distinct from `DEPLOYER` and `REVIEW_ADMIN`. It holds 0 Sepolia ETH: the demo script mints it 10,000 of each demo token but sends no ETH, so it needs about 0.01 Sepolia ETH for gas before the demo |
| Commits of the release work | COMPLETE | 2026-12-06, after the maintainer closed Cursor: one file per commit on local `main`, each checked for exactly one staged file and for `.env` secret values. Not pushed; `origin/main` still at `f4af200` |
| Public Sepolia deployment (protocol, then demo stack) | COMPLETE | 2026-12-06, approved by the maintainer and signed by them: phase 1 at block 12,281,186; phase 2, 11 transactions, blocks 12,281,196 to 12,281,206; `check()` passed; demo stack, 23 transactions, blocks 12,281,227 to 12,281,250; demo `check()` both hooks active. Addresses and hashes: `docs/DEPLOYMENTS.md` |
| Frontend redesign integrated (branch `frontend-integration`, merged into `main`) | TESTED | 2026-12-06: the approved white, blue and pink design; deployment wording corrected; Sepolia build read-only against live Sepolia: overview, hooks, `steady` page, activity and swap pages read the real deployment through PublicNode only, no fixture data, no page errors |
| Live swap page read error ("block range extends beyond current head") | COMPLETE | Cause: PublicNode serves the head and `eth_getLogs` from different nodes; a lagging node rejected the range. `LogScanner` now waits and asks again (up to 4 attempts) for that error only. Three consecutive live checks clean afterwards |
| Production hosting of the console | COMPLETE | 2026-12-06: https://assay-protocol-nine.vercel.app (Vercel project `assay-protocol`). Built locally with `vercel build --prod` (`pnpm build:vercel`: SDK build, real `contracts/deployments/sepolia.json`) and uploaded with `vercel deploy --prebuilt --prod`; output scanned for `.env` values first (none). Verified in a browser against live Sepolia: overview, hooks, `steady` page, activity and swap read the deployment through PublicNode, no fixture data, no page errors. Git-triggered builds need the project Root Directory set to `console` in the Vercel dashboard |
| Demo video | NOT STARTED | Needs the maintainer's voice; guide in `docs/DEMO.md` |

## 2. Sepolia command sheet

Run from `contracts/`. Never add `-vvvv` (or any `-v` above `-vv`) to a `Deploy.s.sol` command: traces print `PARENT_SECRET`. Do not use the deployer account for anything else between step 2 and step 5. Do not run the fork rehearsal between step 2 and step 5.

### Step 0: shell and checks (read-only)

```
cd contracts
set -a; source ../.env; set +a
cast wallet address --account assay-sepolia-deployer     # must print DEPLOYER: 0x277DcB2e1130711029ba35d7bdf414328d5105EC
cast chain-id --rpc-url $SEPOLIA_RPC_URL                 # 11155111
cast nonce $DEPLOYER --rpc-url $SEPOLIA_RPC_URL          # 0
cast balance $DEPLOYER --ether --rpc-url $SEPOLIA_RPC_URL  # at least 0.11
git status --short contracts/broadcast                   # nothing listed (the Sepolia logs are ignored)
```

### Step 1: preflight (read-only)

```
forge script script/Deploy.s.sol --tc Deploy --sig "preflight()" --rpc-url $SEPOLIA_RPC_URL
```

Expected, with nonce 0 (these addresses depend only on the deployer and its nonce):

| Field | Value |
|---|---|
| `firstNonce` | 1 |
| `reviewResolver` | `0x16caA404d96D2388A33E062b31f85cd5EAE32CDb` |
| `registry` | `0x1A0179eBDD7e09A0CF53E65e5BB8f59227f5b48F` |
| `vault` | `0x7710509f33D310C132bAC4bD5A666dB27AFfD9B0` |
| `resolver` | `0x36F4E39AaB1Af3111D1A79aB8f153e8A34B9d966` |
| `router` | `0xe1E3e0db4A969a2695784c8b2E824c4b7386DC2C` |
| `price` | 45000118 (MockUSDC units; the script mints it) |

The commitment differs from any rehearsal, because it includes the real secret.

### Step 2: phase 1, the ENS commitment (PUBLIC TRANSACTION, 1 transaction)

```
forge script script/Deploy.s.sol --tc Deploy --sig "commit()" --rpc-url $SEPOLIA_RPC_URL \
  --account assay-sepolia-deployer --sender $DEPLOYER --broadcast --slow
```

Expected: `ONCHAIN EXECUTION COMPLETE & SUCCESSFUL`, about 127,000 gas. `deployments/sepolia.json` has `"stage": "committed"`.

### Step 3: wait

At least 60 seconds after the commit is mined, and start step 4 within minutes. Phase 2 refuses to start once less than 1 hour is left of the 1-day window.

### Step 4: phase 2, create, wire and register (PUBLIC TRANSACTIONS, 11 transactions)

```
forge script script/Deploy.s.sol --tc Deploy --sig "deployAndRegister()" --rpc-url $SEPOLIA_RPC_URL \
  --account assay-sepolia-deployer --sender $DEPLOYER --broadcast --slow
```

Expected: forge's estimate about 76.7 M gas; 11 receipts, all successful, about 58.8 M gas used; `ONCHAIN EXECUTION COMPLETE & SUCCESSFUL`. `deployments/sepolia.json` has `"stage": "registered"` and `deploymentBlock`. If anything stops partway, do not rerun this command; follow `docs/DEPLOYMENTS.md`, "After phase 2: `check()` and recovery".

### Step 5: check (read-only, mandatory)

```
forge script script/Deploy.s.sol --tc Deploy --sig "check()" --rpc-url $SEPOLIA_RPC_URL
```

Expected: `Script ran successfully` and a `uint64` parent expiry about 10 years ahead. Any `CheckFailed(...)` stops the release.

### Step 6: demo stack (PUBLIC TRANSACTIONS, 25 transactions on a fresh run)

Add to `.env` first: `DEMO_OPERATOR` (default plan: the deployer's address) and `DEMO_TRADERS` (the demo MetaMask account). Reload the shell (`set -a; source ../.env; set +a`).

```
forge script script/SepoliaDemo.s.sol --sig "preflight()" --rpc-url $SEPOLIA_RPC_URL
forge script script/SepoliaDemo.s.sol --rpc-url $SEPOLIA_RPC_URL \
  --account assay-sepolia-deployer --sender $DEMO_OPERATOR --broadcast --slow
forge script script/SepoliaDemo.s.sol --sig "check()" --rpc-url $SEPOLIA_RPC_URL
```

Expected: 25 receipts, about 30.1 M gas, two bonds of 0.05 ETH; `check()` returns `steadyStatus 2, steadyFee 10, baitStatus 2, baitFee 0`. If it stops partway, run the same command again: completed steps are skipped.

### Step 7: console on Sepolia

```
cd ../console
pnpm build:sepolia && pnpm start:sepolia      # http://127.0.0.1:3104
```

Expected: the header reads "Sepolia, chain 11155111"; Hooks lists `steady` and `bait`; the `steady` page shows `steady.assay.eth, canonical check passed`. Connect MetaMask on Sepolia, then make one honest swap through `steady`.

### Step 8: record the deployment

- Copy the addresses, code hashes (`cast keccak $(cast code <address> --rpc-url $SEPOLIA_RPC_URL)`), transaction hashes and the first creation's block from `broadcast/Deploy.s.sol/11155111/deployAndRegister-latest.json` into `docs/DEPLOYMENTS.md`, "Assay deployments". Do not commit the broadcast logs.
- Update `console/src/app/docs/networks/page.mdx` and `reference/addresses/page.mdx`, the README status, and section 1 of this file.
- Commit `deployments/sepolia.json` and `deployments/sepolia-demo.json` (no secrets in either) once commits are safe.

### Step 9: violation demonstration (PUBLIC TRANSACTION, when recording)

```
forge script script/SepoliaDemo.s.sol --sig "raiseBait()" --rpc-url $SEPOLIA_RPC_URL \
  --account assay-sepolia-deployer --sender $DEMO_OPERATOR --broadcast --slow
```

Then swap through `bait` in the console. Once the fee is raised, anyone's guarded swap through `bait` records the violation, so raise it only when ready to record.

## 3. Rehearsal results (2026-12-06)

Fresh Anvil fork of Sepolia at block 12,279,725, `script/sepolia-fork-rehearsal.sh`, with the real `DEPLOYER` impersonated and a throwaway secret:

| Step | Transactions | Gas used | Cost at the fork's fee |
|---|---|---|---|
| Phase 1 | 1 | 127,458 | 0.000000128 ETH |
| Phase 2 | 11 | 58,804,747 | 0.0000322 ETH |
| Demo stack | 25 | 30,086,189 | 0.0000040 ETH |

All receipts successful; `check()` passed; the demo check returned both hooks active (`steady` 10 bp, `bait` 0 bp); `deploymentBlock` 12,279,729. Repeated on a fresh fork near block 12,280,910: the same 37 transactions and gas figures, `deploymentBlock` 12,280,913. Planned protocol addresses equal step 1's table.

## 4. Funding

About 0.0002 ETH of gas at today's fees, plus two bonds of 0.05 ETH: about 0.1002 ETH. Each further violation demonstration needs a new bait hook and another 0.05 ETH bond (`docs/DEPLOYMENTS.md`, demo stack). The deployer held 0.4049 ETH on 2026-12-06.

## 5. Handoff (2026-12-06)

| Item | Status |
|---|---|
| Contracts, SDK, console, deployment and demo scripts | TESTED (section 1) |
| Local Anvil demo (DevStack) | TESTED: browser suite, README screenshots |
| Sepolia fork rehearsal | TESTED: twice, 37 of 37 transactions; console 4 of 4 against it |
| Public Sepolia deployment | COMPLETE: protocol and demo stack live and verified (section 6) |
| Deployer funding | COMPLETE: 0.4049 ETH against about 0.1002 ETH needed |
| Demo trader gas | COMPLETE: the trader holds 0.4175 Sepolia ETH, 10,000 DEMA and 10,000 DEMB |
| Keystore, `REVIEW_ADMIN`, demo accounts | COMPLETE (confirmed by the maintainer; `.env` validated read-only) |
| Commits | COMPLETE: one file per commit on local `main`; not pushed |
| README and screenshots | COMPLETE: screenshots are the local Anvil demo, labelled as such |
| Demo video | NOT STARTED: needs the maintainer's voice (`docs/DEMO.md`) |
| Frontend visual redesign | Out of scope here: developed separately on `deepseek/frontend-redesign`, not merged |

Steps 1 to 6 and 8 of section 2 are done. Remaining public step: step 9 (`raiseBait()`), only while recording the violation.

## 6. Live Sepolia state and recording (2026-12-06)

Verified read-only after the deployment, through the SDK and PublicNode (`eth_simulateV1`):

- `getNetwork`: chain 11155111, `ens: true`, parent `assay.eth`, deployment block 12,281,192.
- `steady.assay.eth` and `bait.assay.eth`: active, bonded (0.05 ETH each), canonical check passed against the deployed `AssayResolver`.
- `previewSwap`, 1 DEMA through `steady`: executed, baseline 0.996503, bound 0.993514, actual 0.995507 DEMB, 20 bp inside the bound.

| Item | Value |
|---|---|
| AssayRouter | `0xe1E3e0db4A969a2695784c8b2E824c4b7386DC2C` |
| AssayRegistry | `0x1A0179eBDD7e09A0CF53E65e5BB8f59227f5b48F` |
| `steady.assay.eth` | `0xC81BBDac9Ca92be418fbEC4E0dE2EF382944c044` (10 bp, within its 30 bp hallmark) |
| `bait.assay.eth` | `0xB7b9Ad5AbAAda7eE54DEBbd77951E2971ec78044` (0 bp until `raiseBait()`) |
| DEMA, DEMB | `0xB44E2D11FEcAF05937F62f6ff9de51F732DeA94e`, `0xDA199B7e967761a3a1E134FB905E021e42bb6a01` |

To record on Sepolia (details in `docs/DEMO.md`):

1. `cd console && pnpm build:sepolia && pnpm start:sepolia` (http://127.0.0.1:3104). When the redesigned frontend is adopted, rebuild it the same way; addresses come only from `contracts/deployments/sepolia.json`.
2. MetaMask on Sepolia with the `DEMO_TRADERS` account. Hooks lists `steady.assay.eth` and `bait.assay.eth`.
3. Honest swap through `steady.assay.eth`: simulate, approve DEMA, execute.
4. When ready to show the violation, from `contracts/`: `forge script script/SepoliaDemo.s.sol --sig "raiseBait()" --rpc-url $SEPOLIA_RPC_URL --account assay-sepolia-deployer --sender $DEMO_OPERATOR --broadcast --slow` (one public transaction, fee 0 to 75 bp).
5. Swap through `bait.assay.eth`: the console predicts the violation; executing records it, suspends the hook and freezes its bond.

A violation can be shown once per bait hook. Another take needs a new bait hook and another 0.05 ETH bond (`docs/DEMO.md`, recovery). Rehearse a take on local Anvil first (`pnpm build:sdk`).
