// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BeforeSwapDelta, toBeforeSwapDelta} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";
import {CurrencySettler} from "v4-core/test/utils/CurrencySettler.sol";

/// @title CustomCurveHook (fixture)
/// @notice Replaces the pool's curve for exact-input swaps: it takes the whole input and pays
///         `input * rateNum / rateDen` of the other currency from its own balance, so the concentrated-liquidity
///         swap runs with zero amount. The router measures the result against the hook-free baseline like any other
///         hook: a generous rate executes, a poor rate is a violation.
/// @dev Permissions: BEFORE_SWAP_FLAG | BEFORE_SWAP_RETURNS_DELTA_FLAG. Exact input only. Must hold both currencies.
contract CustomCurveHook is BaseTestHooks {
    using CurrencySettler for Currency;

    IPoolManager public immutable manager;
    uint256 public rateNum = 1;
    uint256 public rateDen = 1;

    constructor(IPoolManager manager_) {
        manager = manager_;
    }

    function setRate(uint256 num, uint256 den) external {
        rateNum = num;
        rateDen = den;
    }

    function beforeSwap(address, PoolKey calldata key, SwapParams calldata params, bytes calldata)
        external
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        require(params.amountSpecified < 0, "CustomCurveHook: exact input only");
        uint256 amountIn = uint256(-params.amountSpecified);
        uint256 amountOut = amountIn * rateNum / rateDen;
        (Currency input, Currency output) =
            params.zeroForOne ? (key.currency0, key.currency1) : (key.currency1, key.currency0);
        // Hook receives the input and pays the output; specified delta cancels amountSpecified entirely.
        input.take(manager, address(this), amountIn, false);
        output.settle(manager, address(this), amountOut, false);
        return (
            IHooks.beforeSwap.selector,
            toBeforeSwapDelta(int128(int256(amountIn)), -int128(int256(amountOut))),
            0
        );
    }
}
