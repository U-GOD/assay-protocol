// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BeforeSwapDelta} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";
import {IAssayRouter} from "../../../src/interfaces/IAssayRouter.sol";

/// @title FakeViolationHook (adversarial fixture)
/// @notice Reverts from `beforeSwap` with a payload shaped exactly like the router's `AssayViolation` error, as if
///         to frame a competitor or itself. The router must not record anything: violations come only from its own
///         measured frame.
/// @dev Permissions: BEFORE_SWAP_FLAG.
contract FakeViolationHook is BaseTestHooks {
    function beforeSwap(address, PoolKey calldata, SwapParams calldata, bytes calldata)
        external
        pure
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        bytes memory payload = abi.encodeWithSelector(IAssayRouter.AssayViolation.selector, 1e18, int256(1), 9e17);
        assembly ("memory-safe") {
            revert(add(payload, 0x20), mload(payload))
        }
    }
}
