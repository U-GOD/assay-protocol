// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "v4-core/test/utils/Deployers.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {Pool} from "v4-core/src/libraries/Pool.sol";
import {CurveMeter} from "../../src/meter/CurveMeter.sol";
import {MeterHarness} from "../utils/MeterHarness.sol";
import {SwapExecutor} from "../utils/SwapExecutor.sol";

/// @title CurveMeter bounds and input validation (milestone M1.2, invariant I-2)
/// @notice Caps are exact (a cap equal to the work needed succeeds, one less reverts with the dedicated error),
///         a capped quote that succeeds equals the uncapped quote, and input reverts match the PoolManager's.
contract CurveMeterBoundsTest is Test, Deployers {
    uint32 internal constant UNCAPPED = type(uint32).max;

    MeterHarness internal meter;
    SwapExecutor internal executor;
    PoolId internal id;

    function setUp() public virtual {
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();
        meter = new MeterHarness();
        executor = new SwapExecutor(manager);
        MockERC20(Currency.unwrap(currency0)).mint(address(executor), 2 ** 200);
        MockERC20(Currency.unwrap(currency1)).mint(address(executor), 2 ** 200);

        // Tick spacing 1 makes every bitmap word cover only 256 ticks, so long swaps need many loop steps.
        // `key` is inherited from Deployers.
        key = PoolKey(currency0, currency1, 3000, 1, IHooks(address(0)));
        id = key.toId();
        manager.initialize(key, SQRT_PRICE_1_1);
        // Wide position plus five narrow positions below the price give initialized ticks to cross.
        modifyLiquidityRouter.modifyLiquidity(key, ModifyLiquidityParams(-100_000, 100_000, 1e20, 0), "");
        for (uint256 i; i < 5; i++) {
            int24 lo = -int24(int256(1000 * (i + 1)));
            modifyLiquidityRouter.modifyLiquidity(key, ModifyLiquidityParams(lo, lo + 500, 1e18, bytes32(i + 1)), "");
        }
    }

    // Swap that walks many bitmap words and crosses the narrow positions (10 initialized ticks).
    int256 internal constant AMT = -1e30;
    uint160 internal immutable LIMIT = TickMath.getSqrtPriceAtTick(-20_000);

    function _uncapped() internal view returns (CurveMeter.Quote memory) {
        return meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, UNCAPPED, UNCAPPED);
    }

    function test_referenceSwapNeedsManyStepsAndCrossings() public {
        CurveMeter.Quote memory q = _uncapped();
        assertGt(q.steps, 50, "steps");
        assertEq(q.crossings, 10, "crossings");
        // The uncapped quote matches the PoolManager.
        BalanceDelta d = executor.exec(key, SwapParams(true, AMT, LIMIT));
        assertEq(q.amount0, d.amount0());
        assertEq(q.amount1, d.amount1());
    }

    function test_stepCap_isExact() public {
        CurveMeter.Quote memory ref = _uncapped();
        CurveMeter.Quote memory q = meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, ref.steps, UNCAPPED);
        assertEq(q.amount0, ref.amount0);
        assertEq(q.amount1, ref.amount1);
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.StepLimitExceeded.selector, ref.steps - 1));
        meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, ref.steps - 1, UNCAPPED);
    }

    function test_crossingCap_isExact() public {
        CurveMeter.Quote memory ref = _uncapped();
        CurveMeter.Quote memory q = meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, UNCAPPED, ref.crossings);
        assertEq(q.amount0, ref.amount0);
        assertEq(q.amount1, ref.amount1);
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.CrossingLimitExceeded.selector, ref.crossings - 1));
        meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, UNCAPPED, ref.crossings - 1);
    }

    /// A capped quote either equals the uncapped quote or reverts, and it reverts exactly when a cap is too low.
    function testFuzz_capsNeverChangeAResult(uint32 maxSteps, uint32 maxCrossings) public view {
        CurveMeter.Quote memory ref = _uncapped();
        maxSteps = uint32(bound(maxSteps, 1, ref.steps + 5));
        maxCrossings = uint32(bound(maxCrossings, 1, ref.crossings + 5));
        bool shouldRevert = maxSteps < ref.steps || maxCrossings < ref.crossings;
        try meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, maxSteps, maxCrossings) returns (
            CurveMeter.Quote memory q
        ) {
            assertFalse(shouldRevert, "succeeded despite insufficient cap");
            assertEq(q.amount0, ref.amount0);
            assertEq(q.amount1, ref.amount1);
            assertEq(q.steps, ref.steps);
            assertEq(q.crossings, ref.crossings);
        } catch (bytes memory err) {
            assertTrue(shouldRevert, "reverted with sufficient caps");
            bytes4 sel = bytes4(err);
            assertTrue(
                sel == CurveMeter.StepLimitExceeded.selector || sel == CurveMeter.CrossingLimitExceeded.selector,
                "unexpected error"
            );
        }
    }

    // ------------------------------------------------------------------
    // Input validation and revert parity
    // ------------------------------------------------------------------

    function test_revert_zeroAmount_matchesPoolManager() public {
        vm.expectRevert(CurveMeter.AmountSpecifiedZero.selector);
        meter.quote(manager, id, 1, true, 0, LIMIT, 3000, UNCAPPED, UNCAPPED);
        vm.expectRevert(IPoolManager.SwapAmountCannotBeZero.selector);
        executor.exec(key, SwapParams(true, 0, LIMIT));
    }

    function test_revert_zeroCaps() public {
        vm.expectRevert(CurveMeter.InvalidCaps.selector);
        meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, 0, UNCAPPED);
        vm.expectRevert(CurveMeter.InvalidCaps.selector);
        meter.quote(manager, id, 1, true, AMT, LIMIT, 3000, UNCAPPED, 0);
    }

    function test_revert_lpFeeAboveMaximum() public {
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.InvalidLpFee.selector, uint24(1_000_001)));
        meter.quote(manager, id, 1, true, AMT, LIMIT, 1_000_001, UNCAPPED, UNCAPPED);
    }

    function test_revert_uninitializedPool_matchesPoolManager() public {
        PoolKey memory other = PoolKey(currency0, currency1, 500, 10, IHooks(address(0)));
        vm.expectRevert(CurveMeter.PoolNotInitialized.selector);
        meter.quote(manager, other.toId(), 10, true, AMT, LIMIT, 500, UNCAPPED, UNCAPPED);
        vm.expectRevert(IPoolManager.PoolNotInitialized.selector);
        executor.exec(other, SwapParams(true, AMT, LIMIT));
    }

    function test_revert_priceLimitAlreadyExceeded_matchesPoolManager() public {
        uint160 above = TickMath.getSqrtPriceAtTick(10);
        bytes memory expected = abi.encodeWithSelector(
            Pool.PriceLimitAlreadyExceeded.selector, SQRT_PRICE_1_1, above
        );
        vm.expectRevert(
            abi.encodeWithSelector(CurveMeter.PriceLimitAlreadyExceeded.selector, SQRT_PRICE_1_1, above)
        );
        meter.quote(manager, id, 1, true, AMT, above, 3000, UNCAPPED, UNCAPPED);
        vm.expectRevert(expected);
        executor.exec(key, SwapParams(true, AMT, above));

        uint160 below = TickMath.getSqrtPriceAtTick(-10);
        vm.expectRevert(
            abi.encodeWithSelector(CurveMeter.PriceLimitAlreadyExceeded.selector, SQRT_PRICE_1_1, below)
        );
        meter.quote(manager, id, 1, false, AMT, below, 3000, UNCAPPED, UNCAPPED);
        vm.expectRevert(abi.encodeWithSelector(Pool.PriceLimitAlreadyExceeded.selector, SQRT_PRICE_1_1, below));
        executor.exec(key, SwapParams(false, AMT, below));
    }

    function test_revert_priceLimitOutOfBounds_matchesPoolManager() public {
        uint160 minP = TickMath.MIN_SQRT_PRICE;
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.PriceLimitOutOfBounds.selector, minP));
        meter.quote(manager, id, 1, true, AMT, minP, 3000, UNCAPPED, UNCAPPED);
        vm.expectRevert(abi.encodeWithSelector(Pool.PriceLimitOutOfBounds.selector, minP));
        executor.exec(key, SwapParams(true, AMT, minP));

        uint160 maxP = TickMath.MAX_SQRT_PRICE;
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.PriceLimitOutOfBounds.selector, maxP));
        meter.quote(manager, id, 1, false, AMT, maxP, 3000, UNCAPPED, UNCAPPED);
        vm.expectRevert(abi.encodeWithSelector(Pool.PriceLimitOutOfBounds.selector, maxP));
        executor.exec(key, SwapParams(false, AMT, maxP));
    }

    function test_meterVersion() public pure {
        assertEq(CurveMeter.METER_VERSION, 1);
    }
}
