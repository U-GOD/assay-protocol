// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {PoolManager} from "v4-core/src/PoolManager.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {PoolModifyLiquidityTest} from "v4-core/src/test/PoolModifyLiquidityTest.sol";
import {AssayRegistry} from "../src/registry/AssayRegistry.sol";
import {AssayResolver} from "../src/registry/AssayResolver.sol";
import {AssayRouter} from "../src/router/AssayRouter.sol";
import {BondVault} from "../src/vault/BondVault.sol";
import {IAssayRegistry} from "../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../src/interfaces/IAssayRouter.sol";
import {IENSv2Registry} from "../src/interfaces/IENSv2Registry.sol";
import {OwnedBaitHook} from "../test/fixtures/hooks/OwnedBaitHook.sol";
import {EthRegistryStub, ReviewResolverStub} from "../test/utils/RecordsResolverStubs.sol";

/// @title DevStack: local development environment (frontend milestone F2, maintainer decision FD-3)
/// @notice Deploys the repository's Assay contracts, unchanged, on a local Anvil chain, with a fresh v4 PoolManager,
///         two mock ERC-20 tokens, and two demonstration hooks in their own pools, registered, bonded and active.
///         LOCAL ONLY: `run` refuses any chain id other than 31337. Never use it against a public network.
///
///         Demonstration hooks (both `OwnedBaitHook`, a test fixture that takes `feeBps` of the unspecified amount):
///         - `steady` takes 10 bp, inside its hallmark of 30 bp: guarded swaps execute.
///         - `bait` takes 0 bp until `demo()` raises it to 75 bp, past its hallmark of 30 bp: the guarded swap is undone
///           and a violation is recorded (the hook is suspended and its bond frozen).
///         `FeeOnlyHook` is not used: it has no `owner()`, so no ordinary account can register it (ENSv2 namer rule).
///
///         ENS: isolated mode. `EthRegistryStub` stands in for the `.eth` registry and `ReviewResolverStub` for the
///         review resolver, so ENS names, ENS records and reviews are test stand-ins, not ENSv2.
///
///         Usage (docs/frontend/DEVSTACK.md):
///           anvil
///           forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \
///             --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
///           forge script script/DevStack.s.sol --sig "demo()" --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \
///             --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
contract DevStack is Script {
    using PoolIdLibrary for PoolKey;

    // CREATE2_FACTORY (forge-std Base) is the deterministic deployer that Anvil predeploys.
    uint160 internal constant HOOK_FLAGS = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
    uint160 internal constant SQRT_PRICE_1_1 = 79228162514264337593543950336;
    uint24 internal constant POOL_FEE = 3000;
    int24 internal constant TICK_SPACING = 60;
    uint256 internal constant MIN_BOND = 0.05 ether;
    uint256 internal constant BOND = 1 ether;
    uint256 internal constant STEADY_FEE_BPS = 10;
    uint256 internal constant BAIT_FEE_BPS = 75;
    uint256 internal constant DEMO_AMOUNT = 1e18;
    uint256 internal constant MINT = 1_000_000e18;
    string internal constant MANIFEST = "deployments/local.json";

    struct Stack {
        address poolManager;
        address liquidityRouter;
        address token0;
        address token1;
        address ethRegistry;
        address reviewResolver;
        address registry;
        address resolver;
        address vault;
        address router;
        address steady;
        bytes32 steadySalt;
        address bait;
        bytes32 baitSalt;
    }

    // ------------------------------------------------------------------
    // Entry points
    // ------------------------------------------------------------------

    /// @notice Deploys the stack and writes `deployments/local.json`.
    function run() external {
        require(block.chainid == 31337, "DevStack: local Anvil (chain id 31337) only");
        uint256 firstBlock = block.number + 1;
        vm.startBroadcast();
        (, address operator,) = vm.readCallers();
        Stack memory s = _deployStack(operator);
        _fundAccounts(s);
        vm.stopBroadcast();
        _writeManifest(s, operator, firstBlock);
        _log(s);
    }

    /// @notice Two guarded swaps from the sender: one through `steady` (executes) and one through `bait` after its fee
    ///         is raised past the hallmark (violation recorded). Run once per fresh stack (`bait` is then suspended).
    function demo() external {
        require(block.chainid == 31337, "DevStack: local Anvil (chain id 31337) only");
        Stack memory s = _readManifest();
        vm.startBroadcast();
        (, address trader,) = vm.readCallers();
        (IAssayRouter.Outcome a, IAssayRouter.Outcome b) = _demo(s, trader);
        vm.stopBroadcast();
        console2.log("steady outcome (0 = Executed):", uint8(a));
        console2.log("bait outcome (1 = ViolationRecorded):", uint8(b));
    }

    // ------------------------------------------------------------------
    // Stack
    // ------------------------------------------------------------------

    /// @dev The caller is the deployer and becomes the operator of both hooks (it is their `owner()`).
    function _deployStack(address operator) internal returns (Stack memory s) {
        PoolManager manager = new PoolManager(operator);
        s.poolManager = address(manager);
        PoolModifyLiquidityTest liquidity = new PoolModifyLiquidityTest(manager);
        s.liquidityRouter = address(liquidity);

        MockERC20 a = new MockERC20("Assay Demo Token A", "DEMA", 18);
        MockERC20 b = new MockERC20("Assay Demo Token B", "DEMB", 18);
        (s.token0, s.token1) = address(a) < address(b) ? (address(a), address(b)) : (address(b), address(a));

        EthRegistryStub ethRegistry = new EthRegistryStub();
        s.ethRegistry = address(ethRegistry);
        s.reviewResolver = address(new ReviewResolverStub());

        AssayRegistry registry = new AssayRegistry(address(ethRegistry));
        s.registry = address(registry);
        s.resolver = address(new AssayResolver(registry, IENSv2Registry(address(ethRegistry)), s.reviewResolver));
        s.vault = address(new BondVault(registry, MIN_BOND));
        s.router = address(new AssayRouter(manager, registry, 256, 64));
        registry.initialize("assay", s.resolver, s.router, s.vault);
        ethRegistry.set("assay", s.registry, s.resolver);

        bytes memory initCode = abi.encodePacked(type(OwnedBaitHook).creationCode, abi.encode(manager, operator));
        (s.steady, s.steadySalt) = _deployHook(initCode, 0);
        (s.bait, s.baitSalt) = _deployHook(initCode, uint256(s.steadySalt) + 1);
        OwnedBaitHook(payable(s.steady)).setFeeBps(STEADY_FEE_BPS);

        MockERC20(s.token0).mint(operator, MINT);
        MockERC20(s.token1).mint(operator, MINT);
        MockERC20(s.token0).approve(s.liquidityRouter, type(uint256).max);
        MockERC20(s.token1).approve(s.liquidityRouter, type(uint256).max);
        _pool(s, s.steady);
        _pool(s, s.bait);

        IAssayRegistry.Hallmark memory hallmark = IAssayRegistry.Hallmark(POOL_FEE, 30, 30, 0);
        registry.register("steady", s.steady, hallmark, address(0));
        registry.register("bait", s.bait, hallmark, address(0));
        BondVault(payable(s.vault)).bond{value: BOND}(s.steady);
        BondVault(payable(s.vault)).bond{value: BOND}(s.bait);
        registry.activate(s.steady);
        registry.activate(s.bait);
    }

    /// @dev Searches salts from `start` for a CREATE2 address whose low 14 bits are exactly the hook's permissions,
    ///      then deploys through the factory. Deterministic: the same init code always yields the same salt.
    function _deployHook(bytes memory initCode, uint256 start) internal returns (address hook, bytes32 salt) {
        bytes32 codeHash = keccak256(initCode);
        for (uint256 i = start;; ++i) {
            salt = bytes32(i);
            hook = address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), CREATE2_FACTORY, salt, codeHash)))));
            if (uint160(hook) & Hooks.ALL_HOOK_MASK == HOOK_FLAGS) break;
        }
        (bool ok,) = CREATE2_FACTORY.call(abi.encodePacked(salt, initCode));
        require(ok && hook.code.length > 0, "DevStack: hook deployment failed");
    }

    function _key(Stack memory s, address hook) internal pure returns (PoolKey memory) {
        return PoolKey(Currency.wrap(s.token0), Currency.wrap(s.token1), POOL_FEE, TICK_SPACING, IHooks(hook));
    }

    function _pool(Stack memory s, address hook) internal {
        PoolKey memory k = _key(s, hook);
        IPoolManager(s.poolManager).initialize(k, SQRT_PRICE_1_1);
        PoolModifyLiquidityTest router = PoolModifyLiquidityTest(s.liquidityRouter);
        router.modifyLiquidity(k, ModifyLiquidityParams(-60_000, 60_000, 1e21, 0), "");
        router.modifyLiquidity(k, ModifyLiquidityParams(-600, 600, 1e21, bytes32(uint256(1))), "");
    }

    /// @dev Mints demo tokens to Anvil's default accounts 1 to 3, for wallets used with the console.
    function _fundAccounts(Stack memory s) internal {
        address[3] memory accounts = [
            0x70997970C51812dc3A010C7d01b50e0d17dc79C8,
            0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC,
            0x90F79bf6EB2c4f870365E785982E1f101E93b906
        ];
        for (uint256 i; i < accounts.length; ++i) {
            MockERC20(s.token0).mint(accounts[i], MINT);
            MockERC20(s.token1).mint(accounts[i], MINT);
        }
    }

    function _demo(Stack memory s, address trader) internal returns (IAssayRouter.Outcome a, IAssayRouter.Outcome b) {
        MockERC20(s.token0).approve(s.router, type(uint256).max);
        (a,,,) = AssayRouter(s.router).swap(_params(s, s.steady, trader));
        OwnedBaitHook(payable(s.bait)).setFeeBps(BAIT_FEE_BPS);
        (b,,,) = AssayRouter(s.router).swap(_params(s, s.bait, trader));
    }

    function _params(Stack memory s, address hook, address trader) internal view returns (IAssayRouter.GuardedSwap memory) {
        return IAssayRouter.GuardedSwap({
            key: _key(s, hook),
            zeroForOne: true,
            amountSpecified: -int256(DEMO_AMOUNT),
            sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1,
            limitAmount: 0,
            recipient: trader,
            deadline: block.timestamp + 1 hours,
            hookData: "",
            reporter: address(0)
        });
    }

    // ------------------------------------------------------------------
    // Manifest
    // ------------------------------------------------------------------

    function _writeManifest(Stack memory s, address operator, uint256 firstBlock) internal {
        string memory c = "contracts";
        vm.serializeAddress(c, "poolManager", s.poolManager);
        vm.serializeAddress(c, "liquidityRouter", s.liquidityRouter);
        vm.serializeAddress(c, "ethRegistryStub", s.ethRegistry);
        vm.serializeAddress(c, "reviewResolverStub", s.reviewResolver);
        vm.serializeAddress(c, "registry", s.registry);
        vm.serializeAddress(c, "resolver", s.resolver);
        vm.serializeAddress(c, "vault", s.vault);
        string memory contracts = vm.serializeAddress(c, "router", s.router);

        string memory t = "tokens";
        vm.serializeAddress(t, "token0", s.token0);
        string memory tokens = vm.serializeAddress(t, "token1", s.token1);

        string memory h = "hooks";
        vm.serializeString(h, "steady", _hookJson("steady", s, s.steady, s.steadySalt, STEADY_FEE_BPS));
        string memory hooks = vm.serializeString(h, "bait", _hookJson("bait", s, s.bait, s.baitSalt, 0));

        string memory m = "manifest";
        vm.serializeString(m, "network", "local-isolated");
        vm.serializeUint(m, "chainId", block.chainid);
        vm.serializeUint(m, "deploymentBlock", firstBlock);
        vm.serializeAddress(m, "operator", operator);
        vm.serializeString(m, "parentLabel", "assay");
        vm.serializeString(m, "contracts", contracts);
        vm.serializeString(m, "tokens", tokens);
        string memory json = vm.serializeString(m, "hooks", hooks);
        vm.writeJson(json, MANIFEST);
    }

    function _hookJson(string memory label, Stack memory s, address hook, bytes32 salt, uint256 feeBps)
        internal
        returns (string memory)
    {
        vm.serializeAddress(label, "address", hook);
        vm.serializeBytes32(label, "salt", salt);
        vm.serializeBytes32(label, "poolId", PoolId.unwrap(_key(s, hook).toId()));
        vm.serializeUint(label, "initialFeeBps", feeBps);
        return vm.serializeString(label, "hallmark", "maxLpFeePips 3000, maxExtraBps 30 both directions");
    }

    function _readManifest() internal view returns (Stack memory s) {
        string memory json = vm.readFile(MANIFEST);
        require(vm.parseJsonUint(json, ".chainId") == block.chainid, "DevStack: manifest is for another chain");
        s.poolManager = vm.parseJsonAddress(json, ".contracts.poolManager");
        s.token0 = vm.parseJsonAddress(json, ".tokens.token0");
        s.token1 = vm.parseJsonAddress(json, ".tokens.token1");
        s.router = vm.parseJsonAddress(json, ".contracts.router");
        s.steady = vm.parseJsonAddress(json, ".hooks.steady.address");
        s.bait = vm.parseJsonAddress(json, ".hooks.bait.address");
        require(s.router.code.length > 0, "DevStack: no stack at the manifest addresses; run the deployment first");
    }

    function _log(Stack memory s) internal pure {
        console2.log("PoolManager      ", s.poolManager);
        console2.log("AssayRegistry    ", s.registry);
        console2.log("AssayResolver    ", s.resolver);
        console2.log("BondVault        ", s.vault);
        console2.log("AssayRouter      ", s.router);
        console2.log("token0           ", s.token0);
        console2.log("token1           ", s.token1);
        console2.log("steady hook      ", s.steady);
        console2.log("bait hook        ", s.bait);
        console2.log("Manifest written to deployments/local.json");
    }
}
