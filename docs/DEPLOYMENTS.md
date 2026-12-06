# External deployments and pinned versions

This file is the only source of external addresses for Assay. The SDK and scripts generate their address modules from it. Do not copy addresses from ENS or Uniswap documentation: the ENS documentation and the `main` branch deployment files listed a stale ENSv2 Sepolia set at the time of writing (see "Superseded addresses" below).

Every address here was checked on-chain. Code hashes are `keccak256` of the runtime bytecode returned by `eth_getCode`. If a startup check (`contracts/script/CheckDeployments.s.sol`, milestone M0.4) finds a different code hash, stop and investigate before using the address.

- Network: Ethereum Sepolia, chain ID `11155111`
- Code hashes recorded at block `12268217` (2026-12-04)
- Fork tests pin block `12265490` (the block G3 ran against)

## Pinned source versions

| Component | Repository | Commit | Notes |
|---|---|---|---|
| Uniswap v4-core | `github.com/Uniswap/v4-core` | `bea7f6d1c11cd5dc4f0d5151ffa37a1c239feee6` (2026-10-23) | submodule `contracts/lib/v4-core`; G1 validated against this commit |
| forge-std | nested in v4-core | `1de6eecf821de7fe2c908cc48d3ab3dced20717f` | |
| solmate | nested in v4-core | `4b47a19038b798b4a33d9749d25e570443520647` | |
| OpenZeppelin contracts | nested in v4-core | `dbb6104ce834628e473d2173bbc9d47f81a9eec3` | |
| ENS contracts-v2 (live on Sepolia) | `github.com/ensdomains/contracts-v2` | `0f10caf50054f1af96197350aed6a4f072e4f205`, branch `deploy/mainnet-v2-20261002` | reference only, not imported (D-006) |
| ENS contracts-v2 `main` | same | `48b3e2d39513b9dd32ef1850877a29009bc807b9` (2026-07-03) | NOT what is deployed; its PermissionedResolver API differs from the live one |

## ENSv2 (live set used by the Universal Resolver)

Resolution path: `UniversalResolverProxy` delegates to `ManagedUniversalResolverProxy`, which uses `UniversalResolverV2Impl`, whose `ROOT_REGISTRY()` is `RootRegistry`; `RootRegistry.getSubregistry("eth")` is `ETHRegistry`. All verified on-chain.

| Contract | Address | Code size (bytes) | Code hash |
|---|---|---|---|
| UniversalResolverProxy | `0xeEeEEEeE14D718C2B47D9923Deab1335E144EeEe` | 2491 | `0xf7ead24f8e5e731683ed38f7cd5052db9e3e8150fb2b5bc76c1a1bb450af74c5` |
| ManagedUniversalResolverProxy | `0x6d80F2172CFdEc5730fE683860C33d26fC42e6F1` | 2612 | `0xba6ae56546e53515a294152a398155a1094ef337abdb76bc541f2d78744b4b12` |
| UniversalResolverV2 implementation | `0x24E1D8e068620B647CA097f961A61055f4f42D72` | 18792 | `0xba000662dd1e21589f13962b7d6c23638d040698cb74006e1f9d78fd10a74753` |
| UniversalHelper | `0xd453e5Bdb62CC3beA84341B1e306319C8Ffd7DFe` | 4933 | `0xd17b5810abdbed29895e6f0b91e887e8ac132a2715ccc76e017eb3705dd392ca` |
| RootRegistry | `0xB458D6a3a77919449d03e7A6903C26827c1eC43f` | 16000 | `0xddb7698fc2857f7a9e726491025fead241791f113a19714149db8cbf87688e98` |
| ETHRegistry (`.eth` PermissionedRegistry) | `0xD4eBcbBdF463C9c45784603Db0dDD499BC44A8B4` | 16000 | `0xddb7698fc2857f7a9e726491025fead241791f113a19714149db8cbf87688e98` |
| ETHRegistrar | `0xf633e7FC17e2bbE0D0965D18ec1821dcB754a3d3` | 8037 | `0xb025a7edb8e81862c2d28857211a7a91c1fb2b17c5bcf28b983987067f083c2a` |
| MockUSDC (registration payment, 6 decimals, public `mint`) | `0x240b0316Df57887DBBE58b586508b19e633a14aa` | 4309 | `0xa9a4749f886f5035336f6e16dce5ca6f339ae73f76e94ad4b8f46a447dc335f3` |
| PermissionedResolver implementation | `0x115eb53F0c60696633855F90b138178Fb40b2b2C` | 15608 | `0x02d6c15c6443251e5d3c5acbd971d66057c8e13ee0d0f046d5c65cd27a20b007` |
| VerifiableFactory | `0xDa70306C98E97eCe36F997a21368e53298572991` | 1524 | `0x141dc0d5ee8c60ae9b9cce12c870d3babc28719602238ee0f77016a9f1916265` |
| ReverseRegistrarAdapter | `0x56Bce5E727FAa9D237341Bb5B9E8a03D5919779d` | 1929 | `0xafadb0a563552339f2cc7736aabfc9f5ac32f194de57cd1a2af299356a5f128e` |
| DefaultReverseRegistrarAdapter | `0x36f97328e843e37520cbF530e9402791c2754066` | 1973 | `0x41f86a0a4a15a366d92b3fbcbc05d840eff7b7aec9aaee084df6595e53367f6d` |

