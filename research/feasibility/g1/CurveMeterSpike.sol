// SPDX-License-Identifier: BUSL-1.1
// DISPOSABLE G1 SPIKE. The swap loop below mirrors v4-core Pool.swap (BUSL-1.1, commit bea7f6d),
// restricted to the computation of trader amounts. Non-production, testnet/feasibility use only.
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

library CurveMeterSpike {
    using StateLibrary for IPoolManager;
    using SafeCast for *;
    using LPFeeLibrary for uint24;
    using ProtocolFeeLibrary for uint16;
    using ProtocolFeeLibrary for uint24;

    error PriceLimitAlreadyExceeded();
    error PriceLimitOutOfBounds();
    error InvalidFeeForExactOut();
    error TooManyCrossings();

    struct Result {
        int128 amount0; // signed exactly like the caller's BalanceDelta (negative = owed by trader)
        int128 amount1;
        uint24 swapFee;
        uint256 steps;
        uint256 crossings; // initialized ticks crossed
        uint256 slotsRead; // extsload'd slots (for G4 hints)
        bool fullFill; // amountSpecifiedRemaining == 0
    }

    /// @param lpFee the LP fee to evaluate the curve with (Assay: hallmark maxLpFee). Must be <= 1e6.
    /// @param maxCrossings cap on initialized tick crossings; 0 = unlimited
    function quote(
        IPoolManager manager,
        PoolId id,
        int24 tickSpacing,
        bool zeroForOne,
        int256 amountSpecified,
        uint160 sqrtPriceLimitX96,
        uint24 lpFee,
        uint256 maxCrossings
    ) internal view returns (Result memory r) {
        return quoteM(manager, id, tickSpacing, zeroForOne, amountSpecified, sqrtPriceLimitX96, lpFee, maxCrossings, 0);
    }

    /// mutation: 0 = faithful; 1 = ignore protocol fee; 2 = skip liquidityNet on crossings; 3 = round tick wrong at boundary
    /// (mutations exist ONLY as negative controls proving the differential harness detects errors)
    function quoteM(
        IPoolManager manager,
        PoolId id,
        int24 tickSpacing,
        bool zeroForOne,
        int256 amountSpecified,
        uint160 sqrtPriceLimitX96,
        uint24 lpFee,
        uint256 maxCrossings,
        uint8 mutation
    ) internal view returns (Result memory r) {
        (uint160 sqrtPrice, int24 tick, uint24 protocolFees,) = manager.getSlot0(id);
        uint128 liquidity = manager.getLiquidity(id);
        r.slotsRead = 2;

        uint256 protocolFee = zeroForOne ? protocolFees.getZeroForOneFee() : protocolFees.getOneForZeroFee();
        lpFee.validate();
        if (mutation == 1) protocolFee = 0;
        r.swapFee = protocolFee == 0 ? lpFee : uint16(protocolFee).calculateSwapFee(lpFee);

        if (r.swapFee >= SwapMath.MAX_SWAP_FEE && amountSpecified > 0) revert InvalidFeeForExactOut();
        if (amountSpecified == 0) return r;

        if (zeroForOne) {
            if (sqrtPriceLimitX96 >= sqrtPrice) revert PriceLimitAlreadyExceeded();
            if (sqrtPriceLimitX96 <= TickMath.MIN_SQRT_PRICE) revert PriceLimitOutOfBounds();
        } else {
            if (sqrtPriceLimitX96 <= sqrtPrice) revert PriceLimitAlreadyExceeded();
            if (sqrtPriceLimitX96 >= TickMath.MAX_SQRT_PRICE) revert PriceLimitOutOfBounds();
        }

        int256 remaining = amountSpecified;
        int256 calculated = 0;

        while (!(remaining == 0 || sqrtPrice == sqrtPriceLimitX96)) {
            r.steps++;
            uint160 stepStart = sqrtPrice;
            (int24 tickNext, bool initialized) = _nextInitialized(manager, id, tick, tickSpacing, zeroForOne);
            r.slotsRead++;
            if (tickNext <= TickMath.MIN_TICK) tickNext = TickMath.MIN_TICK;
            if (tickNext >= TickMath.MAX_TICK) tickNext = TickMath.MAX_TICK;
            uint160 sqrtNext = TickMath.getSqrtPriceAtTick(tickNext);

            uint256 amountIn;
            uint256 amountOut;
            uint256 feeAmount;
            (sqrtPrice, amountIn, amountOut, feeAmount) = SwapMath.computeSwapStep(
                sqrtPrice,
                SwapMath.getSqrtPriceTarget(zeroForOne, sqrtNext, sqrtPriceLimitX96),
                liquidity,
                remaining,
                r.swapFee
            );

            if (amountSpecified > 0) {
                unchecked {
                    remaining -= amountOut.toInt256();
                }
                calculated -= (amountIn + feeAmount).toInt256();
            } else {
                unchecked {
                    remaining += (amountIn + feeAmount).toInt256();
                }
                calculated += amountOut.toInt256();
            }

            if (sqrtPrice == sqrtNext) {
                if (initialized) {
                    if (maxCrossings != 0 && r.crossings == maxCrossings) revert TooManyCrossings();
                    r.crossings++;
                    (, int128 liquidityNet) = manager.getTickLiquidity(id, tickNext);
                    r.slotsRead++;
                    unchecked {
                        if (zeroForOne) liquidityNet = -liquidityNet;
                    }
                    if (mutation != 2) liquidity = LiquidityMath.addDelta(liquidity, liquidityNet);
                }
                unchecked {
                    tick = (zeroForOne && mutation != 3) ? tickNext - 1 : tickNext;
                }
            } else if (sqrtPrice != stepStart) {
                tick = TickMath.getTickAtSqrtPrice(sqrtPrice);
            }
        }

        r.fullFill = remaining == 0;
        unchecked {
            if (zeroForOne != (amountSpecified < 0)) {
                r.amount0 = calculated.toInt128();
                r.amount1 = (amountSpecified - remaining).toInt128();
            } else {
                r.amount0 = (amountSpecified - remaining).toInt128();
                r.amount1 = calculated.toInt128();
            }
        }
    }

    /// Port of TickBitmap.nextInitializedTickWithinOneWord reading the word through extsload.
    function _nextInitialized(IPoolManager manager, PoolId id, int24 tick, int24 tickSpacing, bool lte)
        private
        view
        returns (int24 next, bool initialized)
    {
        unchecked {
            int24 compressed = TickBitmap.compress(tick, tickSpacing);
            if (lte) {
                (int16 wordPos, uint8 bitPos) = TickBitmap.position(compressed);
                uint256 mask = type(uint256).max >> (uint256(type(uint8).max) - bitPos);
                uint256 masked = manager.getTickBitmap(id, wordPos) & mask;
                initialized = masked != 0;
                next = initialized
                    ? (compressed - int24(uint24(bitPos - BitMath.mostSignificantBit(masked)))) * tickSpacing
                    : (compressed - int24(uint24(bitPos))) * tickSpacing;
            } else {
                (int16 wordPos, uint8 bitPos) = TickBitmap.position(++compressed);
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
