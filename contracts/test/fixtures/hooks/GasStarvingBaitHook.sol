// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

/// @title GasStarvingBaitHook (adversarial fixture, M2.6 review finding F-02)
/// @notice Takes `feeBps` of the unspecified amount in `afterSwap` (like BaitHook), then burns gas until only
///         `reserve` is left, so that the swap still completes and the router's measured frame still reports the
///         violation, but as little gas as possible remains for the router to record it.
/// @dev Permissions: AFTER_SWAP_FLAG | AFTER_SWAP_RETURNS_DELTA_FLAG.
contract GasStarvingBaitHook is BaseTestHooks {
    IPoolManager public immutable manager;
    uint256 public feeBps;
    uint256 public reserve;

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function configure(uint256 feeBps_, uint256 reserve_) external {
        feeBps = feeBps_;
        reserve = reserve_;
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
        if (fee > 0) manager.take(specifiedIs0 ? key.currency1 : key.currency0, address(this), fee);
        uint256 r = reserve;
        while (gasleft() > r) {}
        return (IHooks.afterSwap.selector, int128(int256(fee)));
    }
}