Facts verified about this set:

- `ETHRegistrar.MIN_COMMITMENT_AGE()` is 60 seconds. Registration of a 12-character label for 365 days cost 8.000021 MockUSDC on the fork.
- `ReverseRegistrarAdapter.REVERSE_REGISTRAR()` is `0xA0a1AbcDAe1a2a4A2EF8e9113Ff0e02DD81DC0C6` and the adapter is a controller there. `DefaultReverseRegistrarAdapter.DEFAULT_REVERSE_REGISTRAR()` is `0x4F382928805ba0e23B30cFB75fC9E848e82DFD47` and the adapter is a controller there.
- The live PermissionedResolver implementation exposes `initialize((address,uint256)[],bytes[])`, `grantSetterRoles(bytes,address)` and `setText(bytes,string,string)`. Roles granted through `grantSetterRoles` are scoped to one record key across every name on the resolver instance. It does not expose the `authorize*Roles` functions found on the `main` branch.
- Registry navigation (`findParentRegistry`, `findCanonicalName`, `findRegistries`) is on `UniversalHelper`, not on the Universal Resolver.
- Observed on a fork at block `12273310` (2026-12-05, `AssayEnsForkTest`): after a `.eth` name expires, `getSubregistry` returns zero and the Universal Resolver reverts for every name below it. The label became available again 28 days after expiry (not yet on day 27), at a total price (registration plus premium) of about 99.95 million MockUSDC for a 12-character label at that moment.
- The public endpoint `https://ethereum-sepolia-rpc.publicnode.com` refuses state older than a few thousand blocks (archive request, HTTP 403): block `12265490` was refused on 2026-12-05, and so was `12273310` a few hours after it was current. Fork tests at the pinned block need an archive endpoint; otherwise run them at a current block (`SEPOLIA_FORK_BLOCK`).
- `ETHRegistrar` renewal (contracts-v2 `0f10caf`, `AbstractETHRegistrar`): `renew((string label, uint64 duration, bytes32 referrer), address paymentToken)` and `renewBatch` are public; the caller pays. Live values read on 2026-12-05: `GRACE_PERIOD()` = 2,419,200 s (28 days), `MIN_RENEW_DURATION()` = 1 s, `MIN_REGISTER_DURATION()` = 2,419,200 s. Renewal by an unrelated account kept owner, subregistry and resolver on a fork (D-025).

## Uniswap v4 and related (Sepolia)

| Contract | Address | Code size | Code hash |
|---|---|---|---|
| PoolManager | `0xE03A1074c86CFeDd5C142C4F04F1a1536e203543` | 24009 | `0x09930125a49f5b95caf8052991cc14d1240dca8b43f42b899115b86867e4bce1` |
| PositionManager | `0x429ba70129df741B2Ca2a85BC3A2a3328e5c09b4` | 23877 | `0xcffd746f78c2b50aafd19076bbe9c48f14446e5248fc5d76b9b4896610e51aab` |
| StateView | `0xE1Dd9c3fA50EDB962E442f60DfBc432e24537E4C` | 3531 | `0xaaed3db8eb8ebde8014ce4c8a3938496687f4c6374e17a7d735288f6c65ceb9e` |
| V4Quoter | `0x68aFa8b853cAa7a2D40B0F6AEE5C4DbC147C8244` | 6118 | `0x698eeec378aa59d0631fbe4ab7668bd74dbed160f1c370e6b2d976011a2f8fae` |
| Universal Router 2.1.2 | `0x7E4f6c5e954Da5c61B3423D81E2277431Ac043f3` | 24380 | `0x6959fe4bd59d006ce09ec87807835c28bb7dcc3f89854390c398e4e381638c7c` |
| Permit2 | `0x000000000022D473030F116dDEE9F6B43aC78BA3` | 9152 | `0x96d9f5c3f0fb0423426b7f970186235b7347027f4e5c19c40c412b7d97fc3751` |
| ERC-8004 IdentityRegistry | `0x8004A818BFB912233c491871b3d84c89A494BD9e` | 130 | `0xd0e45b1d89fa9b6cc7e97c1f155d64180e5c232aaccf9900ef9d4fd738c02b41` |

