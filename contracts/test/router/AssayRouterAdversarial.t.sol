// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Vm} from "forge-std/Vm.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "v4-core/src/libraries/LPFeeLibrary.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {RouterTestBase} from "./RouterTestBase.sol";
import {FeeOnlyHook} from "../utils/FeeOnlyHook.sol";
import {BaitHook} from "../fixtures/hooks/BaitHook.sol";
import {InHookSandwichHook} from "../fixtures/hooks/InHookSandwichHook.sol";
import {ReturnBombHook} from "../fixtures/hooks/ReturnBombHook.sol";
import {PartialFillHook} from "../fixtures/hooks/PartialFillHook.sol";
import {CustomCurveHook} from "../fixtures/hooks/CustomCurveHook.sol";
import {ReentrantHook} from "../fixtures/hooks/ReentrantHook.sol";
import {ReentrantToken} from "../fixtures/tokens/ReentrantToken.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {ScopeFreeRegistryStub} from "../utils/ScopeFreeRegistryStub.sol";

/// @title G2 gate: AssayRouter under adversarial hooks (milestone M2.3)
/// @notice Acceptance (docs/IMPLEMENTATION_PLAN.md M2.3): harmful hooks within a clean measurement are recorded as
///         violations with no tokens moved; hook failures, gas griefing, forged payloads, partial fills and
///         re-entry are non-conforming and record nothing; honest hooks execute within their envelope.
///         Invariants I-3, I-4, I-5 (PoolManager.unlock reverts unless every delta is settled) and I-11.
contract AssayRouterAdversarialTest is RouterTestBase {
    using StateLibrary for IPoolManager;

    uint160 internal constant BEFORE = Hooks.BEFORE_SWAP_FLAG;
    uint160 internal constant AFTER_DELTA = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    struct Snapshot {
        uint160 sqrtPriceX96;
        uint256 trader0;
        uint256 trader1;
        uint256 recipient0;
        uint256 recipient1;
        uint256 pm0;
        uint256 pm1;
    }

    function _snap(PoolKey memory k) internal view returns (Snapshot memory s) {
        (s.sqrtPriceX96,,,) = manager.getSlot0(k.toId());
        s.trader0 = _bal(currency0, trader);
        s.trader1 = _bal(currency1, trader);
        s.recipient0 = _bal(currency0, recipient);
        s.recipient1 = _bal(currency1, recipient);
        s.pm0 = _bal(currency0, address(manager));
        s.pm1 = _bal(currency1, address(manager));
    }

    function _assertUnchanged(Snapshot memory a, Snapshot memory b) internal pure {
        assertEq(a.sqrtPriceX96, b.sqrtPriceX96, "pool price moved");
        assertEq(a.trader0, b.trader0, "trader currency0 moved");
        assertEq(a.trader1, b.trader1, "trader currency1 moved");
        assertEq(a.recipient0, b.recipient0, "recipient currency0 moved");
        assertEq(a.recipient1, b.recipient1, "recipient currency1 moved");
        assertEq(a.pm0, b.pm0, "PoolManager currency0 moved");
        assertEq(a.pm1, b.pm1, "PoolManager currency1 moved");
    }

    function _assertRouterHoldsNothing() internal view {
        assertEq(_bal(currency0, address(router)), 0);
        assertEq(_bal(currency1, address(router)), 0);
    }

    function _assertViolationRecorded(address hook) internal view {
        assertEq(uint8(_status(hook)), uint8(IAssayRegistry.Status.Suspended), "hook not suspended");
        assertEq(registry.record(hook).strikes, 1, "strike");
        assertEq(vault.violationCalls(), 1, "vault not notified");
        assertEq(vault.lastHook(), hook);
        assertEq(vault.lastReporter(), trader, "reporter is the trader");
    }

    function _assertNothingRecorded(address hook) internal view {
        assertEq(uint8(_status(hook)), uint8(IAssayRegistry.Status.Active), "status changed");
        assertEq(registry.record(hook).strikes, 0, "strike recorded");
        assertEq(vault.violationCalls(), 0, "vault notified");
    }

    // ------------------------------------------------------------------
    // Harmful hooks: must be recorded as violations, with no tokens moved
    // ------------------------------------------------------------------

    function _bait(uint256 feeBps) internal returns (BaitHook h, PoolKey memory k) {
        h = BaitHook(_deployHook("BaitHook.sol:BaitHook", abi.encode(manager), AFTER_DELTA, 0xB1));
        h.setFeeBps(feeBps);
        k = _pool(address(h), 3000);
        _activate(address(h), "bait", _hallmark(3000, 10));
    }

    function test_bait_exactInput_isViolation() public {
        (BaitHook h, PoolKey memory k) = _bait(50);
        Snapshot memory before = _snap(k);

        vm.recordLogs();
        (IAssayRouter.Outcome outcome, uint256 amountIn, uint256 amountOut) = _swap(_params(k, true, -1e18));

        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(amountIn, 0);
        assertEq(amountOut, 0);
        _assertUnchanged(before, _snap(k));
        _assertRouterHoldsNothing();
        _assertViolationRecorded(address(h));

        // Evidence: actual output is about 50 bps below the baseline; bound is 10 bps below.
        IAssayRouter.ViolationEvidence memory e = _evidenceFromLogs();
        assertEq(e.hook, address(h));
        assertEq(e.amountSpecified, -1e18);
        assertEq(uint256(e.maxExtraBps), 10);
        assertEq(e.boundAmount, e.baselineAmount * 9990 / 10_000);
        assertEq(e.actualAmount, int256(e.baselineAmount - e.baselineAmount * 50 / 10_000));
        assertLt(e.actualAmount, int256(e.boundAmount));
    }

    function test_bait_exactOutput_isViolation() public {
        (BaitHook h, PoolKey memory k) = _bait(50);
        Snapshot memory before = _snap(k);
        (IAssayRouter.Outcome outcome,,) = _swap(_params(k, false, 1e18));
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.ViolationRecorded));
        _assertUnchanged(before, _snap(k));
        _assertViolationRecorded(address(h));
    }

    function test_feeSpike_aboveDeclaredMax_isViolation() public {
        FeeOnlyHook h = FeeOnlyHook(_deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), BEFORE, 0xF1));
        PoolKey memory k = _pool(address(h), LPFeeLibrary.DYNAMIC_FEE_FLAG);
        _activate(address(h), "spike", _hallmark(3000, 10));
        h.setOverride(uint24(10_000) | LPFeeLibrary.OVERRIDE_FEE_FLAG); // 1% against a declared 0.3%
        Snapshot memory before = _snap(k);

        (IAssayRouter.Outcome outcome,,) = _swap(_params(k, true, -1e18));

        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.ViolationRecorded));
        _assertUnchanged(before, _snap(k));
        _assertViolationRecorded(address(h));
    }

    function test_inHookSandwich_isViolation() public {
        InHookSandwichHook h = InHookSandwichHook(
            _deployHook(
                "InHookSandwichHook.sol:InHookSandwichHook",
                abi.encode(manager),
                Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG,
                0x5A
            )
        );
        _fund(address(h), 1e30);
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "sandwich", _hallmark(3000, 10));
        h.setFrontRunAmount(50e18);
        uint256 hook0Before = _bal(currency0, address(h));
        uint256 hook1Before = _bal(currency1, address(h));
        Snapshot memory before = _snap(k);

        (IAssayRouter.Outcome outcome,,) = _swap(_params(k, true, -5e18));

        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.ViolationRecorded));
        _assertUnchanged(before, _snap(k));
        _assertViolationRecorded(address(h));
        // The hook's own trades were undone too.
        assertEq(_bal(currency0, address(h)), hook0Before);
        assertEq(_bal(currency1, address(h)), hook1Before);
    }

    /// Since D-023 the registry refuses custom-curve hooks (beforeSwapReturnDelta), so they can never be guarded.
    function test_customCurve_refusedByRegistry() public {
        address h = _deployHook(
            "CustomCurveHook.sol:CustomCurveHook",
            abi.encode(manager),
            Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG,
            0xCC
        );
        vm.prank(h);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAssayRegistry.UnsupportedHookPermissions.selector, Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
            )
        );
        registry.register("curve", h, _hallmark(3000, 10), address(0));
        PoolKey memory k = _pool(h, 3000);
        vm.prank(trader);
        vm.expectRevert(
            abi.encodeWithSelector(IAssayRouter.HookNotGuardable.selector, IAssayRouter.GuardFailure.NotActive)
        );
        router.swap(_params(k, true, -1e18));
    }

    /// Router-level evidence kept from G2, behind a registry stub that admits any hook: the router still measures a
    /// custom curve correctly (a poor rate is a violation and nothing moves).
    function test_customCurve_poorRate_routerDetects_scopeFreeRegistry() public {
        (CustomCurveHook h, PoolKey memory k, AssayRouter r, ScopeFreeRegistryStub stub) = _customCurve(1, 2);
        Snapshot memory before = _snap(k);
        vm.prank(trader);
        (IAssayRouter.Outcome outcome,,,) = r.swap(_params(k, true, -1e18));
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.ViolationRecorded));
        _assertUnchanged(before, _snap(k));
        assertEq(stub.violations(), 1);
        assertEq(stub.lastReporter(), trader);
        assertEq(uint8(stub.statusOf(address(h))), uint8(IAssayRegistry.Status.Suspended));
    }

    function test_customCurve_generousRate_routerExecutes_scopeFreeRegistry() public {
        (, PoolKey memory k, AssayRouter r, ScopeFreeRegistryStub stub) = _customCurve(1, 1);
        vm.prank(trader);
        (IAssayRouter.Outcome outcome, uint256 amountIn, uint256 amountOut,) = r.swap(_params(k, true, -1e18));
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed));
        assertEq(amountIn, 1e18);
        assertEq(amountOut, 1e18);
        assertEq(stub.violations(), 0);
    }

    // ------------------------------------------------------------------
    // Honest hooks: must execute
    // ------------------------------------------------------------------

    function test_bait_withinEnvelope_executes() public {
        (BaitHook h, PoolKey memory k) = _bait(5);
        uint256 r1Before = _bal(currency1, recipient);
        (IAssayRouter.Outcome outcome, uint256 amountIn, uint256 amountOut) = _swap(_params(k, true, -1e18));
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed));
        assertEq(amountIn, 1e18);
        assertEq(_bal(currency1, recipient) - r1Before, amountOut);
        _assertNothingRecorded(address(h));
        _assertRouterHoldsNothing();
    }

    function test_honestDynamicFee_belowMax_executes() public {
        FeeOnlyHook h = FeeOnlyHook(_deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), BEFORE, 0xF2));
        PoolKey memory k = _pool(address(h), LPFeeLibrary.DYNAMIC_FEE_FLAG);
        _activate(address(h), "honest", _hallmark(3000, 0)); // no extra cost allowed at all
        h.setOverride(uint24(2000) | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        (IAssayRouter.Outcome outcome,,) = _swap(_params(k, true, -1e18));
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed));
        _assertNothingRecorded(address(h));
    }

    // ------------------------------------------------------------------
    // Failures: must be non-conforming, record nothing, move nothing
    // ------------------------------------------------------------------

    function test_gasBurner_isNonConforming() public {
        address h = _deployHook("GasBurnerHook.sol:GasBurnerHook", "", BEFORE, 0x6A);
        PoolKey memory k = _pool(h, 3000);
        _activate(h, "burner", _hallmark(3000, 10));
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.SwapFailed));
        router.swap{gas: 30_000_000}(p);
        _assertNothingRecorded(h);
    }

    function test_returnBomb_isNonConforming_andCheap() public {
        ReturnBombHook h = ReturnBombHook(_deployHook("ReturnBombHook.sol:ReturnBombHook", "", BEFORE, 0x7B));
        h.setBombSize(200_000);
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "bomb", _hallmark(3000, 10));
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.SwapFailed));
        router.swap{gas: 30_000_000}(p);
        _assertNothingRecorded(address(h));

        // The 200 kB payload is copied inside PoolManager (its wrapper) but never by the router.
        uint256 g = gasleft();
        vm.prank(trader);
        (bool ok, bytes memory ret) = address(router).call{gas: 30_000_000}(abi.encodeCall(router.swap, (p)));
        g -= gasleft();
        assertFalse(ok);
        assertEq(ret.length, 4 + 32, "router returned more than its own error");
        emit log_named_uint("return bomb: total gas of the reverted guarded swap", g);
        assertLt(g, 3_000_000);
    }

    function test_fakeViolationPayload_isNotRecorded() public {
        address h = _deployHook("FakeViolationHook.sol:FakeViolationHook", "", BEFORE, 0xFA);
        PoolKey memory k = _pool(h, 3000);
        _activate(h, "framer", _hallmark(3000, 10));
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.SwapFailed));
        router.swap(_params(k, true, -1e18));
        _assertNothingRecorded(h);
    }

    function test_partialFill_isNonConforming() public {
        PartialFillHook h =
            PartialFillHook(_deployHook("PartialFillHook.sol:PartialFillHook", abi.encode(manager), BEFORE, 0x9F));
        _fund(address(h), 1e30);
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "partial", _hallmark(3000, 10));
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);
        p.sqrtPriceLimitX96 = TickMath.getSqrtPriceAtTick(-3000); // the baseline fills well before this price
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.ActualPartialFill));
        router.swap(p);
        _assertNothingRecorded(address(h));
    }

    function test_reentrantHook_cannotReenter_andSwapExecutes() public {
        ReentrantHook h = ReentrantHook(_deployHook("ReentrantHook.sol:ReentrantHook", "", BEFORE, 0x4E));
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "reentrant", _hallmark(3000, 10));
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e18);

        bytes[] memory calls = new bytes[](3);
        calls[0] = abi.encodeCall(router.swap, (p));
        calls[1] = abi.encodeCall(router.unlockCallback, (abi.encode(address(h), p, registry.activeHallmark(address(h)))));
        calls[2] = abi.encodeCall(
            router.measuredHop, (k, SwapParams(true, -1e18, TickMath.MIN_SQRT_PRICE + 1), bytes(""), 0, 0)
        );
        h.configure(address(router), calls);

        (IAssayRouter.Outcome outcome,,) = _swap(p);
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed));
        assertEq(h.attempts(), 3);
        assertEq(h.successes(), 0, "a re-entry succeeded");
        _assertNothingRecorded(address(h));
    }

    function test_reentrantToken_cannotReenterDuringSettlement() public {
        ReentrantToken t = new ReentrantToken();
        MockERC20 other = new MockERC20("Other", "OT", 18);
        (Currency c0, Currency c1) = address(t) < address(other)
            ? (Currency.wrap(address(t)), Currency.wrap(address(other)))
            : (Currency.wrap(address(other)), Currency.wrap(address(t)));
        currency0 = c0;
        currency1 = c1;
        t.mint(address(this), 1e30);
        other.mint(address(this), 1e30);
        t.approve(address(modifyLiquidityRouter), type(uint256).max);
        other.approve(address(modifyLiquidityRouter), type(uint256).max);
        _fund(trader, 1e30);
        vm.startPrank(trader);
        t.approve(address(router), type(uint256).max);
        other.approve(address(router), type(uint256).max);
        vm.stopPrank();

        FeeOnlyHook h = FeeOnlyHook(_deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), BEFORE, 0x7E));
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "token", _hallmark(3000, 10));

        bool zeroForOne = Currency.unwrap(c0) == address(t); // the trader pays in the reentrant token
        IAssayRouter.GuardedSwap memory p = _params(k, zeroForOne, -1e18);
        t.configure(address(router), abi.encodeCall(router.swap, (p)));

        (IAssayRouter.Outcome outcome,,) = _swap(p);
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed));
        assertGt(t.attempts(), 0);
        assertEq(t.successes(), 0, "re-entry during settlement succeeded");
    }

    function test_recordingFailure_stillMovesNothing() public {
        (BaitHook h, PoolKey memory k) = _bait(50);
        vault.setRevertOnViolation(true);
        Snapshot memory before = _snap(k);
        vm.expectEmit(true, false, false, false, address(router));
        emit IAssayRouter.ViolationRecordingFailed(address(h), bytes32(0));
        (IAssayRouter.Outcome outcome,,) = _swap(_params(k, true, -1e18));
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.ViolationRecorded));
        _assertUnchanged(before, _snap(k));
    }

    function test_codeChangedAfterRegistration_isNotGuardable() public {
        (BaitHook h, PoolKey memory k) = _bait(0);
        vm.etch(address(h), address(new MockERC20("x", "x", 18)).code);
        vm.prank(trader);
        vm.expectRevert(
            abi.encodeWithSelector(IAssayRouter.HookNotGuardable.selector, IAssayRouter.GuardFailure.CodeHashMismatch)
        );
        router.swap(_params(k, true, -1e18));
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    /// A custom-curve hook behind a second router wired to `ScopeFreeRegistryStub` (test-only, D-023).
    function _customCurve(uint256 num, uint256 den)
        internal
        returns (CustomCurveHook h, PoolKey memory k, AssayRouter r, ScopeFreeRegistryStub stub)
    {
        h = CustomCurveHook(
            _deployHook(
                "CustomCurveHook.sol:CustomCurveHook",
                abi.encode(manager),
                Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG,
                0xCC
            )
        );
        _fund(address(h), 1e30);
        h.setRate(num, den);
        k = _pool(address(h), 3000);
        stub = new ScopeFreeRegistryStub();
        stub.activate(address(h), _hallmark(3000, 10));
        r = new AssayRouter(manager, IAssayRegistry(address(stub)), TEST_MAX_STEPS, TEST_MAX_CROSSINGS);
        vm.startPrank(trader);
        MockERC20(Currency.unwrap(currency0)).approve(address(r), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(r), type(uint256).max);
        vm.stopPrank();
    }

    function _evidenceFromLogs() internal returns (IAssayRouter.ViolationEvidence memory e) {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        bytes32 topic = IAssayRouter.ViolationDetected.selector;
        for (uint256 i; i < logs.length; i++) {
            if (logs[i].emitter == address(router) && logs[i].topics[0] == topic) {
                (, e) = abi.decode(logs[i].data, (bytes32, IAssayRouter.ViolationEvidence));
                return e;
            }
        }
        revert("no ViolationDetected event");
    }
}
