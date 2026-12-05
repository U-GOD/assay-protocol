// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {LPFeeLibrary} from "v4-core/src/libraries/LPFeeLibrary.sol";
import {ERC20} from "solmate/src/tokens/ERC20.sol";
import {SafeTransferLib} from "solmate/src/utils/SafeTransferLib.sol";
import {CurveMeter} from "../meter/CurveMeter.sol";
import {IAssayRegistry} from "../interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../interfaces/IAssayRouter.sol";

/// @title AssayRouter
/// @notice Executes single-hop Uniswap v4 swaps on registered hooks only if the trader's cost is within the hook's
///         declared envelope relative to an exact hook-free baseline (D-002, D-003). A clean measurement outside
///         the envelope is undone and recorded as a violation (D-011); any other failure is non-conforming and
///         records nothing.
/// @dev Specification: docs/IMPLEMENTATION_PLAN.md sections 3.3, 3.4 and 5.4. Invariants I-3, I-4, I-5, I-11.
///
///      Measured frame. Inside `unlockCallback` the router computes the baseline, then calls itself
///      (`measuredHop`). That frame performs `PoolManager.swap`, checks the full fill and the envelope, and either
///      returns the delta or reverts. A revert undoes every effect of the swap, including PoolManager transient
///      deltas, so a violation moves no tokens. A violation is recognized only from a payload produced by the
///      router's own code: every failure of `PoolManager.swap` is caught and replaced by `MeasuredSwapFailed`,
///      the hook's revert data is never copied, and nothing external is called after the swap returns.
contract AssayRouter is IAssayRouter, IUnlockCallback {
    using SafeTransferLib for ERC20;
    using LPFeeLibrary for uint24;

    /// @dev Exact size of an `AssayViolation(uint256,int256,uint256)` revert payload.
    uint256 internal constant VIOLATION_PAYLOAD_SIZE = 4 + 3 * 32;
    /// @dev Upper bound on return data copied from the measured frame (its legitimate payloads are at most 100 bytes).
    uint256 internal constant MAX_RETURN_BYTES = 256;
    uint256 internal constant BPS = 10_000;

    IPoolManager public immutable manager;
    IAssayRegistry public immutable registry;
    uint32 public immutable maxSteps;
    uint32 public immutable maxCrossings;

    /// @dev Result of the unlocked section, passed back to `swap`.
    struct HopResult {
        bool violated;
        uint256 amountIn;
        uint256 amountOut;
        uint256 inputRefund;
        uint256 baselineAmount;
        int256 actualAmount;
        uint256 boundAmount;
    }

    constructor(IPoolManager manager_, IAssayRegistry registry_, uint32 maxSteps_, uint32 maxCrossings_) {
        if (maxSteps_ == 0 || maxCrossings_ == 0) revert InvalidCaps();
        manager = manager_;
        registry = registry_;
        maxSteps = maxSteps_;
        maxCrossings = maxCrossings_;
    }

    // ------------------------------------------------------------------
    // Entry point
    // ------------------------------------------------------------------

    /// @inheritdoc IAssayRouter
    function swap(GuardedSwap calldata p)
        external
        returns (Outcome outcome, uint256 amountIn, uint256 amountOut, uint256 inputRefund)
    {
        if (block.timestamp > p.deadline) revert DeadlineExpired();
        if (p.amountSpecified == 0) revert ZeroAmount();
        // Native ETH is always currency0 in v4; unsupported in v1 (D-001).
        if (Currency.unwrap(p.key.currency0) == address(0)) revert UnsupportedCurrency();
        if (p.recipient == address(0)) revert InvalidRecipient();

        address hook = address(p.key.hooks);
        (IAssayRegistry.Status status, IAssayRegistry.Hallmark memory h, bool codeMatches, bool bonded) =
            registry.guardView(hook);
        if (status != IAssayRegistry.Status.Active) revert HookNotGuardable(GuardFailure.NotActive);
        if (!codeMatches) revert HookNotGuardable(GuardFailure.CodeHashMismatch);
        if (!bonded) revert HookNotGuardable(GuardFailure.NotBonded);

        // M2.6 F-01. Anyone can create a pool that uses a registered hook. A static LP fee is chosen by the pool's
        // creator, not by the hook, so a static fee above the hallmark is non-conforming, never a violation.
        // A dynamic LP fee can only be set by the hook (PoolManager.updateDynamicLPFee or a beforeSwap override;
        // the initial dynamic fee is 0), so dynamic-fee pools stay measured against the hallmark.
        if (!p.key.fee.isDynamicFee() && p.key.fee > h.maxLpFeePips) {
            revert NonConforming(NonConformity.PoolFeeAboveHallmark);
        }

        HopResult memory r = abi.decode(manager.unlock(abi.encode(msg.sender, p, h)), (HopResult));

        if (!r.violated) {
            emit GuardedSwapExecuted(
                p.key.toId(), hook, msg.sender, r.amountIn, r.amountOut, r.inputRefund, r.baselineAmount
            );
            return (Outcome.Executed, r.amountIn, r.amountOut, r.inputRefund);
        }

        // M2.6 F-05: the bounty goes to the reporter named in the transaction (zero means the caller), so contract
        // callers and relayers can name the payee. The field is not authenticated: it binds only a byte-for-byte
        // replay; anyone can send the same swap naming itself (D-022, review finding N-02).
        address reporter = p.reporter == address(0) ? msg.sender : p.reporter;

        ViolationEvidence memory e = ViolationEvidence({
            poolId: p.key.toId(),
            hook: hook,
            zeroForOne: p.zeroForOne,
            amountSpecified: p.amountSpecified,
            sqrtPriceLimitX96: p.sqrtPriceLimitX96,
            hookDataHash: keccak256(p.hookData),
            hallmarkVersion: h.version,
            maxLpFeePips: h.maxLpFeePips,
            maxExtraBps: p.zeroForOne ? h.maxExtraBps0to1 : h.maxExtraBps1to0,
            baselineAmount: r.baselineAmount,
            actualAmount: r.actualAmount,
            boundAmount: r.boundAmount,
            meterVersion: CurveMeter.METER_VERSION
        });
        bytes32 evidenceHash = keccak256(abi.encode(e));
        emit ViolationDetected(e.poolId, hook, reporter, evidenceHash, e);

        // The swap has already been undone. A failure to record must not turn into a successful swap.
        try registry.recordViolation(hook, reporter, evidenceHash) {}
        catch {
            emit ViolationRecordingFailed(hook, evidenceHash);
        }
        return (Outcome.ViolationRecorded, 0, 0, 0);
    }

    // ------------------------------------------------------------------
    // Unlocked section
    // ------------------------------------------------------------------

    /// @inheritdoc IUnlockCallback
    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(manager)) revert NotPoolManager();
        (address trader, GuardedSwap memory p, IAssayRegistry.Hallmark memory h) =
            abi.decode(data, (address, GuardedSwap, IAssayRegistry.Hallmark));

        bool exactIn = p.amountSpecified < 0;
        bool specifiedIs0 = p.zeroForOne == exactIn;

        // 1. Baseline. Any meter revert (caps, price limit, fee) reverts the whole transaction: non-conforming.
        CurveMeter.Quote memory q = CurveMeter.quote(
            manager,
            p.key.toId(),
            p.key.tickSpacing,
            p.zeroForOne,
            p.amountSpecified,
            p.sqrtPriceLimitX96,
            h.maxLpFeePips,
            maxSteps,
            maxCrossings
        );
        if (!q.fullFill) revert NonConforming(NonConformity.BaselinePartialFill);

        HopResult memory r;
        {
            int128 baseUnspecified = specifiedIs0 ? q.amount1 : q.amount0;
            uint256 bps = p.zeroForOne ? h.maxExtraBps0to1 : h.maxExtraBps1to0;
            if (exactIn) {
                // Output owed to the caller is non-negative in the hook-free baseline.
                r.baselineAmount = uint256(int256(baseUnspecified));
                r.boundAmount = r.baselineAmount * (BPS - bps) / BPS; // floor
            } else {
                r.baselineAmount = uint256(-int256(baseUnspecified));
                r.boundAmount = (r.baselineAmount * (BPS + bps) + BPS - 1) / BPS; // ceil
            }
        }

        // 2. Measured frame, with bounded return data.
        (bool ok, bytes memory ret) = _callMeasuredHop(
            abi.encodeCall(
                this.measuredHop,
                (
                    p.key,
                    SwapParams(p.zeroForOne, p.amountSpecified, p.sqrtPriceLimitX96),
                    p.hookData,
                    r.baselineAmount,
                    r.boundAmount
                )
            )
        );

        if (!ok) {
            bytes4 sel = ret.length >= 4 ? bytes4(ret) : bytes4(0);
            if (sel == AssayViolation.selector && ret.length == VIOLATION_PAYLOAD_SIZE) {
                (uint256 b, int256 actual, uint256 bound) =
                    abi.decode(_stripSelector(ret), (uint256, int256, uint256));
                // Defense in depth: the payload must carry the values this frame passed in.
                if (b != r.baselineAmount || bound != r.boundAmount) {
                    revert NonConforming(NonConformity.UnexpectedFailure);
                }
                r.violated = true;
                r.actualAmount = actual;
                return abi.encode(r);
            }
            if (sel == MeasuredSwapFailed.selector) revert NonConforming(NonConformity.SwapFailed);
            if (sel == MeasuredPartialFill.selector) revert NonConforming(NonConformity.ActualPartialFill);
            revert NonConforming(NonConformity.UnexpectedFailure);
        }
        if (ret.length != 32) revert NonConforming(NonConformity.UnexpectedFailure);
        BalanceDelta delta = abi.decode(ret, (BalanceDelta));

        // 3. Trader limit, then settlement. The envelope already holds.
        int128 spec = specifiedIs0 ? delta.amount0() : delta.amount1();
        int128 unspec = specifiedIs0 ? delta.amount1() : delta.amount0();
        if (exactIn) {
            r.amountIn = uint256(-int256(spec));
            r.amountOut = uint256(int256(unspec));
            r.actualAmount = int256(unspec);
            if (r.amountOut < p.limitAmount) revert LimitNotMet(r.amountOut, p.limitAmount);
        } else {
            // The input side is normally owed by the trader (unspec < 0). A hook may pay more than the whole input
            // (unspec >= 0): then the trader pays nothing and the recipient also receives `inputRefund` (M2.6 F-04).
            if (unspec < 0) r.amountIn = uint256(-int256(unspec));
            else r.inputRefund = uint256(int256(unspec));
            r.amountOut = uint256(int256(spec));
            r.actualAmount = -int256(unspec);
            if (r.amountIn > p.limitAmount) revert LimitNotMet(r.amountIn, p.limitAmount);
        }

        _resolve(p.key.currency0, delta.amount0(), trader, p.recipient);
        _resolve(p.key.currency1, delta.amount1(), trader, p.recipient);
        return abi.encode(r);
    }

    /// @notice The measured frame. Callable only by this contract, from `unlockCallback`.
    /// @dev Returns the caller delta of a full-fill swap within the envelope, or reverts with one of:
    ///      `MeasuredSwapFailed` (any failure of PoolManager.swap), `MeasuredPartialFill`, or `AssayViolation`.
    ///      Nothing external is called after `PoolManager.swap` returns.
    function measuredHop(
        PoolKey calldata key,
        SwapParams calldata params,
        bytes calldata hookData,
        uint256 baselineAmount,
        uint256 boundAmount
    ) external returns (BalanceDelta delta) {
        if (msg.sender != address(this)) revert NotSelf();

        // `catch` without a parameter does not copy the hook-controlled revert data.
        try manager.swap(key, params, hookData) returns (BalanceDelta d) {
            delta = d;
        } catch {
            revert MeasuredSwapFailed();
        }

        bool exactIn = params.amountSpecified < 0;
        bool specifiedIs0 = params.zeroForOne == exactIn;
        int128 spec = specifiedIs0 ? delta.amount0() : delta.amount1();
        int128 unspec = specifiedIs0 ? delta.amount1() : delta.amount0();

        if (int256(spec) != params.amountSpecified) revert MeasuredPartialFill();

        if (exactIn) {
            int256 actualOut = int256(unspec);
            if (actualOut < int256(boundAmount)) revert AssayViolation(baselineAmount, actualOut, boundAmount);
        } else {
            int256 actualIn = -int256(unspec);
            if (actualIn > int256(boundAmount)) revert AssayViolation(baselineAmount, actualIn, boundAmount);
        }
    }

    // ------------------------------------------------------------------
    // Internal
    // ------------------------------------------------------------------

    /// @dev Calls this contract with all available gas, copying at most MAX_RETURN_BYTES of return data.
    function _callMeasuredHop(bytes memory callData) internal returns (bool ok, bytes memory ret) {
        uint256 size;
        assembly ("memory-safe") {
            ok := call(gas(), address(), 0, add(callData, 0x20), mload(callData), 0, 0)
            size := returndatasize()
        }
        if (size > MAX_RETURN_BYTES) size = MAX_RETURN_BYTES;
        ret = new bytes(size);
        assembly ("memory-safe") {
            returndatacopy(add(ret, 0x20), 0, size)
        }
    }

    function _stripSelector(bytes memory payload) internal pure returns (bytes memory out) {
        out = new bytes(payload.length - 4);
        for (uint256 i; i < out.length; ++i) {
            out[i] = payload[i + 4];
        }
    }

    function _resolve(Currency currency, int128 amount, address trader, address recipient) internal {
        if (amount < 0) {
            manager.sync(currency);
            ERC20(Currency.unwrap(currency)).safeTransferFrom(trader, address(manager), uint256(uint128(-amount)));
            manager.settle();
        } else if (amount > 0) {
            manager.take(currency, recipient, uint256(uint128(amount)));
        }
    }
}
