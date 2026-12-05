# Local development stack (DevStack)

Frontend milestone F2, maintainer decision FD-3. `contracts/script/DevStack.s.sol` deploys the repository's Assay contracts, unchanged, on a local Anvil chain, together with a fresh Uniswap v4 PoolManager, two mock tokens, and two demonstration hooks that are registered, bonded and active. It is for local development and console testing only.

**Local only.** The script refuses any chain id other than 31337. It never reads `.env`, never uses a real key, and never touches Sepolia.

## 1. Prerequisites

- Foundry (the repository uses 1.9.0): `forge`, `anvil`, `cast`.
- Submodules checked out (`git submodule update --init --recursive`), as for the contract tests.
- `jq`, only for the verification commands in section 5.

## 2. Start from a clean chain

Terminal 1:

```
anvil
```

Anvil starts at block 0, with ten funded default accounts and the deterministic CREATE2 deployer at `0x4e59b44847b379578588920cA78FbF26c0B4956C`. Leave it running.

Terminal 2, from `contracts/`:

```
forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \
  --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
```

`--unlocked --sender` signs with Anvil's default account 0 through the node; no private key is passed. The first run compiles the contracts (about two minutes on `/mnt/c`); the deployment itself takes under 30 seconds.

Expected output ends with the addresses below, `Manifest written to deployments/local.json`, and `ONCHAIN EXECUTION COMPLETE & SUCCESSFUL`.

## 3. Deployment sequence

All transactions come from account 0, which is the deployer, the PoolManager owner and the operator of both hooks.

| Step | What happens |
|---|---|
| 1 | Deploy `PoolManager` (v4-core) and `PoolModifyLiquidityTest` (v4-core test router, used only to add liquidity) |
| 2 | Deploy two `MockERC20` tokens, "Assay Demo Token A" (DEMA) and "Assay Demo Token B" (DEMB), 18 decimals. `token0` is the lower address |
| 3 | Deploy `EthRegistryStub` (stands in for the `.eth` registry) and `ReviewResolverStub` (stands in for the review resolver) |
| 4 | Deploy `AssayRegistry`, `AssayResolver`, `BondVault` (minimum bond 0.05 ETH) and `AssayRouter` (caps 256 steps, 64 crossings); `AssayRegistry.initialize("assay", resolver, router, vault)`; point the stub's `assay` label at the registry and resolver |
| 5 | Deploy two `OwnedBaitHook` fixtures through the CREATE2 deployer. Salts are searched from 0 until the address's low 14 bits are exactly `afterSwap` and `afterSwapReturnDelta` (`0x44`). `steady` is set to take 10 bp |
| 6 | Mint 1,000,000 of each token to account 0; initialize one pool per hook (fee 0.3%, tick spacing 60, price 1:1) and add liquidity in two ranges |
| 7 | Register `steady` and `bait` with hallmark: LP fee at most 0.3%, extra cost at most 30 bp in both directions. Bond 1 ETH each. Activate both |
| 8 | Mint 1,000,000 of each token to Anvil accounts 1, 2 and 3, for wallets used with the console |
| 9 | Write `contracts/deployments/local.json` (ignored by git) |

`FeeOnlyHook` is not used. It has no `owner()`, so under the ENSv2 namer rule no ordinary account can register it.

## 4. Generated addresses

On a fresh `anvil` with default settings, every run produces the same addresses. This was verified by restarting Anvil and comparing the manifests byte for byte.

| Contract | Address |
|---|---|
| PoolManager | `0x5FbDB2315678afecb367f032d93F642f64180aa3` |
| PoolModifyLiquidityTest | `0xe7f1725E7734CE288F8367e1Bb143E90bb3F0512` |
| token0 (DEMA) | `0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0` |
| token1 (DEMB) | `0xCf7Ed3AccA5a467e9e704C703E8D87F634fB0Fc9` |
| EthRegistryStub | `0xDc64a140Aa3E981100a9becA4E685f962f0cF6C9` |
| ReviewResolverStub | `0x5FC8d32690cc91D4c39d9d3abcBD16989F875707` |
| AssayRegistry | `0x0165878A594ca255338adfa4d48449f69242Eb8F` |
| AssayResolver | `0xa513E6E4b8f2a923D98304ec87F64353C4D5C853` |
| BondVault | `0x2279B7A0a67DB372996a5FaB50D91eAA73d2eBe6` |
| AssayRouter | `0x8A791620dd6260079BF849Dc5567aDC3F2FdC318` |
| `steady` hook (salt `0x481`) | `0xCc93eD6d693285EA9CF306d1Aa763F02e850c044` |
| `bait` hook (salt `0x151e`) | `0xe899108069ebe172d3022Cf4bb1CC47DC09dC044` |