Open: the deployed Sepolia PoolManager has not yet been compared with a build of the pinned v4-core commit. Milestone M2.4 (fork tests) must confirm that CurveMeter matches the deployed PoolManager, not only a locally deployed one.

## Superseded addresses (do not use)

These appear in the ENS documentation and in `contracts/deployments/sepolia` on the ENS `main` branch. They have code, but they are not on the live Universal Resolver's resolution path, and the two adapters are not controllers of the reverse registrars. A name registered through the stale registrar is invisible to the live Universal Resolver (observed in G3).

| Contract | Address | Code hash |
|---|---|---|
| ETHRegistrar (stale) | `0xa4449a0dD2b83007553D9b1d28b583A46A805a30` | `0x8dc481b63b6759205c84491689017b49f22bde7b145300b06603252a0a0237cc` |
| ETHRegistry (stale) | `0x67b728a792e789a8978b30cF1b3b641f19354b43` | `0x8dbdfe7d4a6f20bf7daba09121a794af227c681ba3f072a84c44ac0db71fe0f8` |
| ReverseRegistrarAdapter (stale) | `0x94E64e29e25533F93Ba0a430646Ae42CB47bf8F3` | `0xaad348e4da764fe011627251109b5d01206a8908d4581c326b44f41a32bdacc8` |
| DefaultReverseRegistrarAdapter (stale) | `0x1F7B9461D17D5cF43553253C6b78d252D9575954` | `0xf3f6811ec4cf8fe284acb251d24b35713045f6cc4d0ca0db448572661bf681d7` |
| RootRegistry (stale, main-branch file) | `0x11b5bfbe9078d826b1edbdd1cfc12f5828d9f50c` | not recorded |

## Assay deployments

### Sepolia (chain 11155111), deployed 2026-12-06

Deployed with the maintainer's approval (M4.4), following `docs/RELEASE.md` section 2. Phase 1 used 127,458 gas, phase 2 58,804,747 gas in 11 transactions, the same as both fork rehearsals. `check()` passed after phase 2, and the demo `check()` returned both hooks active. Manifests: `contracts/deployments/sepolia.json` and `contracts/deployments/sepolia-demo.json`. Nothing is deployed on Ethereum mainnet.

| Contract | Address | Runtime code hash |
|---|---|---|
| AssayRegistry | `0x1A0179eBDD7e09A0CF53E65e5BB8f59227f5b48F` | `0x5d03532d38d8b72a5c56ed2a6c6c31eb83c47c0ab7c4e334cc72af0003e38266` |
| BondVault | `0x7710509f33D310C132bAC4bD5A666dB27AFfD9B0` | `0xd151a2bcca07cca02b23500525c33f3b449b68d0d550d8c564bd6ce48438fc82` |
| AssayResolver | `0x36F4E39AaB1Af3111D1A79aB8f153e8A34B9d966` | `0x73b6d227f1f2366223a3bc7d55c351e92babb6c0910f8a9a950afafc55ab85d9` |
| AssayRouter | `0xe1E3e0db4A969a2695784c8b2E824c4b7386DC2C` | `0x2d2399a35ed8001ba18876905eb07a5950a87a175b674dfc3b9670474f3bed3a` |
| Review resolver (ERC-1967 proxy) | `0x16caA404d96D2388A33E062b31f85cd5EAE32CDb` | `0xbe9b134a80964cfc56296969a5847cf361c6e214365fb210324ada41b9c55b5a` |
| Review resolver implementation (live ENS `PermissionedResolver`) | `0x115eb53F0c60696633855F90b138178Fb40b2b2C` | |

Parent name `assay.eth`, token id `43378946746703824798663506605516892964776486874072218536218210749752325177344`, expiry 2111905728 on-chain. `deploymentBlock` 12281192. Deployer `0x277DcB2e1130711029ba35d7bdf414328d5105EC`, review administrator `0x2deC9a68C72F6157D367E84f9bA414F2ab80AF7D`.

