// SPDX-License-Identifier: BUSL-1.1
//
// CurveMeter: exact hook-free baseline for a Uniswap v4 swap.
//
// The loop in `quote` is derived from Uniswap v4-core `src/libraries/Pool.sol` (function `swap`) at commit
// bea7f6d1c11cd5dc4f0d5151ffa37a1c239feee6, which is licensed under the Business Source License 1.1 with a
// Change Date of the earlier of 2027-06-15 or a date specified by the licensor, after which it converts to MIT.
// This file is therefore licensed BUSL-1.1 and may only be deployed to test networks before the Change Date
// (Assay decision D-004). All other Assay source files are MIT.
//
// `_nextInitializedTickWithinOneWord` is a port of v4-core `TickBitmap.nextInitializedTickWithinOneWord` (MIT)
// that reads bitmap words through `extsload` instead of a storage mapping.
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {SwapMath} from "v4-core/src/libraries/SwapMath.sol";
import {TickBitmap} from "v4-core/src/libraries/TickBitmap.sol";
import {BitMath} from "v4-core/src/libraries/BitMath.sol";
import {LiquidityMath} from "v4-core/src/libraries/LiquidityMath.sol";
import {SafeCast} from "v4-core/src/libraries/SafeCast.sol";
import {LPFeeLibrary} from "v4-core/src/libraries/LPFeeLibrary.sol";
import {ProtocolFeeLibrary} from "v4-core/src/libraries/ProtocolFeeLibrary.sol";