Pool ids:
- `steady`: `0x05c17e2a0c16ee70f5a7af6d84381792eed7f12813bbf113f8d04a17f2e2233c`
- `bait`: `0x7f489e42e330d606a282bbaa78d36498e7ea9c20664fd39c11c26414dc969a42`

The deployment block is 1.

These addresses are local Anvil addresses, valid only on a fresh local chain. They change if the contracts' bytecode changes, so the manifest, not this table, is authoritative. The console must read addresses from the manifest through the SDK and never copy them from here.

## 5. Demonstration and verification

```
forge script script/DevStack.s.sol --sig "demo()" --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \
  --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
```

The demo sends two guarded swaps from account 0, each an exact input of 1 DEMA for DEMB:
1. A swap through `steady` (10 bp) executes.
2. The script raises `bait` to 75 bp and swaps through it. The swap is undone, and the violation is recorded: `bait` is suspended and its bond frozen.

Expected log: `steady outcome (0 = Executed): 0` and `bait outcome (1 = ViolationRecorded): 1`.

Measured values from that run, in DEMB base units:

| Quantity | Value |
|---|---|
| Baseline (CurveMeter, at the hallmark's maximum fee) | 996503243133298050 |
| Bound (D-003, 30 bp, floor) | 993513733403898155 |
| `steady`: delivered to the trader | 995506739890164752 (inside the envelope) |
| `bait`: measured actual (not delivered; the swap was undone) | 989029468809798315 (45 bp of the baseline past the bound) |

Check the result with `cast`:

```
R=http://127.0.0.1:8545; J=deployments/local.json
cast call $(jq -r .contracts.registry $J) 'statusOf(address)(uint8)' $(jq -r .hooks.steady.address $J) --rpc-url $R   # 2 (Active)
cast call $(jq -r .contracts.registry $J) 'statusOf(address)(uint8)' $(jq -r .hooks.bait.address $J) --rpc-url $R     # 3 (Suspended)
cast call $(jq -r .contracts.vault $J) 'isBonded(address)(bool)' $(jq -r .hooks.bait.address $J) --rpc-url $R         # false
cast logs --from-block 1 --address $(jq -r .contracts.registry $J) \
  'ViolationRecorded(address indexed hook, address indexed reporter, bytes32 evidenceHash, uint8 strikes)' --rpc-url $R
```

The demo runs once per fresh stack. A second run fails with `HookNotGuardable`, because `bait` is suspended. Reset to run it again.

Automated check: `forge test --match-path test/integration/DevStack.t.sol` runs the same deployment and demonstration steps without a node and asserts both outcomes.

## 6. Reset

Anvil keeps state only in memory:
1. Stop Anvil with Ctrl+C in terminal 1.
2. Start it again with `anvil`.
3. Rerun section 2.

The manifest is overwritten, with identical content. Nothing else needs cleaning; broadcast logs for chain 31337 are ignored by git.

Wallets connected to the console keep a per-chain nonce cache. After a reset, clear it, for example with "Clear activity tab data" in MetaMask's advanced settings. Otherwise the wallet signs with stale nonces.

## 7. Limitations

- **ENS is stubbed.** Names, `assay.*` records and reviews resolve through test stand-ins, not ENSv2. The console treats this network as `local-isolated`, with ENS features marked unavailable. A Sepolia-fork mode was in the original plan, but it needs a Sepolia RPC, so it is deferred, and it will never broadcast to Sepolia.
- **No Multicall3.** Clients must not assume batch calls on this chain.
- **The hooks are test fixtures.** `OwnedBaitHook` lets anyone change its fee. It exists to demonstrate an honest outcome and a violation, not as a production hook.

## 8. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `DevStack: local Anvil (chain id 31337) only` | The RPC URL is not a local Anvil. Use `http://127.0.0.1:8545` |
| `No associated wallet` or a signer error | `--unlocked --sender 0xf39F...2266` missing |
| `DevStack: hook deployment failed` | The chain has no CREATE2 deployer, for example a node started with `--disable-default-create2-deployer`. Use plain `anvil` |
| A revert on the first transaction, or different addresses | The chain is not fresh: account 0's nonce is not 0. Reset (section 6) |
| `DevStack: no stack at the manifest addresses` (demo) | Anvil was restarted after the deployment. Rerun section 2 |
| `HookNotGuardable` (demo) | The demo already ran on this chain. Reset |
| Compilation takes minutes | The first compile under `via_ir` on `/mnt/c` is slow; later runs use the cache |
