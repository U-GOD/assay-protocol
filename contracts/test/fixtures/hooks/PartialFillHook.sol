// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";
import {CurrencySettler} from "v4-core/test/utils/CurrencySettler.sol";

/// @title PartialFillHook (adversarial fixture)
/// @notice In `beforeSwap` the hook trades in the trader's direction until the price is one unit short of the
///         trader's price limit, so the trader's swap can only fill partially. The router must treat a partial fill
///         as non-conforming (revert, nothing recorded).
/// @dev Permissions: BEFORE_SWAP_FLAG. The hook must hold both currencies. Requires a non-extreme price limit.
contract PartialFillHook is BaseTestHooks {
    using CurrencySettler for Currency;

    IPoolManager public immutable manager;

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function beforeSwap(address, PoolKey calldata key, SwapParams calldata params, bytes calldata)
        external
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        uint160 target = params.zeroForOne ? params.sqrtPriceLimitX96 + 1 : params.sqrtPriceLimitX96 - 1;
        BalanceDelta d = manager.swap(key, SwapParams(params.zeroForOne, -type(int128).max, target), "");
        _resolve(key.currency0, d.amount0());
        _resolve(key.currency1, d.amount1());
        return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }

    function _resolve(Currency c, int128 amount) internal {
        if (amount < 0) c.settle(manager, address(this), uint256(uint128(-amount)), false);
        else if (amount > 0) c.take(manager, address(this), uint256(uint128(amount)), false);
    }
}