/// @title CurveMeter
/// @notice Computes, from PoolManager state read through `extsload`, the exact caller deltas that
///         `PoolManager.swap` would return for the same swap if the pool had no hook and charged `lpFee`.
/// @dev Specification: docs/IMPLEMENTATION_PLAN.md section 5.1; decisions D-002 (baseline) and D-005 (bounded work).
///      Invariants: I-1 (exactness within scope), I-2 (bounded work).
///      Trader amounts depend only on: slot0 price, tick and protocol fee; active liquidity; tick bitmap words;
///      liquidityNet of crossed initialized ticks; tick spacing; the LP fee; amountSpecified and the price limit.
///      Every revert means "no baseline": callers must treat it as non-conforming, never as evidence about a hook.
library CurveMeter {
    using StateLibrary for IPoolManager;
    using SafeCast for uint256;
    using SafeCast for int256;
    using ProtocolFeeLibrary for uint16;
    using ProtocolFeeLibrary for uint24;

    /// @notice Version of the measurement semantics. Increment on any change that can alter a quote.
    uint32 internal constant METER_VERSION = 1;

    /// @notice amountSpecified was zero (PoolManager reverts with SwapAmountCannotBeZero).
    error AmountSpecifiedZero();
    /// @notice maxSteps or maxCrossings was zero (D-005: both caps are mandatory).
    error InvalidCaps();
    /// @notice lpFee exceeds LPFeeLibrary.MAX_LP_FEE.
    error InvalidLpFee(uint24 lpFee);
    /// @notice The pool has not been initialized (PoolManager reverts with PoolNotInitialized).
    error PoolNotInitialized();
    /// @notice Same condition and arguments as Pool.PriceLimitAlreadyExceeded.
    error PriceLimitAlreadyExceeded(uint160 sqrtPriceCurrentX96, uint160 sqrtPriceLimitX96);
    /// @notice Same condition and argument as Pool.PriceLimitOutOfBounds.
    error PriceLimitOutOfBounds(uint160 sqrtPriceLimitX96);
    /// @notice Same condition as Pool.InvalidFeeForExactOut.
    error InvalidFeeForExactOut();
    /// @notice The swap needs more than `maxSteps` loop iterations.
    error StepLimitExceeded(uint32 maxSteps);
    /// @notice The swap crosses more than `maxCrossings` initialized ticks.
    error CrossingLimitExceeded(uint32 maxCrossings);

    struct Quote {
        int128 amount0; // caller delta in currency0, signed like BalanceDelta (negative: owed by the caller)
        int128 amount1; // caller delta in currency1
        uint24 swapFee; // combined LP and protocol fee applied, in pips
        uint32 steps; // loop iterations executed
        uint32 crossings; // initialized ticks crossed
        bool fullFill; // amountSpecified fully consumed
    }

    /// @notice Hook-free baseline for one swap on pool `id`.
    /// @param manager the PoolManager holding the pool
    /// @param id the pool id (`key.toId()`)
    /// @param tickSpacing the pool's tick spacing (`key.tickSpacing`)
    /// @param zeroForOne swap direction
    /// @param amountSpecified negative for exact input, positive for exact output (v4 convention)
    /// @param sqrtPriceLimitX96 price limit, same rules as PoolManager.swap
    /// @param lpFee the LP fee to evaluate the curve with, in pips (Assay passes the hallmark's maxLpFeePips)
    /// @param maxSteps maximum loop iterations; must be non-zero
    /// @param maxCrossings maximum initialized tick crossings; must be non-zero
    function quote(
        IPoolManager manager,
        PoolId id,
        int24 tickSpacing,
        bool zeroForOne,
        int256 amountSpecified,
        uint160 sqrtPriceLimitX96,
        uint24 lpFee,
        uint32 maxSteps,
        uint32 maxCrossings
    ) internal view returns (Quote memory q) {
        if (amountSpecified == 0) revert AmountSpecifiedZero();
        if (maxSteps == 0 || maxCrossings == 0) revert InvalidCaps();
        if (lpFee > LPFeeLibrary.MAX_LP_FEE) revert InvalidLpFee(lpFee);

        (uint160 sqrtPriceX96, int24 tick, uint24 protocolFees,) = manager.getSlot0(id);
        if (sqrtPriceX96 == 0) revert PoolNotInitialized();
        uint128 liquidity = manager.getLiquidity(id);

        uint256 protocolFee = zeroForOne ? protocolFees.getZeroForOneFee() : protocolFees.getOneForZeroFee();
        // casting to 'uint16' is safe because getZeroForOneFee/getOneForZeroFee return 12-bit values
        // forge-lint: disable-next-line(unsafe-typecast)
        q.swapFee = protocolFee == 0 ? lpFee : uint16(protocolFee).calculateSwapFee(lpFee);

        if (q.swapFee >= SwapMath.MAX_SWAP_FEE && amountSpecified > 0) revert InvalidFeeForExactOut();

        if (zeroForOne) {
            if (sqrtPriceLimitX96 >= sqrtPriceX96) revert PriceLimitAlreadyExceeded(sqrtPriceX96, sqrtPriceLimitX96);
            if (sqrtPriceLimitX96 <= TickMath.MIN_SQRT_PRICE) revert PriceLimitOutOfBounds(sqrtPriceLimitX96);
        } else {
            if (sqrtPriceLimitX96 <= sqrtPriceX96) revert PriceLimitAlreadyExceeded(sqrtPriceX96, sqrtPriceLimitX96);
            if (sqrtPriceLimitX96 >= TickMath.MAX_SQRT_PRICE) revert PriceLimitOutOfBounds(sqrtPriceLimitX96);
        }

        int256 remaining = amountSpecified;
        int256 calculated = 0;

        while (!(remaining == 0 || sqrtPriceX96 == sqrtPriceLimitX96)) {
            if (q.steps == maxSteps) revert StepLimitExceeded(maxSteps);
            unchecked {
                ++q.steps;
            }

            uint160 sqrtPriceStartX96 = sqrtPriceX96;
            (int24 tickNext, bool initialized) =
                _nextInitializedTickWithinOneWord(manager, id, tick, tickSpacing, zeroForOne);

            // Ensure we do not overshoot the min/max tick, as the tick bitmap is not aware of these bounds.
            if (tickNext <= TickMath.MIN_TICK) tickNext = TickMath.MIN_TICK;
            if (tickNext >= TickMath.MAX_TICK) tickNext = TickMath.MAX_TICK;

            uint160 sqrtPriceNextX96 = TickMath.getSqrtPriceAtTick(tickNext);

            uint256 amountIn;
            uint256 amountOut;
            uint256 feeAmount;
            (sqrtPriceX96, amountIn, amountOut, feeAmount) = SwapMath.computeSwapStep(
                sqrtPriceX96,
                SwapMath.getSqrtPriceTarget(zeroForOne, sqrtPriceNextX96, sqrtPriceLimitX96),
                liquidity,
                remaining,
                q.swapFee
            );

            if (amountSpecified > 0) {
                unchecked {
                    remaining -= amountOut.toInt256();
                }
                calculated -= (amountIn + feeAmount).toInt256();
            } else {
                // Safe in Pool.swap for the same reason: amountIn + feeAmount <= |remaining|.
                unchecked {
                    remaining += (amountIn + feeAmount).toInt256();
                }
                calculated += amountOut.toInt256();
            }

            if (sqrtPriceX96 == sqrtPriceNextX96) {
                if (initialized) {
                    if (q.crossings == maxCrossings) revert CrossingLimitExceeded(maxCrossings);
                    unchecked {
                        ++q.crossings;
                    }
                    (, int128 liquidityNet) = manager.getTickLiquidity(id, tickNext);
                    // Moving leftward, liquidityNet is interpreted as the opposite sign (as in Pool.swap).
                    unchecked {
                        if (zeroForOne) liquidityNet = -liquidityNet;
                    }
                    liquidity = LiquidityMath.addDelta(liquidity, liquidityNet);
                }
                unchecked {
                    tick = zeroForOne ? tickNext - 1 : tickNext;
                }
            } else if (sqrtPriceX96 != sqrtPriceStartX96) {
                tick = TickMath.getTickAtSqrtPrice(sqrtPriceX96);
            }
        }

        q.fullFill = remaining == 0;
        unchecked {
            if (zeroForOne != (amountSpecified < 0)) {
                q.amount0 = calculated.toInt128();
                q.amount1 = (amountSpecified - remaining).toInt128();
            } else {
                q.amount0 = (amountSpecified - remaining).toInt128();
                q.amount1 = calculated.toInt128();
            }
        }
    }

    /// @dev Port of TickBitmap.nextInitializedTickWithinOneWord. Reads one bitmap word through extsload.
    function _nextInitializedTickWithinOneWord(
        IPoolManager manager,
        PoolId id,
        int24 tick,
        int24 tickSpacing,
        bool lte
    ) private view returns (int24 next, bool initialized) {
        unchecked {
            int24 compressed = TickBitmap.compress(tick, tickSpacing);
            if (lte) {
                (int16 wordPos, uint8 bitPos) = TickBitmap.position(compressed);
                // all the 1s at or to the right of the current bitPos
                uint256 mask = type(uint256).max >> (uint256(type(uint8).max) - bitPos);
                uint256 masked = manager.getTickBitmap(id, wordPos) & mask;
                initialized = masked != 0;
                next = initialized
                    ? (compressed - int24(uint24(bitPos - BitMath.mostSignificantBit(masked)))) * tickSpacing
                    : (compressed - int24(uint24(bitPos))) * tickSpacing;
            } else {
                // start from the word of the next tick, since the current tick state doesn't matter
                (int16 wordPos, uint8 bitPos) = TickBitmap.position(++compressed);
                // all the 1s at or to the left of the bitPos
                uint256 mask = ~((1 << bitPos) - 1);
                uint256 masked = manager.getTickBitmap(id, wordPos) & mask;
                initialized = masked != 0;
                next = initialized
                    ? (compressed + int24(uint24(BitMath.leastSignificantBit(masked) - bitPos))) * tickSpacing
                    : (compressed + int24(uint24(type(uint8).max - bitPos))) * tickSpacing;
            }
        }
    }
}
