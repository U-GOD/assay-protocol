// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BeforeSwapDelta} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

/// @title ReturnBombHook (adversarial fixture)
/// @notice Reverts from `beforeSwap` with `bombSize` bytes of revert data, trying to make callers spend their gas
///         copying it. The router must not copy it and must treat the swap as non-conforming.
/// @dev Permissions: BEFORE_SWAP_FLAG.
contract ReturnBombHook is BaseTestHooks {
    uint256 public bombSize = 100_000;

    function setBombSize(uint256 size) external {
        bombSize = size;
    }

    function beforeSwap(address, PoolKey calldata, SwapParams calldata, bytes calldata)
        external
        view
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        uint256 size = bombSize;
        assembly ("memory-safe") {
            revert(0, size)
        }
    }
}
