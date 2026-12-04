// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";
import {CurveMeter} from "../../src/meter/CurveMeter.sol";

/// @title MeterHarness (test utility)
/// @notice External wrapper around the internal CurveMeter library so tests can call it with a gas limit,
///         catch its reverts, and measure gas.
contract MeterHarness {
    function quote(
        IPoolManager manager,
        PoolId id,
        int24 tickSpacing,
        bool zeroForOne,
        int256 amountSpecified,
        uint160 sqrtPriceLimitX96,
        uint24 lpFee,
        uint32 maxSteps,
        uint32 maxCrossings
    ) external view returns (CurveMeter.Quote memory) {
        return CurveMeter.quote(
            manager, id, tickSpacing, zeroForOne, amountSpecified, sqrtPriceLimitX96, lpFee, maxSteps, maxCrossings
        );
    }
}
