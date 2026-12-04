// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BeforeSwapDelta} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

/// @title GasBurnerHook (adversarial fixture)
/// @notice Consumes all gas in `beforeSwap`. PoolManager.swap fails with out-of-gas. The router must treat this as
///         non-conforming (revert, nothing recorded), never as a violation.
/// @dev Permissions: BEFORE_SWAP_FLAG.
contract GasBurnerHook is BaseTestHooks {
    uint256 public sink;

    function beforeSwap(address, PoolKey calldata, SwapParams calldata, bytes calldata)
        external
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        while (true) {
            sink = sink + 1;
        }
        revert(); // unreachable
    }
}
