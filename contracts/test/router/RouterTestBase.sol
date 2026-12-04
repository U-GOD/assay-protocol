// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "v4-core/test/utils/Deployers.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {MockBondVault} from "../utils/MockBondVault.sol";

/// @title RouterTestBase
/// @notice Shared setup for router tests: a fresh PoolManager, two tokens, the registry wired to a mock vault, and
///         the router. Hooks register themselves (the ENSv2 namer rule allows an account to name itself), so the
///         hook address is also its operator in these tests.
abstract contract RouterTestBase is Test, Deployers {
    using StateLibrary for IPoolManager;

    uint32 internal constant TEST_MAX_STEPS = 1000;
    uint32 internal constant TEST_MAX_CROSSINGS = 100;

    AssayRegistry internal registry;
    MockBondVault internal vault;
    AssayRouter internal router;
    address internal trader = makeAddr("trader");
    address internal recipient = makeAddr("recipient");

    function setUp() public virtual {
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();
        registry = new AssayRegistry(makeAddr("ethRegistry"));
        vault = new MockBondVault();
        vault.setRegistry(address(registry));
        router = new AssayRouter(manager, registry, TEST_MAX_STEPS, TEST_MAX_CROSSINGS);
        registry.initialize("assay", makeAddr("assayResolver"), address(router), address(vault));
        _fund(trader, 1e30);
        vm.startPrank(trader);
        MockERC20(Currency.unwrap(currency0)).approve(address(router), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(router), type(uint256).max);
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    function _fund(address who, uint256 amount) internal {
        MockERC20(Currency.unwrap(currency0)).mint(who, amount);
        MockERC20(Currency.unwrap(currency1)).mint(who, amount);
    }

    function _hookAddress(uint160 flags, uint16 salt) internal pure returns (address) {
        return address(flags | (uint160(salt) << 144));
    }

    function _deployHook(string memory artifact, bytes memory args, uint160 flags, uint16 salt)
        internal
        returns (address h)
    {
        h = _hookAddress(flags, salt);
        deployCodeTo(artifact, args, h);
    }

    /// @dev Initializes a pool at price 1 and adds a wide and a narrow position (tick spacing 60).
    function _pool(address hook, uint24 fee) internal returns (PoolKey memory k) {
        k = PoolKey(currency0, currency1, fee, 60, IHooks(hook));
        manager.initialize(k, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-60_000, 60_000, 1e21, 0), "");
        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-600, 600, 1e21, bytes32(uint256(1))), "");
    }

    function _hallmark(uint24 maxFee, uint16 bps) internal pure returns (IAssayRegistry.Hallmark memory) {
        return IAssayRegistry.Hallmark(maxFee, bps, bps, 0);
    }

    function _activate(address hook, string memory label, IAssayRegistry.Hallmark memory h) internal {
        vm.prank(hook);
        registry.register(label, hook, h, address(0));
        vault.setBonded(hook, true);
        vm.prank(hook);
        registry.activate(hook);
    }

    function _params(PoolKey memory k, bool zeroForOne, int256 amountSpecified)
        internal
        view
        returns (IAssayRouter.GuardedSwap memory)
    {
        return IAssayRouter.GuardedSwap({
            key: k,
            zeroForOne: zeroForOne,
            amountSpecified: amountSpecified,
            sqrtPriceLimitX96: zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1,
            limitAmount: amountSpecified < 0 ? 0 : type(uint256).max,
            recipient: recipient,
            deadline: block.timestamp + 1 hours,
            hookData: "",
            reporter: address(0)
        });
    }

    function _swap(IAssayRouter.GuardedSwap memory p)
        internal
        returns (IAssayRouter.Outcome outcome, uint256 amountIn, uint256 amountOut)
    {
        vm.prank(trader);
        (outcome, amountIn, amountOut,) = router.swap(p);
    }

    function _bal(Currency c, address who) internal view returns (uint256) {
        return MockERC20(Currency.unwrap(c)).balanceOf(who);
    }

    function _nonConforming(IAssayRouter.NonConformity reason) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(IAssayRouter.NonConforming.selector, reason);
    }

    function _status(address hook) internal view returns (IAssayRegistry.Status) {
        return registry.statusOf(hook);
    }
}
