// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {CurveMeter} from "../../src/meter/CurveMeter.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {RouterTestBase} from "./RouterTestBase.sol";
import {SwapExecutor} from "../utils/SwapExecutor.sol";
import {MeterHarness} from "../utils/MeterHarness.sol";

/// @title Guard overhead and meter cost characterization (G4 input, milestone M2.4)
/// @notice Each test performs exactly one measured call, so the pool state it reads is cold, as in a real
///         transaction. Values are logged; ceilings only catch regressions. Run with
///         `forge test --mc AssayRouterGasTest -vv` and record the numbers in docs/STATUS.md.
///
///         Scenarios (honest fee-only hook, static 0.3% fee, exact input 1e18 unless stated):
///         - small: tick spacing 60, no initialized tick crossed
///         - crossings: tick spacing 60, 20 narrow positions below the price, swap crosses most of them
///         - steps: tick spacing 1, one wide position, price moved about 40,000 ticks (many empty bitmap words)
contract AssayRouterGasTest is RouterTestBase {
    SwapExecutor internal executor;
    MeterHarness internal meter;
    PoolKey internal small;
    PoolKey internal crossings;
    PoolKey internal steps;

    int256 internal constant CROSS_AMOUNT = -4e20;
    uint160 internal immutable STEPS_TARGET = TickMath.getSqrtPriceAtTick(-40_000);
    int256 internal stepsAmount; // exact input that moves the steps pool to STEPS_TARGET (full fill)

    function setUp() public override {
        super.setUp();
        executor = new SwapExecutor(manager);
        _fund(address(executor), 1e30);
        meter = new MeterHarness();

        address h1 = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x11);
        small = _pool(h1, 3000);
        _activate(h1, "small", _hallmark(3000, 0));

        address h2 = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x12);
        crossings = PoolKey(currency0, currency1, 3000, 60, IHooks(h2));
        manager.initialize(crossings, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(crossings, ModifyLiquidityParams(-60_000, 60_000, 1e20, 0), "");
        for (uint256 i; i < 20; i++) {
            int24 lo = -int24(int256(240 * (i + 1)));
            modifyLiquidityRouter.modifyLiquidity(
                crossings, ModifyLiquidityParams(lo, lo + 120, 1e21, bytes32(i + 1)), ""
            );
        }
        _activate(h2, "crossings", _hallmark(3000, 0));

        address h3 = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x13);
        steps = PoolKey(currency0, currency1, 3000, 1, IHooks(h3));
        manager.initialize(steps, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(steps, ModifyLiquidityParams(-100_000, 100_000, 1e20, 0), "");
        _activate(h3, "steps", _hallmark(3000, 0));
        stepsAmount = meter.quote(manager, steps.toId(), 1, true, -1e30, STEPS_TARGET, 3000, 100_000, 100_000).amount0;
    }

    function _plain(PoolKey memory key, int256 amount, uint160 limit) internal returns (uint256 g) {
        g = gasleft();
        executor.exec(key, SwapParams(true, amount, limit));
        g -= gasleft();
    }

    function _guarded(PoolKey memory key, int256 amount, uint160 limit) internal returns (uint256 g) {
        IAssayRouter.GuardedSwap memory p = _params(key, true, amount);
        p.sqrtPriceLimitX96 = limit;
        vm.prank(trader);
        g = gasleft();
        router.swap(p);
        g -= gasleft();
    }

    function _meter(PoolKey memory key, int256 amount, uint160 limit) internal returns (uint256 g) {
        g = gasleft();
        CurveMeter.Quote memory q =
            meter.quote(manager, key.toId(), key.tickSpacing, true, amount, limit, 3000, 100_000, 100_000);
        g -= gasleft();
        emit log_named_uint("  steps", q.steps);
        emit log_named_uint("  crossings", q.crossings);
    }

    uint160 internal constant MIN_LIMIT = TickMath.MIN_SQRT_PRICE + 1;

    function test_gas_small_plain() public {
        emit log_named_uint("small plain swap", _plain(small, -1e18, MIN_LIMIT));
    }

    function test_gas_small_guarded() public {
        uint256 g = _guarded(small, -1e18, MIN_LIMIT);
        emit log_named_uint("small guarded swap", g);
        assertLt(g, 400_000);
    }

    function test_gas_small_meter() public {
        emit log_named_uint("small meter only", _meter(small, -1e18, MIN_LIMIT));
    }

    function test_gas_crossings_plain() public {
        emit log_named_uint("crossings plain swap", _plain(crossings, CROSS_AMOUNT, MIN_LIMIT));
    }

    function test_gas_crossings_guarded() public {
        uint256 g = _guarded(crossings, CROSS_AMOUNT, MIN_LIMIT);
        emit log_named_uint("crossings guarded swap", g);
        assertLt(g, 2_000_000);
    }

    function test_gas_crossings_meter() public {
        emit log_named_uint("crossings meter only", _meter(crossings, CROSS_AMOUNT, MIN_LIMIT));
    }

    function test_gas_steps_plain() public {
        emit log_named_uint("steps plain swap", _plain(steps, stepsAmount, MIN_LIMIT));
    }

    function test_gas_steps_guarded() public {
        uint256 g = _guarded(steps, stepsAmount, MIN_LIMIT);
        emit log_named_uint("steps guarded swap", g);
    }

    function test_gas_steps_meter() public {
        emit log_named_uint("steps meter only", _meter(steps, stepsAmount, MIN_LIMIT));
    }
}