| Phase | Transaction | Block | What |
|---|---|---|---|
| 1 | `0x3fbcfec31d29b6eea04e6d5b1c70292e9bbb81ba4083a0a4ddb13576c8f5de3a` | 12281186 | commit |
| 2 | `0xc16201b896c76dd74207802b8de1272cf45610a842544abd6221883ce2e55628` | 12281196 | create ERC1967Proxy |
| 2 | `0x2cb8b7819930cf1d3b50349a2eb0faebc5b9ef01fead674768580102874de38e` | 12281197 | create AssayRegistry |
| 2 | `0x856be1a55a731f2a856121e79bedead67b81341d81b794e640ba4c4d3b887696` | 12281198 | create BondVault |
| 2 | `0x02a0e1b82243877ecdb3f63badb181661318e644fbc4b840672f672fb902a5cd` | 12281199 | create AssayResolver |
| 2 | `0xdaf67919232cbf8ada74492335a682f3c0e6332f4ee1f01f21b3aebf05a9f8f5` | 12281200 | create AssayRouter |
| 2 | `0x81e5dfbc4cc4c29520eb894887f04e2859e649a3dc44c44c9a3b271f1d2a5b1b` | 12281201 | AssayRegistry.initialize |
| 2 | `0x692c2735aa28d1f8d32cf2fb194837d0cf33672b672c993a4b3791581619b092` | 12281202 | MockUSDC.mint (registration price) |
| 2 | `0xedc5287f063fb512eaeac4a9c0bd15d0279ef0e64e34261d5f89f98870a3d267` | 12281203 | MockUSDC.approve (to the ETHRegistrar) |
| 2 | `0x15e80d81eb09bc1d01682e925656d59c069290eb2e19e5136a8d911aa7eedd3b` | 12281204 | ETHRegistrar.register (`assay.eth`, owner AssayRegistry) |
| 2 | `0xa5613d409c2725e7faccdf3daedb36a632a6d2b3cc0acf257648046a09cb9333` | 12281205 | review resolver: administrator role to `REVIEW_ADMIN` |
| 2 | `0x554e0c02b8e4a02a10dd76210a60e93a543ede0500eadac7ea3067ebbcb818f7` | 12281206 | review resolver: deployer gives up the administrator role |

Demo stack (`deployments/sepolia-demo.json`):

| Item | Address |
|---|---|
| DEMA (token0) | `0xB44E2D11FEcAF05937F62f6ff9de51F732DeA94e` |
| DEMB (token1) | `0xDA199B7e967761a3a1E134FB905E021e42bb6a01` |
| Liquidity router (v4 `PoolModifyLiquidityTest`) | `0xC1798F232b74aa9682210c202C4eeca7793586Ea` |
| `steady.assay.eth` (`AssayDemoHook`, 10 bp at deployment) | `0xC81BBDac9Ca92be418fbEC4E0dE2EF382944c044`, pool `0x0333d16a3f2eef7faf5ac89d06a699586c86238d405577b56433ab217ca2423d` |
| `bait.assay.eth` (`AssayDemoHook`, 0 bp at deployment) | `0xB7b9Ad5AbAAda7eE54DEBbd77951E2971ec78044`, pool `0xa359a553a2c289aa11a43e93e066deb58366f3691bc4834b62d191e652d6fb17` |

Demo stack: 23 transactions, blocks 12281227 to 12281250, 29,805,665 gas, two bonds of 0.05 ETH.

The manifest's `parentExpiry` (2111905572) comes from forge's simulation before broadcast, 156 seconds earlier than the registration that was mined; the on-chain expiry above, returned by `check()`, is authoritative.

The demo stack was deployed with one trader in `DEMO_TRADERS`, so it sent 23 transactions instead of the rehearsal's 25 (two fewer token mints).

The deployment procedure is `contracts/script/Deploy.s.sol` (M4.1; usage in its contract notice and the plan). Its preflight requires the runtime code hashes recorded above for the PoolManager, RootRegistry, ETHRegistry, ETHRegistrar, MockUSDC, UniversalHelper and the PermissionedResolver implementation; a changed hash stops the deployment. A deployment writes `contracts/deployments/sepolia.json` (deployer, first nonce, every address, ENS commitment, parent token id and expiry, and `deploymentBlock`); after a live deployment its addresses and code hashes are copied here.

### Configuration

Connection settings and deployment parameters come from the environment; signing does not.

