// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

/// @title OwnedBaitHook (integration fixture)
/// @notice BaitHook behavior (takes `feeBps` of the unspecified amount in `afterSwap` through a return delta) with an
///         `owner()`, so an ordinary account can register it under the ENSv2 namer rule and act as its operator, and
///         with optional side calls made from `afterSwap`, so a hook that is its own operator can try to act on the
///         registry or vault in the middle of a measured swap. Side call results are recorded, never required.
/// @dev Permissions: AFTER_SWAP_FLAG | AFTER_SWAP_RETURNS_DELTA_FLAG. Accepts ETH (bond withdrawals when the hook is
///      its own operator).
contract OwnedBaitHook is BaseTestHooks {
    IPoolManager public immutable manager;
    address public owner;
    uint256 public feeBps;

    address[] internal _targets;
    bytes[] internal _calls;
    uint256 public sideCallAttempts;
    uint256 public sideCallSuccesses;

    constructor(IPoolManager manager_, address owner_) {
        manager = manager_;
        owner = owner_;
    }

    receive() external payable {}

    function setFeeBps(uint256 bps) external {
        feeBps = bps;
    }

    function setSideCalls(address[] calldata targets, bytes[] calldata calls) external {
        delete _targets;
        delete _calls;
        for (uint256 i; i < calls.length; ++i) {
            _targets.push(targets[i]);
            _calls.push(calls[i]);
        }
    }

    /// @notice Lets the test act as the hook (for a hook that is its own operator).
    function exec(address target, bytes calldata data, uint256 value) external returns (bytes memory) {
        (bool ok, bytes memory ret) = target.call{value: value}(data);
        if (!ok) {
            assembly ("memory-safe") {
                revert(add(ret, 32), mload(ret))
            }
        }
        return ret;
    }

    function afterSwap(address, PoolKey calldata key, SwapParams calldata params, BalanceDelta delta, bytes calldata)
        external
        override
        returns (bytes4, int128)
    {
        for (uint256 i; i < _calls.length; ++i) {
            sideCallAttempts++;
            (bool ok,) = _targets[i].call(_calls[i]);
            if (ok) sideCallSuccesses++;
        }
        bool specifiedIs0 = params.zeroForOne == (params.amountSpecified < 0);
        int128 unspecified = specifiedIs0 ? delta.amount1() : delta.amount0();
        uint256 abs = unspecified < 0 ? uint256(uint128(-unspecified)) : uint256(uint128(unspecified));
        uint256 fee = abs * feeBps / 10_000;
        if (fee > 0) {
            manager.take(specifiedIs0 ? key.currency1 : key.currency0, address(this), fee);
        }
        return (IHooks.afterSwap.selector, int128(int256(fee)));
    }
}
