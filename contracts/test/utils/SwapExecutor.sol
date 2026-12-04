// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {CurrencySettler} from "v4-core/test/utils/CurrencySettler.sol";

/// @title SwapExecutor (test utility)
/// @notice unlock -> PoolManager.swap -> settle/take, returning exactly the BalanceDelta that `swap` returned.
/// @dev v4-core's PoolSwapTest is deliberately not used: its extra checks can revert independently of the swap,
///      which would be misread as a PoolManager revert by the differential suite. The executor must hold enough
///      of both currencies (tests mint to it). Settlement happens after `swap` returns and cannot alter the delta.
contract SwapExecutor is IUnlockCallback {
    using CurrencySettler for Currency;

    IPoolManager public immutable manager;

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function exec(PoolKey calldata key, SwapParams calldata params) external returns (BalanceDelta delta) {
        delta = abi.decode(manager.unlock(abi.encode(key, params)), (BalanceDelta));
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        require(msg.sender == address(manager), "SwapExecutor: not PoolManager");
        (PoolKey memory key, SwapParams memory params) = abi.decode(data, (PoolKey, SwapParams));
        BalanceDelta delta = manager.swap(key, params, "");
        _resolve(key.currency0, delta.amount0());
        _resolve(key.currency1, delta.amount1());
        return abi.encode(delta);
    }

    function _resolve(Currency currency, int128 amount) private {
        if (amount < 0) currency.settle(manager, address(this), uint256(uint128(-amount)), false);
        else if (amount > 0) currency.take(manager, address(this), uint256(uint128(amount)), false);
    }
}
