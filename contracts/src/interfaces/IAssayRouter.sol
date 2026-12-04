// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";

/// @title IAssayRouter
/// @notice Guarded single-hop swaps measured against an exact hook-free baseline.
/// @dev Specification: docs/IMPLEMENTATION_PLAN.md sections 3.3, 3.4 and 5.4. Decisions D-003, D-005, D-011.
interface IAssayRouter {
    struct GuardedSwap {
        PoolKey key;
        bool zeroForOne;
        int256 amountSpecified; // < 0 exact input, > 0 exact output
        uint160 sqrtPriceLimitX96;
        uint256 limitAmount; // minimum output (exact input) or maximum input (exact output)
        address recipient;
        uint256 deadline;
        bytes hookData;
        address reporter; // bounty recipient if a violation is recorded; zero means msg.sender (M2.6 F-05)
    }

    enum Outcome {
        Executed,
        ViolationRecorded
    }

    /// @notice Why a hook cannot be used through the router (checked before any swap).
    enum GuardFailure {
        NotActive,
        CodeHashMismatch,
        NotBonded
    }

    /// @notice Why a swap was non-conforming. Nothing is recorded against the hook in any of these cases.
    enum NonConformity {
        BaselinePartialFill, // the hook-free baseline itself cannot fill the amount (price limit or liquidity)
        SwapFailed, // PoolManager.swap reverted (hook revert, out of gas, invalid hook response, ...)
        ActualPartialFill, // the real swap did not fill the specified amount exactly
        UnexpectedFailure, // the measured frame failed without a recognized payload
        PoolFeeAboveHallmark // the pool's static LP fee exceeds the hallmark's maxLpFeePips (M2.6 F-01)
    }

    /// @notice Evidence of a violation. Reproducible from the pre-swap state of the violation transaction.
    struct ViolationEvidence {
        PoolId poolId;
        address hook;
        bool zeroForOne;
        int256 amountSpecified;
        uint160 sqrtPriceLimitX96;
        bytes32 hookDataHash;
        uint32 hallmarkVersion;
        uint24 maxLpFeePips;
        uint16 maxExtraBps;
        uint256 baselineAmount; // baseline output (exact input) or input (exact output)
        int256 actualAmount; // actual output (exact input) or input (exact output); may be negative
        uint256 boundAmount; // envelope bound (D-003)
        uint32 meterVersion;
    }

    error DeadlineExpired();
    error ZeroAmount();
    error UnsupportedCurrency();
    error InvalidRecipient();
    error InvalidCaps();
    error HookNotGuardable(GuardFailure reason);
    error NonConforming(NonConformity reason);
    error LimitNotMet(uint256 amount, uint256 limit);
    error NotPoolManager();
    error NotSelf();

    /// @dev Only ever produced by the router's own measured frame; never forwarded from external calls.
    error AssayViolation(uint256 baselineAmount, int256 actualAmount, uint256 boundAmount);
    /// @dev Produced by the measured frame for any failure of PoolManager.swap.
    error MeasuredSwapFailed();
    /// @dev Produced by the measured frame when the specified side was not filled exactly.
    error MeasuredPartialFill();

    /// @param amountIn Input currency paid by the trader (0 if the hook paid the whole input side).
    /// @param amountOut Output currency delivered to the recipient.
    /// @param inputRefund Input currency delivered to the recipient when a hook pays more than the whole input on an
    ///        exact-output swap (then amountIn is 0); 0 otherwise (M2.6 F-04).
    event GuardedSwapExecuted(
        PoolId indexed poolId,
        address indexed hook,
        address indexed trader,
        uint256 amountIn,
        uint256 amountOut,
        uint256 inputRefund,
        uint256 baselineAmount
    );
    event ViolationDetected(
        PoolId indexed poolId, address indexed hook, address indexed reporter, bytes32 evidenceHash, ViolationEvidence evidence
    );
    event ViolationRecordingFailed(address indexed hook, bytes32 evidenceHash);

    /// @return outcome Executed, or ViolationRecorded (nothing moved; the hook was reported).
    /// @return amountIn Input currency paid by the trader.
    /// @return amountOut Output currency delivered to the recipient.
    /// @return inputRefund Input currency delivered to the recipient (exact output where the hook overpays).
    function swap(GuardedSwap calldata params)
        external
        returns (Outcome outcome, uint256 amountIn, uint256 amountOut, uint256 inputRefund);
}
