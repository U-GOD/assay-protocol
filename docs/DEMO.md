# Demo recording guide

A 2 to 4 minute video of the real product: one honest guarded swap, one recorded violation. Every value on screen comes from the chain. Record with spoken narration, at 1080p (at least 720p).

Two environments are supported. Say on camera which one is shown.

| Environment | When | What the viewer sees |
|---|---|---|
| **Public Sepolia** | After the M4.4 deployment and the demo stack are live (`docs/RELEASE.md`) | The console built with `pnpm build:sepolia`, MetaMask on Sepolia, real Sepolia transactions, hook names under `assay.eth` checked by the deployed resolver |
| **Local Anvil (DevStack)** | Fallback, or before the deployment | The console built with `pnpm build:sdk`, local Anvil. ENS is stubbed: the hook pages say "ENS names are not available on this network" |

The local stack's bait hook is the `OwnedBaitHook` test fixture, which lets anyone change its fee. The Sepolia stack uses `AssayDemoHook`, whose fee only its owner can change. In both, raise the fee from the operator account.

## 1. Prepare the environment

### Public Sepolia

Prerequisites, all from `docs/RELEASE.md`: the protocol is deployed, `check()` passes, the demo stack is deployed and its `check()` returns status 2 for both hooks, and the trader wallet holds DEMA, DEMB and some Sepolia ETH for gas.

```
cd console
pnpm build:sepolia
pnpm start:sepolia          # http://127.0.0.1:3104
```

In MetaMask: select the trader account, network Sepolia (chain 11155111). If the trader was not listed in `DEMO_TRADERS`, mint demo tokens to it from any account (the demo tokens have an open `mint`):

```
cd contracts; set -a; source ../.env; set +a
T0=$(jq -r .tokens.token0 deployments/sepolia-demo.json); T1=$(jq -r .tokens.token1 deployments/sepolia-demo.json)
cast send $T0 "mint(address,uint256)" <TRADER> 10000000000000000000000 --rpc-url $SEPOLIA_RPC_URL --account assay-sepolia-deployer
cast send $T1 "mint(address,uint256)" <TRADER> 10000000000000000000000 --rpc-url $SEPOLIA_RPC_URL --account assay-sepolia-deployer
```

Do not raise the bait fee until you are ready to record the violation: once raised, any guarded swap through `bait`, by anyone, records the violation.

### Local Anvil

```
anvil                                                    # terminal 1, fresh chain
cd contracts                                             # terminal 2
forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \
  --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
cd ../console && pnpm build:sdk && pnpm start:sdk        # http://127.0.0.1:3102
```

In MetaMask: add the network "Anvil", RPC `http://127.0.0.1:8545`, chain id 31337, and import Anvil's default account 1 (`0x7099...79C8`, a publicly known test key that exists only on local chains). It holds 1,000,000 DEMA and DEMB from DevStack. Clear MetaMask's activity data after every Anvil restart (DEVSTACK.md section 6).

## 2. Shot list and narration

Times are targets. Narration is a guide, not a script to read word for word.