1. Copy the template and fill in the required values (`.env` is ignored by git; never commit it):

   ```
   cp .env.example .env
   ```

   | Key | Required | Purpose |
   |---|---|---|
   | `SEPOLIA_RPC_URL` | yes | RPC endpoint for every command below and for the fork tests. Treat it as a secret if it embeds an API key. |
   | `DEPLOYER` | yes | Address of the signing account (an address, not a key). |
   | `PARENT_LABEL` | yes | Parent `.eth` label (Q-005). |
   | `PARENT_DURATION` | yes | Parent registration length in seconds, at least 2,419,200 (D-025). |
   | `PARENT_SECRET` | yes | 32 random bytes for the ENS commitment: `echo 0x$(openssl rand -hex 32)`. Private until the registration is mined; not written to the manifest. |
   | `REVIEW_ADMIN` | yes | Review resolver administrator after setup, or the zero address to renounce (Q-006). |
   | `MIN_BOND` | no | Minimum bond in wei; default 0.05 ether. |
   | `REVIEWERS`, `REVIEWER_IDS` | no | Initial reviewers, comma-separated, same length; default none. |
   | `DEPLOYMENT_FILE` | no | Manifest path relative to `contracts/`; default `deployments/sepolia.json`. |
   | `SEPOLIA_FORK_BLOCK` | no | Tests only: fork block for the fork suites. |
   | `DEMO_OPERATOR` | demo stack only | Signing address for `SepoliaDemo.s.sol`; owns and operates the demo hooks and pays their bonds. |
   | `DEMO_BOND` | no | Bond per demo hook in wei; default the vault's `MIN_BOND`. |
   | `DEMO_TRADERS` | no | Accounts that receive demo tokens, comma-separated. |
   | `DEMO_STEADY_LABEL`, `DEMO_BAIT_LABEL` | no | Demo hook labels; default `steady` and `bait`. |
   | `DEMO_FILE` | no | Demo manifest path relative to `contracts/`; default `deployments/sepolia-demo.json`. |

   Every placeholder in the template is invalid on purpose, so a required value left unfilled stops the script before anything is signed. There is no Etherscan key: no script verifies contracts.

2. Signing is separate. Use a Foundry encrypted keystore (recommended) or a hardware wallet, never a private key in `.env` or on the command line:

   ```
   cast wallet import assay-deployer --interactive
   cast wallet address --account assay-deployer   # must equal DEPLOYER
   ```

3. Load `.env` into the shell. Forge, run from `contracts/`, does not read the repository-root `.env` by itself, and the shell needs the values for `$SEPOLIA_RPC_URL` and `$DEPLOYER`:

   ```
   cd contracts
   set -a; source ../.env; set +a
   ```

4. Validate without signing or broadcasting:

   ```
   forge script script/Deploy.s.sol --tc Deploy --sig "config()"
   forge script script/Deploy.s.sol --tc Deploy --sig "preflight()" --rpc-url $SEPOLIA_RPC_URL
   ```

   `config()` parses the environment only, and prints `keccak256(PARENT_SECRET)` in place of the secret (DR-04). `preflight()` also checks the chain, every pinned code hash, ENS routing, the label's availability and the duration, and prints the planned addresses and the registration price; it writes nothing. A missing, malformed or placeholder value fails with the variable's name.

5. The deployment phases follow; they are described in the next three sections. Broadcasting is the live deployment (M4.4) and needs the maintainer's approval.

### Simulations: always use a separate manifest (DR-03)

`commit()` and `deployAndRegister()` write the manifest every time they run, including simulations without `--broadcast`. Against the default `deployments/sepolia.json` this can do damage in two ways:
- A simulated `deployAndRegister()` records `"stage": "registered"` although nothing happened on chain.
- A simulated `commit()` run after the real commit replaces the real plan. Phase 2 then refuses with `NonceMoved`, which is safe, but the real plan is gone from the file.

So every simulation, of either phase, must set `DEPLOYMENT_FILE` to a path under `deployments/dry-run/` (gitignored):

```
DEPLOYMENT_FILE=deployments/dry-run/commit-sim.json \
  forge script script/Deploy.s.sol --tc Deploy --sig "commit()" \
  --rpc-url $SEPOLIA_RPC_URL --account assay-deployer --sender $DEPLOYER
```

Only the two live broadcasts below use the default `deployments/sepolia.json`. A phase-2 simulation also needs the commitment to exist on chain, so it can run only after the live phase 1. Phase 2 reads its plan from the manifest file, so to simulate it, first copy `deployments/sepolia.json` to a dry-run path and point `DEPLOYMENT_FILE` at the copy. `preflight()` and `check()` write nothing.

### Live run: `--slow` is required (DR-01)

