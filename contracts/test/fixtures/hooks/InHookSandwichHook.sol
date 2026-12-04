// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";
import {CurrencySettler} from "v4-core/test/utils/CurrencySettler.sol";

/// @title InHookSandwichHook (adversarial fixture)
/// @notice In `beforeSwap` the hook buys in the trader's direction with `frontRunAmount` of its own tokens; in
///         `afterSwap` it sells everything it bought. The trader executes at a worse price. PoolManager does not call
///         a hook for swaps the hook itself makes, so this does not recurse. The router must record a violation
///         when the trader's loss exceeds the envelope.
/// @dev Permissions: BEFORE_SWAP_FLAG | AFTER_SWAP_FLAG. The hook must hold both currencies.
contract InHookSandwichHook is BaseTestHooks {
    using CurrencySettler for Currency;

    IPoolManager public immutable manager;
    uint256 public frontRunAmount;
    int128 internal _bought; // output of the front-run, sold back in afterSwap

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function setFrontRunAmount(uint256 amount) external {
        frontRunAmount = amount;
    }

    function beforeSwap(address, PoolKey calldata key, SwapParams calldata params, bytes calldata)
        external
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        if (frontRunAmount != 0) {
            BalanceDelta d = manager.swap(
                key,
                SwapParams(
                    params.zeroForOne,
                    -int256(frontRunAmount),
                    params.zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
                ),
                ""
            );
            _bought = _settle(key, d);
        }
        return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }

    function afterSwap(address, PoolKey calldata key, SwapParams calldata params, BalanceDelta, bytes calldata)
        external
        override
        returns (bytes4, int128)
    {
        if (_bought > 0) {
            BalanceDelta d = manager.swap(
                key,
                SwapParams(
                    !params.zeroForOne,
                    -int256(_bought),
                    !params.zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
                ),
                ""
            );
            _settle(key, d);
            _bought = 0;
        }
        return (IHooks.afterSwap.selector, 0);
    }

    /// @dev Settles the hook's own delta; returns the positive side received.
    function _settle(PoolKey calldata key, BalanceDelta d) internal returns (int128 received) {
        received = _resolve(key.currency0, d.amount0());
        int128 r1 = _resolve(key.currency1, d.amount1());
        if (r1 > 0) received = r1;
    }

    function _resolve(Currency c, int128 amount) internal returns (int128) {
        if (amount < 0) c.settle(manager, address(this), uint256(uint128(-amount)), false);
        else if (amount > 0) c.take(manager, address(this), uint256(uint128(amount)), false);
        return amount;
    }
}
