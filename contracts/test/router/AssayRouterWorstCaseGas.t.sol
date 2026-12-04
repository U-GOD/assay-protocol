// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {CurveMeter} from "../../src/meter/CurveMeter.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {RouterTestBase} from "./RouterTestBase.sol";
import {SwapExecutor} from "../utils/SwapExecutor.sol";
import {MeterHarness} from "../utils/MeterHarness.sol";
import {MockBondVault} from "../utils/MockBondVault.sol";

/// @title Worst-case gas at the D-018 caps (milestone M2.4)
/// @notice Builds swaps that use exactly the proposed caps with every meter read cold, and measures the meter alone,
///         a plain PoolManager swap and the full guarded swap, for exact input and exact output. Each test makes one
///         measured call so that storage is cold, as at the start of a real transaction.
///
///         Cost model of one meter loop step (see CurveMeter.quote):
///         - one tick-bitmap word read through extsload (cold: about 2,100 for SLOAD plus call and ABI overhead)
///         - TickMath.getSqrtPriceAtTick and SwapMath.computeSwapStep
///         - when the step ends on an initialized tick: one liquidityNet read through extsload and LiquidityMath
///         The most expensive step reads a new cold bitmap word and crosses a tick stored in a cold slot.
///
///         Pools (tick spacing 1, so each bitmap word covers 256 ticks):
///         - STEPS: one wide position; the swap walks MAX_STEPS cold words and crosses nothing.
///         - MIXED: one wide position plus 32 one-word-apart narrow positions (64 initialized ticks, each in its own
///           word); the swap crosses all 64 and uses exactly MAX_STEPS steps.
///         - EDGE: like MIXED, but every initialized tick is the lowest tick of its bitmap word. A step that ends on
///           it is both a crossing and a word boundary, so every one of the MAX_STEPS steps reads a new cold word
///           and MAX_CROSSINGS of them also read a cold tick: the meter reads 2 + MAX_STEPS + MAX_CROSSINGS cold
///           slots, the most any swap within the caps can read (see docs/feasibility/G4-gas-and-caps.md).
///         The guarded swap is checked against the EIP-7825 per-transaction gas limit (2^24).
contract AssayRouterWorstCaseGasTest is RouterTestBase {
    uint32 internal constant MAX_STEPS = 256; // D-018 (provisional)
    uint32 internal constant MAX_CROSSINGS = 64; // D-018 (provisional)
    uint256 internal constant TX_GAS_LIMIT = 16_777_216; // EIP-7825

    AssayRouter internal capped;
    AssayRegistry internal cappedRegistry;
    MockBondVault internal cappedVault;
    SwapExecutor internal executor;
    MeterHarness internal meter;

    PoolKey internal stepsPool;
    PoolKey internal mixedPool;
    PoolKey internal edgePool;
    int256 internal edgeIn;
    int256 internal edgeOut;
    uint160 internal stepsLimit; // price at which the STEPS swap uses exactly MAX_STEPS steps
    uint160 internal mixedLimit;
    int256 internal stepsIn; // exact input reaching stepsLimit (full fill)
    int256 internal stepsOut; // exact output of that swap
    int256 internal mixedIn;
    int256 internal mixedOut;

    uint160 internal constant MIN_LIMIT = TickMath.MIN_SQRT_PRICE + 1;

    function setUp() public override {
        super.setUp();
        executor = new SwapExecutor(manager);
        _fund(address(executor), 1e30);
        meter = new MeterHarness();

        cappedRegistry = new AssayRegistry(makeAddr("ethRegistry"));
        cappedVault = new MockBondVault();
        capped = new AssayRouter(manager, cappedRegistry, MAX_STEPS, MAX_CROSSINGS);
        cappedRegistry.initialize("assay", makeAddr("assayResolver"), address(capped), address(cappedVault));
        vm.startPrank(trader);
        MockERC20(Currency.unwrap(currency0)).approve(address(capped), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(capped), type(uint256).max);
        vm.stopPrank();

        address h1 = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x21);
        stepsPool = PoolKey(currency0, currency1, 3000, 1, IHooks(h1));
        manager.initialize(stepsPool, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(stepsPool, ModifyLiquidityParams(-300_000, 300_000, 1e20, 0), "");
        _register(h1, "steps");

        address h2 = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x22);
        mixedPool = PoolKey(currency0, currency1, 3000, 1, IHooks(h2));
        manager.initialize(mixedPool, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(mixedPool, ModifyLiquidityParams(-300_000, 300_000, 1e20, 0), "");
        for (uint256 i; i < 32; i++) {
            int24 base = -int24(int256(i * 1536));
            // Lower and upper tick lie in different bitmap words, and no two positions share a word.
            modifyLiquidityRouter.modifyLiquidity(
                mixedPool, ModifyLiquidityParams(base - 700, base - 200, 1e18, bytes32(i + 1)), ""
            );
        }
        _register(h2, "mixed");

        address h3 = _deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x23);
        edgePool = PoolKey(currency0, currency1, 3000, 1, IHooks(h3));
        manager.initialize(edgePool, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(edgePool, ModifyLiquidityParams(-300_000, 300_000, 1e20, 0), "");
        for (uint256 j; j < 32; j++) {
            // Ticks -256*(2j+2) and -256*(2j+1): the lowest tick of words -(2j+2) and -(2j+1).
            int24 upper = -int24(int256(256 * (2 * j + 1)));
            modifyLiquidityRouter.modifyLiquidity(
                edgePool, ModifyLiquidityParams(upper - 256, upper, 1e18, bytes32(j + 1)), ""
            );
        }
        _register(h3, "edge");

        (stepsLimit, stepsIn, stepsOut) = _findExactCapSwap(stepsPool, 0);
        (, edgeIn, edgeOut) = _findExactCapSwap(edgePool, MAX_CROSSINGS);
        (mixedLimit, mixedIn, mixedOut) = _findExactCapSwap(mixedPool, MAX_CROSSINGS);
    }

    function _register(address hook, string memory label) internal {
        vm.prank(hook);
        cappedRegistry.register(label, hook, IAssayRegistry.Hallmark(3000, 0, 0, 0), address(0));
        cappedVault.setBonded(hook, true);
        vm.prank(hook);
        cappedRegistry.activate(hook);
    }

    function _quote(PoolKey memory key, int256 amount, uint160 limit) internal view returns (CurveMeter.Quote memory) {
        return meter.quote(manager, key.toId(), 1, true, amount, limit, 3000, 100_000, 100_000);
    }

    /// @dev Walks the price limit down one tick at a time from a starting estimate until the uncapped quote uses
    ///      exactly MAX_STEPS steps (and `crossings` crossings), then derives full-fill exact input and output amounts.
    function _findExactCapSwap(PoolKey memory key, uint32 crossings)
        internal
        view
        returns (uint160 limit, int256 amountIn, int256 amountOut)
    {
        int24 tick = -int24(int256(uint256(MAX_STEPS - crossings - 2) * 256));
        CurveMeter.Quote memory q;
        for (uint256 i; i < 2048; i++) {
            limit = TickMath.getSqrtPriceAtTick(tick);
            q = _quote(key, -1e30, limit);
            if (q.steps == MAX_STEPS && q.crossings == crossings) break;
            tick -= 16;
        }
        require(q.steps == MAX_STEPS && q.crossings == crossings, "no exact-cap configuration found");
        amountIn = q.amount0; // negative: exact input consumed up to the limit
        amountOut = q.amount1; // positive: output delivered
    }

    // ------------------------------------------------------------------
    // Configuration checks
    // ------------------------------------------------------------------

    function test_configuration_usesExactlyTheCaps() public {
        CurveMeter.Quote memory q = _quote(stepsPool, stepsIn, MIN_LIMIT);
        assertEq(q.steps, MAX_STEPS, "steps pool exact input steps");
        assertEq(q.crossings, 0);
        q = _quote(mixedPool, mixedIn, MIN_LIMIT);
        assertEq(q.steps, MAX_STEPS, "mixed pool exact input steps");
        assertEq(q.crossings, MAX_CROSSINGS, "mixed pool crossings");
        q = _quote(edgePool, edgeIn, MIN_LIMIT);
        assertEq(q.steps, MAX_STEPS, "edge pool exact input steps");
        assertEq(q.crossings, MAX_CROSSINGS, "edge pool crossings");
        q = _quote(mixedPool, mixedOut, MIN_LIMIT);
        emit log_named_uint("mixed exact output steps", q.steps);
        emit log_named_uint("mixed exact output crossings", q.crossings);
    }

    // ------------------------------------------------------------------
    // Measurements (one measured call per test: cold storage)
    // ------------------------------------------------------------------

    function _meterGas(PoolKey memory key, int256 amount) internal returns (uint256 g) {
        g = gasleft();
        meter.quote(manager, key.toId(), 1, true, amount, MIN_LIMIT, 3000, MAX_STEPS, MAX_CROSSINGS);
        g -= gasleft();
    }

    function _plainGas(PoolKey memory key, int256 amount) internal returns (uint256 g) {
        g = gasleft();
        executor.exec(key, SwapParams(true, amount, MIN_LIMIT));
        g -= gasleft();
    }

    function _guardedGas(PoolKey memory key, int256 amount) internal returns (uint256 g) {
        IAssayRouter.GuardedSwap memory p = _params(key, true, amount);
        vm.prank(trader);
        g = gasleft();
        (IAssayRouter.Outcome outcome,,,) = capped.swap(p);
        g -= gasleft();
        assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed));
        assertLt(g, TX_GAS_LIMIT, "guarded swap exceeds the EIP-7825 transaction gas limit");
    }

    function test_worst_steps_exactIn_meter() public {
        emit log_named_uint("STEPS exact-in meter", _meterGas(stepsPool, stepsIn));
    }

    function test_worst_steps_exactIn_plain() public {
        emit log_named_uint("STEPS exact-in plain", _plainGas(stepsPool, stepsIn));
    }

    function test_worst_steps_exactIn_guarded() public {
        emit log_named_uint("STEPS exact-in guarded", _guardedGas(stepsPool, stepsIn));
    }

    function test_worst_steps_exactOut_meter() public {
        emit log_named_uint("STEPS exact-out meter", _meterGas(stepsPool, stepsOut));
    }

    function test_worst_steps_exactOut_plain() public {
        emit log_named_uint("STEPS exact-out plain", _plainGas(stepsPool, stepsOut));
    }

    function test_worst_steps_exactOut_guarded() public {
        emit log_named_uint("STEPS exact-out guarded", _guardedGas(stepsPool, stepsOut));
    }

    function test_worst_mixed_exactIn_meter() public {
        emit log_named_uint("MIXED exact-in meter", _meterGas(mixedPool, mixedIn));
    }

    function test_worst_mixed_exactIn_plain() public {
        emit log_named_uint("MIXED exact-in plain", _plainGas(mixedPool, mixedIn));
    }

    function test_worst_mixed_exactIn_guarded() public {
        emit log_named_uint("MIXED exact-in guarded", _guardedGas(mixedPool, mixedIn));
    }

    function test_worst_mixed_exactOut_meter() public {
        emit log_named_uint("MIXED exact-out meter", _meterGas(mixedPool, mixedOut));
    }

    function test_worst_mixed_exactOut_plain() public {
        emit log_named_uint("MIXED exact-out plain", _plainGas(mixedPool, mixedOut));
    }

    function test_worst_mixed_exactOut_guarded() public {
        emit log_named_uint("MIXED exact-out guarded", _guardedGas(mixedPool, mixedOut));
    }

    function test_worst_edge_exactIn_meter() public {
        emit log_named_uint("EDGE exact-in meter", _meterGas(edgePool, edgeIn));
    }

    function test_worst_edge_exactIn_plain() public {
        emit log_named_uint("EDGE exact-in plain", _plainGas(edgePool, edgeIn));
    }

    function test_worst_edge_exactIn_guarded() public {
        emit log_named_uint("EDGE exact-in guarded", _guardedGas(edgePool, edgeIn));
    }

    function test_worst_edge_exactOut_meter() public {
        emit log_named_uint("EDGE exact-out meter", _meterGas(edgePool, edgeOut));
    }

    function test_worst_edge_exactOut_guarded() public {
        emit log_named_uint("EDGE exact-out guarded", _guardedGas(edgePool, edgeOut));
    }

    // ------------------------------------------------------------------
    // One unit beyond the caps aborts as non-conforming
    // ------------------------------------------------------------------

    function test_oneStepBeyondCap_aborts() public {
        // Twice the exact-cap input moves the price past the next bitmap word: more than MAX_STEPS loop steps.
        IAssayRouter.GuardedSwap memory p = _params(stepsPool, true, stepsIn * 2);
        assertGt(_quote(stepsPool, p.amountSpecified, MIN_LIMIT).steps, MAX_STEPS);
        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.StepLimitExceeded.selector, MAX_STEPS));
        capped.swap(p);
    }

    function test_oneCrossingBeyondCap_aborts() public {
        // Add a 33rd narrow position inside the swapped range: 66 initialized ticks are crossed.
        modifyLiquidityRouter.modifyLiquidity(
            mixedPool, ModifyLiquidityParams(-1100, -1000, 1e18, bytes32(uint256(99))), ""
        );
        CurveMeter.Quote memory q = _quote(mixedPool, mixedIn, MIN_LIMIT);
        assertGt(q.crossings, MAX_CROSSINGS);
        IAssayRouter.GuardedSwap memory p = _params(mixedPool, true, mixedIn);
        vm.prank(trader);
        vm.expectPartialRevert(CurveMeter.CrossingLimitExceeded.selector);
        capped.swap(p);
    }
}
