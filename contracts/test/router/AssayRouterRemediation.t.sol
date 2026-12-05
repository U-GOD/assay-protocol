// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {LPFeeLibrary} from "v4-core/src/libraries/LPFeeLibrary.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {Vm} from "forge-std/Vm.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {RouterTestBase} from "./RouterTestBase.sol";
import {FeeOnlyHook} from "../utils/FeeOnlyHook.sol";
import {BaitHook} from "../fixtures/hooks/BaitHook.sol";
import {RebateHook} from "../fixtures/hooks/RebateHook.sol";

/// @title Regression tests for the M2.6 router findings F-01, F-04 and F-05
/// @notice docs/reviews/M2.6-security-review.md section 10. Uses the mock vault (registry and router are real).
contract AssayRouterRemediationTest is RouterTestBase {
    uint160 internal constant BEFORE = Hooks.BEFORE_SWAP_FLAG;
    uint160 internal constant AFTER_DELTA = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
    uint24 internal constant DYNAMIC = LPFeeLibrary.DYNAMIC_FEE_FLAG;

    address internal attacker = makeAddr("attacker");
    address internal alice = makeAddr("alice");

    function _assertNothingRecorded(address hook) internal view {
        assertEq(vault.violationCalls(), 0, "vault called");
        assertEq(uint8(registry.statusOf(hook)), uint8(IAssayRegistry.Status.Active), "status changed");
        assertEq(registry.record(hook).strikes, 0, "strike");
        assertTrue(vault.bonded(hook), "bond touched");
    }

    function _poolWith(address hook, uint24 fee, int24 tickSpacing) internal returns (PoolKey memory k) {
        k = PoolKey(currency0, currency1, fee, tickSpacing, IHooks(hook));
        manager.initialize(k, SQRT_PRICE_1_1);
        int24 w = (60_000 / tickSpacing) * tickSpacing;
        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-w, w, 1e21, 0), "");
    }

    /// An honest hook that has no fee logic and cannot set any fee: BaitHook with feeBps 0.
    function _honest(uint16 salt) internal returns (BaitHook h) {
        h = BaitHook(_deployHook("BaitHook.sol:BaitHook", abi.encode(manager), AFTER_DELTA, salt));
        _activate(address(h), string(abi.encodePacked("honest", vm.toString(uint256(salt)))), _hallmark(3000, 0));
    }

    // ------------------------------------------------------------------
    // F-01: static fee relative to the hallmark
    // ------------------------------------------------------------------

    function test_F01_staticFeeBelowMax_executes() public {
        BaitHook h = _honest(0x101);
        (IAssayRouter.Outcome o,,) = _swap(_params(_poolWith(address(h), 2999, 60), true, -1e18));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        _assertNothingRecorded(address(h));
    }

    function test_F01_staticFeeAtMax_executes() public {
        BaitHook h = _honest(0x102);
        (IAssayRouter.Outcome o,,) = _swap(_params(_poolWith(address(h), 3000, 60), true, 1e18));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        _assertNothingRecorded(address(h));
    }

    function test_F01_staticFeeAboveMax_isNonConforming() public {
        BaitHook h = _honest(0x103);
        PoolKey memory k = _poolWith(address(h), 3001, 60);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.PoolFeeAboveHallmark));
        router.swap(_params(k, true, -1e18));
        _assertNothingRecorded(address(h));
    }

    function test_F01_attackerPoolOnHonestHook_isNonConforming() public {
        BaitHook h = _honest(0x104);
        // The attacker's own tokens and a 1% static fee on the honest hook (the exploit of F-01).
        vm.startPrank(attacker);
        MockERC20 ta = new MockERC20("A", "A", 18);
        MockERC20 tb = new MockERC20("B", "B", 18);
        vm.stopPrank();
        (Currency c0, Currency c1) = address(ta) < address(tb)
            ? (Currency.wrap(address(ta)), Currency.wrap(address(tb)))
            : (Currency.wrap(address(tb)), Currency.wrap(address(ta)));
        PoolKey memory bad = PoolKey(c0, c1, 10_000, 60, IHooks(address(h)));
        manager.initialize(bad, SQRT_PRICE_1_1);
        ta.mint(address(this), 1e30);
        tb.mint(address(this), 1e30);
        ta.approve(address(modifyLiquidityRouter), type(uint256).max);
        tb.approve(address(modifyLiquidityRouter), type(uint256).max);
        modifyLiquidityRouter.modifyLiquidity(bad, ModifyLiquidityParams(-60_000, 60_000, 1e21, 0), "");
        IAssayRouter.GuardedSwap memory p = _params(bad, true, -1e18);
        vm.prank(attacker);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.PoolFeeAboveHallmark));
        router.swap(p);
        _assertNothingRecorded(address(h));
    }

    function test_F01_staticFeeAboveMax_cheatingHookIsAlsoNotRecorded() public {
        // A pool whose static fee already breaks the hallmark cannot be measured at all: the guarded swap is refused
        // before anything runs, whatever the hook does. Traders are protected (nothing executes); no one is slashed.
        BaitHook h = _honest(0x105);
        h.setFeeBps(500);
        PoolKey memory k = _poolWith(address(h), 3001, 60);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.PoolFeeAboveHallmark));
        router.swap(_params(k, true, -1e18));
        _assertNothingRecorded(address(h));
    }

    // ------------------------------------------------------------------
    // F-01: dynamic fees are set only by the hook and stay measured
    // ------------------------------------------------------------------

    function _dynamicHook(uint16 salt) internal returns (FeeOnlyHook h, PoolKey memory k) {
        h = FeeOnlyHook(_deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), BEFORE, salt));
        k = _poolWith(address(h), DYNAMIC, 60);
        _activate(address(h), string(abi.encodePacked("dyn", vm.toString(uint256(salt)))), _hallmark(3000, 0));
    }

    function test_F01_dynamicFeeWithinHallmark_executes() public {
        (FeeOnlyHook h, PoolKey memory k) = _dynamicHook(0x111);
        h.setDynamic(k, 2000);
        (IAssayRouter.Outcome o,,) = _swap(_params(k, true, -1e18));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        _assertNothingRecorded(address(h));
    }

    function test_F01_dynamicFeeAboveHallmark_isViolation() public {
        (FeeOnlyHook h, PoolKey memory k) = _dynamicHook(0x112);
        h.setDynamic(k, 5000); // set by the hook itself
        (IAssayRouter.Outcome o,,) = _swap(_params(k, true, -1e18));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(vault.violationCalls(), 1);
        assertEq(uint8(registry.statusOf(address(h))), uint8(IAssayRegistry.Status.Suspended));
    }

    function test_F01_dynamicOverrideAboveHallmark_isViolation() public {
        (FeeOnlyHook h, PoolKey memory k) = _dynamicHook(0x113);
        h.setOverride(5000 | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        (IAssayRouter.Outcome o,,) = _swap(_params(k, true, 1e18));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.ViolationRecorded));
    }

    function test_F01_attackerDynamicPoolOnHonestHook_cannotSetFee() public {
        BaitHook h = _honest(0x114);
        PoolKey memory k = _poolWith(address(h), DYNAMIC, 60);
        // Only the hook can set a dynamic fee; the pool's creator cannot.
        vm.prank(attacker);
        vm.expectRevert(IPoolManager.UnauthorizedDynamicLPFeeUpdate.selector);
        manager.updateDynamicLPFee(k, 50_000);
        (IAssayRouter.Outcome o,,) = _swap(_params(k, true, -1e18)); // initial dynamic fee is 0
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        _assertNothingRecorded(address(h));
    }

    /// Any pool configuration a third party can choose (static fee at or below the hallmark, or dynamic; tick spacing;
    /// starting price; liquidity layout; swap direction, size and mode) on an honest hook either executes or is
    /// refused; it never records a violation.
    /// forge-config: default.fuzz.runs = 512
    /// forge-config: deep.fuzz.runs = 5000
    function testFuzz_F01_attackerPoolConfig_neverFramesHonestHook(
        uint24 feeSeed,
        bool dynamic,
        uint16 spacingSeed,
        int24 startTick,
        int24 lowerSeed,
        int24 upperSeed,
        uint128 liquidity,
        bool zeroForOne,
        uint96 amount,
        bool exactOut
    ) public {
        BaitHook h = _honest(0x120);
        uint24 fee = dynamic ? DYNAMIC : uint24(bound(feeSeed, 0, 3000));
        int24 ts = int24(int256(bound(spacingSeed, 1, 1000)));
        startTick = int24(bound(startTick, -100_000, 100_000));
        PoolKey memory k = PoolKey(currency0, currency1, fee, ts, IHooks(address(h)));
        manager.initialize(k, TickMath.getSqrtPriceAtTick(startTick));
        int24 maxT = (TickMath.MAX_TICK / ts) * ts;
        int24 lo = (int24(bound(lowerSeed, -200_000, 199_000)) / ts) * ts;
        int24 hi = (int24(bound(upperSeed, int256(lo) + 1, 200_000)) / ts) * ts;
        if (hi <= lo) hi = lo + ts;
        if (hi > maxT) return;
        liquidity = uint128(bound(liquidity, 1e15, 1e24));
        try modifyLiquidityRouter.modifyLiquidity(
            k, ModifyLiquidityParams(lo, hi, int256(uint256(liquidity)), 0), ""
        ) {} catch {
            return;
        }
        int256 amt = int256(bound(amount, 1e6, 1e21));
        IAssayRouter.GuardedSwap memory p = _params(k, zeroForOne, exactOut ? amt : -amt);
        // The pool is the attacker's; the swap is sent from a funded, approved account.
        vm.prank(trader);
        (bool ok, bytes memory ret) = address(router).call(abi.encodeCall(router.swap, (p)));
        if (ok) {
            (IAssayRouter.Outcome o,,,) = abi.decode(ret, (IAssayRouter.Outcome, uint256, uint256, uint256));
            assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed), "honest hook framed");
        }
        assertEq(vault.violationCalls(), 0, "violation recorded against an honest hook");
    }

    // ------------------------------------------------------------------
    // F-04: exact-output accounting when the hook pays part, all or more than the input
    // ------------------------------------------------------------------

    function _rebate(uint16 salt) internal returns (RebateHook h, PoolKey memory k) {
        h = RebateHook(_deployHook("RebateHook.sol:RebateHook", abi.encode(manager), AFTER_DELTA, salt));
        _fund(address(h), 1e30);
        k = _pool(address(h), 3000);
        _activate(address(h), string(abi.encodePacked("rebate", vm.toString(uint256(salt)))), _hallmark(3000, 0));
    }

    /// Input B of an exact-output swap of 1e18 currency1 for currency0 with no rebate.
    function _baseInput(RebateHook h, PoolKey memory k) internal returns (uint256 b) {
        uint256 snap = vm.snapshotState();
        h.setRebate(0);
        (, b,) = _swap(_params(k, true, 1e18));
        vm.revertToState(snap);
    }

    function _exactOutWithRebate(RebateHook h, PoolKey memory k, uint256 rebate)
        internal
        returns (uint256 amountIn, uint256 amountOut, uint256 refund, uint256 traderPaid, uint256 recv0, uint256 recv1)
    {
        h.setRebate(rebate);
        uint256 t0 = _bal(currency0, trader);
        uint256 r0 = _bal(currency0, recipient);
        uint256 r1 = _bal(currency1, recipient);
        IAssayRouter.GuardedSwap memory p = _params(k, true, 1e18);
        vm.prank(trader);
        IAssayRouter.Outcome o;
        (o, amountIn, amountOut, refund) = router.swap(p);
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        traderPaid = t0 - _bal(currency0, trader);
        recv0 = _bal(currency0, recipient) - r0;
        recv1 = _bal(currency1, recipient) - r1;
        assertEq(_bal(currency0, address(router)), 0);
        assertEq(_bal(currency1, address(router)), 0);
    }

    function test_F04_exactOutput_ordinaryInput() public {
        (RebateHook h, PoolKey memory k) = _rebate(0x131);
        uint256 b = _baseInput(h, k);
        (uint256 aIn, uint256 aOut, uint256 refund, uint256 paid, uint256 r0, uint256 r1) = _exactOutWithRebate(h, k, 0);
        assertEq(aIn, b);
        assertEq(paid, b);
        assertEq(aOut, 1e18);
        assertEq(r1, 1e18);
        assertEq(refund, 0);
        assertEq(r0, 0);
    }

    function test_F04_exactOutput_rebateOneBelowInput() public {
        (RebateHook h, PoolKey memory k) = _rebate(0x132);
        uint256 b = _baseInput(h, k);
        (uint256 aIn,, uint256 refund, uint256 paid, uint256 r0,) = _exactOutWithRebate(h, k, b - 1);
        assertEq(aIn, 1);
        assertEq(paid, 1);
        assertEq(refund, 0);
        assertEq(r0, 0);
    }

    function test_F04_exactOutput_zeroInputDelta() public {
        (RebateHook h, PoolKey memory k) = _rebate(0x133);
        uint256 b = _baseInput(h, k);
        (uint256 aIn, uint256 aOut, uint256 refund, uint256 paid, uint256 r0, uint256 r1) = _exactOutWithRebate(h, k, b);
        assertEq(aIn, 0);
        assertEq(paid, 0);
        assertEq(refund, 0);
        assertEq(r0, 0);
        assertEq(aOut, 1e18);
        assertEq(r1, 1e18);
    }

    function test_F04_exactOutput_overpaymentByOne() public {
        (RebateHook h, PoolKey memory k) = _rebate(0x134);
        uint256 b = _baseInput(h, k);
        (uint256 aIn,, uint256 refund, uint256 paid, uint256 r0,) = _exactOutWithRebate(h, k, b + 1);
        assertEq(aIn, 0);
        assertEq(paid, 0);
        assertEq(refund, 1);
        assertEq(r0, 1);
    }

    function test_F04_exactOutput_largeOverpayment_eventAndReturn() public {
        (RebateHook h, PoolKey memory k) = _rebate(0x135);
        uint256 b = _baseInput(h, k);
        h.setRebate(b + 7e18);
        IAssayRouter.GuardedSwap memory p = _params(k, true, 1e18);
        p.limitAmount = 0; // the trader accepts paying nothing; before the fix this reverted with LimitNotMet
        vm.expectEmit(true, true, true, false, address(router));
        emit IAssayRouter.GuardedSwapExecuted(k.toId(), address(h), trader, 0, 1e18, 7e18, 0);
        vm.prank(trader);
        (, uint256 aIn, uint256 aOut, uint256 refund) = router.swap(p);
        assertEq(aIn, 0);
        assertEq(aOut, 1e18);
        assertEq(refund, 7e18);
        assertLt(aIn, 1 << 128, "no wrapped amount");
    }

    function test_F04_exactOutput_eventDataEqualsReturnValues() public {
        (RebateHook h, PoolKey memory k) = _rebate(0x136);
        uint256 b = _baseInput(h, k);
        h.setRebate(b + 3);
        vm.recordLogs();
        vm.prank(trader);
        (, uint256 aIn, uint256 aOut, uint256 refund) = router.swap(_params(k, true, 1e18));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 found;
        for (uint256 i; i < logs.length; i++) {
            if (logs[i].emitter != address(router) || logs[i].topics[0] != IAssayRouter.GuardedSwapExecuted.selector) {
                continue;
            }
            found++;
            (uint256 eIn, uint256 eOut, uint256 eRefund, uint256 eBase) =
                abi.decode(logs[i].data, (uint256, uint256, uint256, uint256));
            assertEq(eIn, aIn);
            assertEq(eOut, aOut);
            assertEq(eRefund, refund);
            assertEq(eBase, b, "baseline is the hook-free input");
        }
        assertEq(found, 1);
        assertEq(aIn, 0);
        assertEq(refund, 3);
    }

    function test_F04_exactInput_rebateAddsToOutput() public {
        (RebateHook h, PoolKey memory k) = _rebate(0x137);
        uint256 snap = vm.snapshotState();
        (,, uint256 base) = _swap(_params(k, true, -1e18));
        vm.revertToState(snap);
        h.setRebate(5e17);
        vm.prank(trader);
        (, uint256 aIn, uint256 aOut, uint256 refund) = router.swap(_params(k, true, -1e18));
        assertEq(aIn, 1e18);
        assertEq(aOut, base + 5e17);
        assertEq(refund, 0);
    }

    // ------------------------------------------------------------------
    // F-05: explicit reporter
    // ------------------------------------------------------------------

    function _bait(uint16 salt) internal returns (BaitHook h, PoolKey memory k) {
        h = BaitHook(_deployHook("BaitHook.sol:BaitHook", abi.encode(manager), AFTER_DELTA, salt));
        h.setFeeBps(50);
        k = _pool(address(h), 3000);
        _activate(address(h), string(abi.encodePacked("bait", vm.toString(uint256(salt)))), _hallmark(3000, 10));
    }

    function test_F05_explicitReporterIsRecorded() public {
        (BaitHook h, PoolKey memory k) = _bait(0x141);
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.reporter = alice;
        vm.expectEmit(true, true, true, false, address(router));
        emit IAssayRouter.ViolationDetected(k.toId(), address(h), alice, bytes32(0), _emptyEvidence());
        vm.prank(trader);
        router.swap(p);
        assertEq(vault.lastReporter(), alice);
    }

    function test_F05_zeroReporterMeansCaller() public {
        (, PoolKey memory k) = _bait(0x142);
        _swap(_params(k, true, -1e18));
        assertEq(vault.lastReporter(), trader);
    }

    /// Only a byte-for-byte replay is bound to the named reporter. The field is not authentication: a sender that
    /// rewrites it is paid instead (M26RemediationRouterReview.test_N02_frontRunnerRewritesReporterField, D-022).
    function test_F05_verbatimReplayPaysTheNamedReporter() public {
        (, PoolKey memory k) = _bait(0x143);
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.reporter = alice;
        // Another account replays the same calldata unchanged.
        _fund(attacker, 1e30);
        vm.startPrank(attacker);
        MockERC20(Currency.unwrap(currency0)).approve(address(router), type(uint256).max);
        router.swap(p);
        vm.stopPrank();
        assertEq(vault.lastReporter(), alice, "the bounty follows the named reporter, not the sender");
    }

    function _emptyEvidence() internal pure returns (IAssayRouter.ViolationEvidence memory e) {}
}
