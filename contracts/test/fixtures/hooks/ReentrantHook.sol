// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

/// @title ReentrantHook (adversarial fixture)
/// @notice During `beforeSwap`, tries to re-enter the router through each of its external functions (`swap`,
///         `unlockCallback`, `measuredHop`) with caller-supplied calldata and records whether any call succeeded.
///         Otherwise behaves honestly. Every re-entry must fail and the swap must execute normally.
/// @dev Permissions: BEFORE_SWAP_FLAG.
contract ReentrantHook is BaseTestHooks {
    address public target;
    bytes[] internal _calls;
    uint256 public attempts;
    uint256 public successes;

    function configure(address target_, bytes[] calldata calls) external {
        target = target_;
        delete _calls;
        for (uint256 i; i < calls.length; ++i) {
            _calls.push(calls[i]);
        }
    }

    function beforeSwap(address, PoolKey calldata, SwapParams calldata, bytes calldata)
        external
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        for (uint256 i; i < _calls.length; ++i) {
            attempts++;
            (bool ok,) = target.call(_calls[i]);
            if (ok) successes++;
        }
        return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }
}