Replace `assay-deployer` with your keystore account name. Run from `contracts/` with `.env` loaded:

```
# Phase 1: the ENS commitment (one transaction)
forge script script/Deploy.s.sol --tc Deploy --sig "commit()" \
  --rpc-url $SEPOLIA_RPC_URL --account assay-deployer --sender $DEPLOYER --broadcast --slow

# Phase 2: at least 60 s and well within 1 day after phase 1 is mined (11 transactions)
forge script script/Deploy.s.sol --tc Deploy --sig "deployAndRegister()" \
  --rpc-url $SEPOLIA_RPC_URL --account assay-deployer --sender $DEPLOYER --broadcast --slow

# Mandatory afterwards: read-only check of the chain
forge script script/Deploy.s.sol --tc Deploy --sig "check()" --rpc-url $SEPOLIA_RPC_URL
```

Why `--slow` matters:
- Phase 2 is 11 transactions with nonces fixed during forge's simulation:
  1. the five creations (review resolver proxy, registry, vault, resolver, router);
  2. `initialize`, the MockUSDC mint and approve, and `register`;
  3. the review resolver role changes.

  `register` names the predicted registry address as the owner and subregistry of the parent name.
- Without `--slow`, forge 1.9.0 sends the whole sequence as one batch. It does not compare the account's on-chain nonce first, and it reports a reverted transaction only after sending everything. If the registry creation reverts or loses its nonce, the later transactions still execute. `initialize` then calls an address with no code, which succeeds and does nothing, and `register` succeeds too. The parent name ends up registered for the full `PARENT_DURATION` to an address that has no code and never can, so the label is lost for that time.
- With `--slow`, forge sends one transaction at a time and waits for each receipt. It checks the on-chain nonce before each send and stops at the first reverted transaction, so `register` is never sent after a failed creation.

Nonce discipline: do not use the deployer account for anything else (another wallet, another script, another app) from phase 1 until `check()` passes. Before phase 2, compare forge's "Estimated amount required" with the deployer's balance.

Commitment window: phase 2 refuses to start once less than 1 hour is left before the commitment's 1-day maximum age (`COMMITMENT_MARGIN`, DR-07). Run it within minutes of the 60-second wait.

### Gas and funding (measured; replaces the DR-11 estimate)

The M4.1 review estimated phase 2 at about 9 to 10 M gas. That figure came from the test environment and is wrong for Sepolia today. Measured from receipts on an Anvil fork of Sepolia at block 12,279,441 (2026-12-06), with `sepolia-fork-rehearsal.sh`:

| Step | Transactions | Gas used | Gas limits forge sets (its balance check) | Largest single limit |
|---|---|---|---|---|
| Phase 1, `commit()` | 1 | 127,458 | 186,407 | 186,407 |
| Phase 2, `deployAndRegister()` | 11 | 58,804,747 | 76,661,548 | 26,638,508 (router creation) |
| Demo stack, `SepoliaDemo.s.sol` | 25 | 30,086,189 | 42,156,010 | 9,891,115 |
| `raiseBait()` (violation demonstration) | 1 | 126,614 (`cast estimate` on the fork) | | |

Live Sepolia agrees: `cast estimate` against Sepolia gives 20,654,956 gas for the router creation and 14,418,284 for the registry, against 20,491,160 and 14,303,596 on the fork. Sepolia does not cap a transaction's gas limit at 2^24: 329 of the 19,792 transactions in blocks 12,279,318 to 12,279,467 had limits above 16,777,216, up to 100,000,000. The block gas limit is 200,000,000.

Funding, at the base fee of about 0.001 gwei seen on 2026-12-06:
- Deployment (phases 1 and 2): about 0.0001 ETH. Forge requires about 0.00012 ETH in the account for phase 2. The deployer's 0.09 ETH covers the deployment alone unless the max fee goes above about 1.17 gwei.
- Demo stack: two bonds at the 0.05 ETH minimum, 0.1 ETH, plus about 0.00005 ETH of gas.
- Together: about 0.1002 ETH, which the 0.09 ETH balance does not cover; the demo stack stops with `OutOfFunds` (seen in the rehearsal). Fund the operator with at least 0.11 ETH; 0.2 ETH is recommended. A violation burns 80% of the frozen bond and the suspended hook cannot be bonded again, so a second violation demonstration needs a new hook and another bond.

### After phase 2: `check()` and recovery (DR-02)

The post-deployment checks inside `deployAndRegister()` run only in forge's local simulation, before anything is sent. Only `check()` verifies the chain. Run it after every phase-2 broadcast, even one that reports success. A clean deployment ends with `check()` passing.