| # | Time | Screen | Narration |
|---|---|---|---|
| 1 | 0:00 | Landing page | "Uniswap v4 hooks run custom code inside a swap. A hook can say it charges 10 basis points and take 75. A trader finds out after settlement. Assay makes that declaration enforceable on-chain." |
| 2 | 0:20 | `/protocol`, the architecture diagram | "Four contracts around an unmodified PoolManager. The operator registers the hook under an ENS name, declares a hallmark, the maximum it may cost a trader, and bonds ETH. There is no admin after deployment." |
| 3 | 0:40 | Console, Hooks, then `steady` | "Here are two hooks from the chain. Both declare at most a 0.3% LP fee and 30 basis points of extra cost. Both are active and bonded." On Sepolia: point at the name `steady.assay.eth`, "canonical check passed", checked by the deployed resolver. |
| 4 | 1:00 | Swap, pool `steady`, 1 token, Simulate | "Before signing, the console simulates the guarded swap. The router computes the baseline: what the pool's own curve would deliver at the hallmark's maximum fee. The bound is 30 basis points below it. steady lands inside." |
| 5 | 1:25 | Approve, tick the confirmation, Execute | "Exact approval, then the guarded swap. The outcome is decoded from the receipt, not assumed." Show "Executed within the hallmark" and the measurement. |
| 6 | 1:45 | Terminal: `raiseBait()` (Sepolia) or `cast send` (local) | "Now the bait hook's owner raises its fee to 75 basis points. Its hallmark still says 30." |
| 7 | 2:00 | Swap, pool `bait`, Simulate | "The simulation predicts the result before anything is signed: this swap would break the declaration, so it would record a violation and move no tokens." Show "45 bp past the bound". |
| 8 | 2:20 | Execute | "Executed anyway, the router runs the real swap in an inner frame, measures it, and undoes it. The trader's tokens never move. The violation is recorded with the trader as reporter." Show "Violation recorded", "1 of 3". |
| 9 | 2:45 | Hook page of `bait`, then Activity | "The hook is suspended and its bond frozen, in the same transaction. The activity screen reads it straight from chain events." |
| 10 | 3:05 | Back to the landing page or the security page | "A frontend warning can be ignored and an off-chain monitor reports after the fact. Here the check is part of execution: a swap through the Assay router either stays inside the declared envelope or does not settle. The scope is explicit: single-hop swaps through AssayRouter, ERC-20 pairs, no custom-curve hooks." |

Do not claim: support for every v4 hook, multi-hop routes, native ETH pairs, protection for swaps through other routers, an external audit, or a mainnet deployment.

## 3. Commands for shot 6

Sepolia (from `contracts/`, `.env` loaded, the operator's keystore):

```
forge script script/SepoliaDemo.s.sol --sig "raiseBait()" --rpc-url $SEPOLIA_RPC_URL \
  --account assay-sepolia-deployer --sender $DEMO_OPERATOR --broadcast --slow
```

Local:

```
cast send $(jq -r .hooks.bait.address deployments/local.json) "setFeeBps(uint256)" 75 \
  --rpc-url http://127.0.0.1:8545 --unlocked --from 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
```

## 4. Expected values

The pools have the same shape on both networks (price 1:1, the same liquidity), so a 1 token exact-input swap shows:

| Quantity | Value |
|---|---|
| Baseline | 0.996503 of the output token |
| Bound | 0.993513 |
| steady, delivered | 0.995506 (inside the envelope) |
| bait at 75 bp, measured | 0.989029, 45 bp past the bound (not delivered) |

On Sepolia the pool label reads `DEMB / DEMA`, because the CREATE2 addresses make DEMB the lower address; locally it reads `DEMA / DEMB`. The trader pays the first token by default.

## 5. Recovery

| Problem | Fix |
|---|---|
| Local: `bait` already suspended, or wrong nonces in MetaMask | Restart Anvil, redeploy DevStack, clear MetaMask's activity data |
| Sepolia: `bait` already suspended (an earlier take) | A suspended hook cannot be bonded again. Create a new bait hook: rerun the demo stack with `DEMO_BAIT_LABEL=bait2` and `DEMO_BAIT_SALT_START` set to one more than `hooks.bait.salt` in `deployments/sepolia-demo.json` (as a decimal number). Only the new hook is created, registered and bonded (one more 0.05 ETH bond); `steady`, the tokens and the pools are reused. Then raise the new hook's fee with `cast send <new bait> "setFeeBps(uint256)" 75` from the operator |
| Sepolia: "Swaps are not available on this network" | The build has no endpoint for the wallet's chain: switch MetaMask to Sepolia |
| Sepolia: simulation fails with an RPC error | PublicNode is rate-limited or down. Rebuild with `NEXT_PUBLIC_SEPOLIA_RPC_URL` set to another endpoint that supports `eth_simulateV1` (Infura does not) |
| "The chain changed after the last simulation" | Expected when the pool moved; the console simulates again. Tick the confirmation and execute |
