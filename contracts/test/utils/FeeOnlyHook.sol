// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

/// @title FeeOnlyHook (test utility)
/// @notice A hook whose only effect is the LP fee: `beforeSwap` returns an optional fee override and no deltas,
///         and `setDynamic` sets the pool's dynamic LP fee in slot0. Used to exercise dynamic-fee paths of the
///         meter. With this hook, the PoolManager's result equals the hook-free baseline at the effective fee.
/// @dev Must be deployed at an address with only BEFORE_SWAP_FLAG set in its low bits (use deployCodeTo).
contract FeeOnlyHook is BaseTestHooks {
    IPoolManager public immutable manager;

    /// @notice 0 for no override, otherwise `fee | LPFeeLibrary.OVERRIDE_FEE_FLAG`.
    uint24 public overrideFee;

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function setOverride(uint24 fee) external {
        overrideFee = fee;
    }

    function setDynamic(PoolKey calldata key, uint24 fee) external {
        manager.updateDynamicLPFee(key, fee);
    }

    function beforeSwap(address, PoolKey calldata, SwapParams calldata, bytes calldata)
        external
        view
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, overrideFee);
    }
}