`check()` also verifies that the registry is the only holder of the parent name's routing roles (`isOnlyAssignee`, DR-05 (a)), the condition under which `AssayResolver` answers canonically.

If phase 2 stops partway, do not run `deployAndRegister()` again: it refuses with `NonceMoved` because the deployer's nonce has moved. Use the transaction list in `contracts/broadcast/Deploy.s.sol/11155111/deployAndRegister-latest.json` and the explorer to see what landed, then act on the matching case:

| What happened | What to do |
|---|---|
| Transactions were not sent or were dropped (RPC failure, interrupted run), and none reverted | Re-run the same phase-2 command with `--resume` added. It re-sends the saved signed sequence with its original nonces. Never use `--resume` after a transaction has reverted. |
| A creation reverted (review resolver, registry, vault, resolver or router) | `--slow` stopped there. The planned addresses and the commitment can no longer be completed, because the commitment names the predicted registry and resolver addresses. Start again with a fresh phase 1: run `preflight()`, then the live `commit()`, which plans from the current nonce. The contracts already created are abandoned. Keep the old manifest and broadcast files for the record. |
| All five creations and `initialize` landed, but `register` reverted (price change, expired commitment, out of gas), and the label is still available | Register by hand with the original parameters. Call `ETHRegistrar.register(label, registry, PARENT_SECRET, registry, resolver, PARENT_DURATION, MockUSDC, 0x0)`, using the manifest's `registry` and `resolver` addresses, after minting and approving `getRegisterPrice` in MockUSDC. Any account can send it. If the commitment is older than 1 day, first send `commit` again with the same commitment from the manifest, then wait 60 s. Then finish the review resolver hand-off below, and run `check()`. |
| `register` landed, but `--slow` stopped before the review resolver role changes | Finish the hand-off from the deployer account on the review resolver proxy. Grant each reviewer, if any, as `ReviewResolverSetup.grantReviewers` does. Then, if `REVIEW_ADMIN` differs from the deployer, call `grantRootRoles(ROLE_SET_TEXT_ADMIN, REVIEW_ADMIN)` (skipped when renouncing) and `revokeRootRoles(ROLE_SET_TEXT_ADMIN, DEPLOYER)`. `ROLE_SET_TEXT_ADMIN` is `1 << 132`. Run `check()`. |
| A third party registered the label after the creations | Stop. `AssayRegistry.initialize` is one-shot, so the deployed set stays bound to that label and cannot be moved. The only recovery is a full redeployment under a new label, which is a maintainer decision (Q-005). |

`PARENT_SECRET` stays sensitive until `register` is mined. It appears in `-vvvv` traces and in the phase-2 broadcast files (DR-04), so don't share those before then. `config()` no longer prints it. Every `contracts/broadcast/*/11155111/` log is ignored by git, so a commit or an editor's automatic sync cannot publish it; record transaction hashes and blocks here instead. Keep `.env` and the broadcast logs out of anything shared.

### Deployment block

`deployAndRegister()` writes `deploymentBlock` into the manifest: the block its simulation ran against, so every phase-2 transaction lands after it. The SDK and the console read events from that block, and refuse a manifest without one. It is a lower bound, not the block of the first creation; after the live run, also record the first creation's block from the phase-2 broadcast log here. A phase-1 manifest has no `deploymentBlock`.

### Demo stack: `SepoliaDemo.s.sol` (after `check()` passes)

`contracts/script/SepoliaDemo.s.sol` gives the deployment something to guard. It reads `deployments/sepolia.json`, refuses one whose stage is not `registered`, and checks the chain, the pinned PoolManager and its code hash, the registry wiring and the labels before anything is signed. It then, from `DEMO_OPERATOR`:
1. creates two test tokens, DEMA and DEMB (solmate `MockERC20`, 18 decimals, open `mint`: anyone can mint them), and a `PoolModifyLiquidityTest` router for liquidity;
2. creates two `AssayDemoHook`s (`contracts/script/demo/AssayDemoHook.sol`) with permissions `afterSwap` and `afterSwapReturnDelta`: `steady` takes 10 bp, `bait` takes nothing until its owner raises it;
3. initializes one pool per hook on the pinned PoolManager (fee 0.3%, tick spacing 60, price 1:1) and adds liquidity in two ranges;
4. registers both hooks with the hallmark "LP fee at most 0.3%, extra cost at most 30 bp in both directions", bonds `DEMO_BOND` each and activates them;
5. mints 10,000 of each token to every `DEMO_TRADERS` account, and writes `deployments/sepolia-demo.json`.

