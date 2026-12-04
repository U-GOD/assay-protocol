// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {CurveMeter} from "../../src/meter/CurveMeter.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {RouterTestBase} from "./RouterTestBase.sol";
import {FeeOnlyHook} from "../utils/FeeOnlyHook.sol";
import {SwapExecutor} from "../utils/SwapExecutor.sol";
import {MockBondVault} from "../utils/MockBondVault.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";

/// @title AssayRouter functional tests (milestone M2.3)
/// @notice Input validation, guard checks, trader limits, settlement, and equality between guarded execution and a
///         plain PoolManager swap for an honest hook.
contract AssayRouterTest is RouterTestBase {
    FeeOnlyHook internal hook;
    PoolKey internal k;
    SwapExecutor internal executor;

    function setUp() public override {
        super.setUp();
        hook = FeeOnlyHook(_deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x01));
        k = _pool(address(hook), 3000);
        _activate(address(hook), "honest", _hallmark(3000, 0));
        executor = new SwapExecutor(manager);
        _fund(address(executor), 1e30);
    }

    // ------------------------------------------------------------------
    // Guarded execution equals a plain swap for an honest hook
    // ------------------------------------------------------------------

    function _compareWithPlainSwap(bool zeroForOne, int256 amountSpecified) internal {
        uint256 snap = vm.snapshotState();
        BalanceDelta d = executor.exec(k, SwapParams(zeroForOne, amountSpecified, _params(k, zeroForOne, 1).sqrtPriceLimitX96));
        vm.revertToState(snap);

        Currency inC = zeroForOne ? currency0 : currency1;
        Currency outC = zeroForOne ? currency1 : currency0;
        uint256 traderInBefore = _bal(inC, trader);
        uint256 recipientOutBefore = _bal(outC, recipient);

        (IAssayRouter.Outcome outcome, uint256 amountIn, uint256 amountOut) =
            _swap(_params(k, zeroForOne, amountSpecified));

        int128 dIn = zeroForOne ? d.amount0() : d.amount1();
        int128 dOut = zeroForOne ? d.amount1() : d.amount0();
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed));
        assertEq(amountIn, uint256(uint128(-dIn)), "amountIn");
        assertEq(amountOut, uint256(uint128(dOut)), "amountOut");
        assertEq(traderInBefore - _bal(inC, trader), amountIn, "trader paid");
        assertEq(_bal(outC, recipient) - recipientOutBefore, amountOut, "recipient received");
        assertEq(_bal(currency0, address(router)), 0);
        assertEq(_bal(currency1, address(router)), 0);
    }

    function test_exactIn_zeroForOne_matchesPlainSwap() public {
        _compareWithPlainSwap(true, -1e18);
    }

    function test_exactIn_oneForZero_matchesPlainSwap() public {
        _compareWithPlainSwap(false, -3e17);
    }

    function test_exactOut_zeroForOne_matchesPlainSwap() public {
        _compareWithPlainSwap(true, 2e18);
    }

    function test_exactOut_oneForZero_matchesPlainSwap() public {
        _compareWithPlainSwap(false, 5e17);
    }

    function test_emitsGuardedSwapExecuted() public {
        vm.expectEmit(true, true, true, false, address(router));
        emit IAssayRouter.GuardedSwapExecuted(k.toId(), address(hook), trader, 0, 0, 0, 0);
        _swap(_params(k, true, -1e18));
    }

    // ------------------------------------------------------------------
    // Input validation
    // ------------------------------------------------------------------

    function test_revert_deadline() public {
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.deadline = block.timestamp - 1;
        vm.prank(trader);
        vm.expectRevert(IAssayRouter.DeadlineExpired.selector);
        router.swap(p);
    }

    function test_revert_zeroAmount() public {
        vm.prank(trader);
        vm.expectRevert(IAssayRouter.ZeroAmount.selector);
        router.swap(_params(k, true, 0));
    }

    function test_revert_nativeCurrency() public {
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.key.currency0 = Currency.wrap(address(0));
        vm.prank(trader);
        vm.expectRevert(IAssayRouter.UnsupportedCurrency.selector);
        router.swap(p);
    }

    function test_revert_zeroRecipient() public {
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.recipient = address(0);
        vm.prank(trader);
        vm.expectRevert(IAssayRouter.InvalidRecipient.selector);
        router.swap(p);
    }

    function test_constructor_rejectsZeroCaps() public {
        vm.expectRevert(IAssayRouter.InvalidCaps.selector);
        new AssayRouter(manager, registry, 0, 1);
        vm.expectRevert(IAssayRouter.InvalidCaps.selector);
        new AssayRouter(manager, registry, 1, 0);
    }

    // ------------------------------------------------------------------
    // Guard checks
    // ------------------------------------------------------------------

    function _guardFailure(IAssayRouter.GuardFailure reason) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(IAssayRouter.HookNotGuardable.selector, reason);
    }

    function test_guard_hooklessPool() public {
        PoolKey memory plain = _pool(address(0), 500);
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotActive));
        router.swap(_params(plain, true, -1e18));
    }

    function test_guard_unregisteredHook() public {
        address other = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x02);
        PoolKey memory k2 = _pool(other, 3000);
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotActive));
        router.swap(_params(k2, true, -1e18));
    }

    function test_guard_registeredButNotActive() public {
        address other = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x03);
        PoolKey memory k2 = _pool(other, 3000);
        vm.prank(other);
        registry.register("pending", other, _hallmark(3000, 0), address(0));
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotActive));
        router.swap(_params(k2, true, -1e18));
    }

    function test_guard_suspended() public {
        vm.prank(address(router));
        registry.recordViolation(address(hook), trader, bytes32("x"));
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotActive));
        router.swap(_params(k, true, -1e18));
    }

    function test_guard_notBonded() public {
        vault.setBonded(address(hook), false);
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotBonded));
        router.swap(_params(k, true, -1e18));
    }

    // ------------------------------------------------------------------
    // Limits, baseline and caps
    // ------------------------------------------------------------------

    function test_traderLimit_exactIn() public {
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.limitAmount = 1e18; // more than the pool can give after fees
        vm.prank(trader);
        vm.expectPartialRevert(IAssayRouter.LimitNotMet.selector);
        router.swap(p);
    }

    function test_traderLimit_exactOut() public {
        IAssayRouter.GuardedSwap memory p = _params(k, true, 1e18);
        p.limitAmount = 1e18; // less than the input needed after fees
        vm.prank(trader);
        vm.expectPartialRevert(IAssayRouter.LimitNotMet.selector);
        router.swap(p);
    }

    function test_traderLimit_errorCarriesAmounts() public {
        uint256 snap = vm.snapshotState();
        (,, uint256 out) = _swap(_params(k, true, -1e18));
        vm.revertToState(snap);
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.limitAmount = out + 1;
        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(IAssayRouter.LimitNotMet.selector, out, out + 1));
        router.swap(p);
    }

    function test_baselinePartialFill_isNonConforming() public {
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e24);
        p.sqrtPriceLimitX96 = TickMath.getSqrtPriceAtTick(-10);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.BaselinePartialFill));
        router.swap(p);
    }

    function test_meterCaps_revertNonConforming() public {
        // A separate deployment whose router allows a single loop step.
        AssayRegistry reg2 = new AssayRegistry(makeAddr("ethRegistry"));
        MockBondVault v2 = new MockBondVault();
        AssayRouter r2 = new AssayRouter(manager, reg2, 1, 100);
        reg2.initialize("assay", makeAddr("assayResolver"), address(r2), address(v2));
        vm.prank(address(hook));
        reg2.register("honest", address(hook), _hallmark(3000, 0), address(0));
        v2.setBonded(address(hook), true);
        vm.prank(address(hook));
        reg2.activate(address(hook));

        vm.startPrank(trader);
        MockERC20(Currency.unwrap(currency0)).approve(address(r2), type(uint256).max);
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.StepLimitExceeded.selector, uint32(1)));
        r2.swap(_params(k, true, -1e22)); // crosses the narrow position's boundary: more than one step
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // Entry points that must not be callable by others
    // ------------------------------------------------------------------

    function test_measuredHop_onlySelf() public {
        vm.expectRevert(IAssayRouter.NotSelf.selector);
        router.measuredHop(k, SwapParams(true, -1, TickMath.MIN_SQRT_PRICE + 1), "", 0, 0);
    }

    function test_unlockCallback_onlyPoolManager() public {
        vm.expectRevert(IAssayRouter.NotPoolManager.selector);
        router.unlockCallback("");
    }
}
