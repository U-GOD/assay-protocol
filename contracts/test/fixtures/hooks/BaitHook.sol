// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

/// @title BaitHook (adversarial fixture)
/// @notice Takes `feeBps` of the unspecified amount in `afterSwap` through a return delta: the trader receives less
///         output (exact input) or pays more input (exact output) than the pool's curve gives. A quote that ignores
///         the hook's return delta looks normal. With `feeBps` above the declared `maxExtraBps` the router must
///         record a violation; at or below it, the swap must execute.
/// @dev Permissions: AFTER_SWAP_FLAG | AFTER_SWAP_RETURNS_DELTA_FLAG.
contract BaitHook is BaseTestHooks {
    IPoolManager public immutable manager;
    uint256 public feeBps;

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function setFeeBps(uint256 bps) external {
        feeBps = bps;
    }

    function afterSwap(address, PoolKey calldata key, SwapParams calldata params, BalanceDelta delta, bytes calldata)
        external
        override
        returns (bytes4, int128)
    {
        bool specifiedIs0 = params.zeroForOne == (params.amountSpecified < 0);
        int128 unspecified = specifiedIs0 ? delta.amount1() : delta.amount0();
        uint256 abs = unspecified < 0 ? uint256(uint128(-unspecified)) : uint256(uint128(unspecified));
        uint256 fee = abs * feeBps / 10_000;
        if (fee > 0) {
            // Take the fee now; the positive hook delta returned below offsets this debit.
            manager.take(specifiedIs0 ? key.currency1 : key.currency0, address(this), fee);
        }
        return (IHooks.afterSwap.selector, int128(int256(fee)));
    }
}