`AssayDemoHook` is not the local `OwnedBaitHook` fixture, which lets anyone change its fee or make it call any contract. Only its immutable `owner` (the operator) can change the fee or withdraw what it collected; the fee is capped at 500 bp; `afterSwap` accepts only the PoolManager; it has no arbitrary call and holds no ETH. It is a demonstration hook and is not audited.

Every contract is created through the deterministic CREATE2 deployer (`0x4e59b44847b379578588920cA78FbF26c0B4956C`, present on Sepolia), and every step reads the chain first and skips what is already done. Recovery after any partial run is to run the same command again: nothing is created twice and no hook is bonded twice. A suspended hook is left as it is.

```
# Read-only: the addresses a run would use
forge script script/SepoliaDemo.s.sol --sig "preflight()" --rpc-url $SEPOLIA_RPC_URL
# The stack (25 transactions on a fresh run)
forge script script/SepoliaDemo.s.sol --rpc-url $SEPOLIA_RPC_URL \
  --account assay-deployer --sender $DEMO_OPERATOR --broadcast --slow
# Read-only: both hooks deployed, registered by the operator, with liquidity; returns status and fee
forge script script/SepoliaDemo.s.sol --sig "check()" --rpc-url $SEPOLIA_RPC_URL
# Violation demonstration, when ready to record it: bait to 75 bp, then a guarded swap through bait in the console
forge script script/SepoliaDemo.s.sol --sig "raiseBait()" --rpc-url $SEPOLIA_RPC_URL \
  --account assay-deployer --sender $DEMO_OPERATOR --broadcast --slow
```

If another hook already holds a label, the run stops with `LabelTaken` before signing; choose other labels with `DEMO_STEADY_LABEL` and `DEMO_BAIT_LABEL`.

A suspended hook cannot be bonded again. For a second violation demonstration, create a new bait hook: set `DEMO_BAIT_LABEL` to a new label and `DEMO_BAIT_SALT_START` to one more than `hooks.bait.salt` in the demo manifest, and run the stack again. Only the new hook is created, registered and bonded.

Tests: `forge test --match-path test/fork/SepoliaDemo.fork.t.sol` (needs `SEPOLIA_RPC_URL`) deploys the protocol with `Deploy`'s phases and the stack with this script inside a fork, then checks an executed swap, a recorded violation, a second run that changes nothing, a taken label, and the hook's owner and PoolManager restrictions.

### Rehearsal on a Sepolia fork

The whole sequence can be rehearsed without signing anything. `script/sepolia-fork-rehearsal.sh` refuses any RPC that is not a loopback Anvil fork of Sepolia, impersonates the deployer instead of using a key, replaces `PARENT_SECRET` with a throwaway value, writes manifests under `deployments/dry-run/` and broadcast logs under `cache/`. On the fork only, it gives the operator `FORK_OPERATOR_BALANCE` (default 0.2 ETH), the balance it should be funded with.

```
anvil --fork-url "$SEPOLIA_RPC_URL" --host 127.0.0.1 --port 8556 --silent     # terminal 1
cd contracts; set -a; source ../.env; set +a; script/sepolia-fork-rehearsal.sh  # terminal 2
```

Do not run it between the two live phases: it reuses forge's cache entries for `Deploy.s.sol` on chain 11155111.

### Console for Sepolia

The console reads addresses only from the manifest, through the SDK. Previews use `eth_simulateV1`, which Infura does not support; the console's Sepolia endpoint is PublicNode (`https://ethereum-sepolia-rpc.publicnode.com`, checked on 2026-12-06: `eth_simulateV1`, browser CORS, 2,000-block log ranges), set in `console/src/config/networks.ts` and overridable at build time with `NEXT_PUBLIC_SEPOLIA_RPC_URL`. That value is inlined into the browser bundle: never put a key in it.

```
cd console
pnpm build:sepolia && pnpm start:sepolia          # deployments/sepolia.json, PublicNode, port 3104
pnpm build:sepolia-fork && pnpm e2e:sepolia-fork  # the rehearsal manifest and the fork on 127.0.0.1:8556
```

`e2e:sepolia-fork` runs the browser flow on the rehearsed fork: the deployment and hooks read from the manifest's deployment block, preview, exact approval, an executed guarded swap decoded from its receipt, a refused fee change by a non-owner, the owner's fee change, a predicted and recorded violation with the bond frozen, and the suspended pool refused.
