// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";

/// @title RebateHook (fixture, M2.6 finding F-04)
/// @notice Pays the trader `rebate` units of the unspecified currency in `afterSwap` through a negative return delta,
///         settling the payment itself. On an exact-output swap the unspecified currency is the input: a rebate equal
///         to the input makes the trader pay nothing; a larger rebate makes the trader receive input currency.
///         Never a violation (the trader is better off than the baseline).
/// @dev Permissions: AFTER_SWAP_FLAG | AFTER_SWAP_RETURNS_DELTA_FLAG. Must hold enough tokens.
contract RebateHook is BaseTestHooks {
    IPoolManager public immutable manager;
    uint256 public rebate;

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function setRebate(uint256 r) external {
        rebate = r;
    }

    function afterSwap(address, PoolKey calldata key, SwapParams calldata params, BalanceDelta, bytes calldata)
        external
        override
        returns (bytes4, int128)
    {
        uint256 r = rebate;
        if (r > 0) {
            bool specifiedIs0 = params.zeroForOne == (params.amountSpecified < 0);
            Currency c = specifiedIs0 ? key.currency1 : key.currency0;
            manager.sync(c);
            MockERC20(Currency.unwrap(c)).transfer(address(manager), r);
            manager.settle();
        }
        return (IHooks.afterSwap.selector, -int128(int256(r)));
    }
}
