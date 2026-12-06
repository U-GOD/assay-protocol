// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";

interface IERC20Transfer {
    function transfer(address to, uint256 amount) external returns (bool);
}

/// @title AssayDemoHook (public test network demonstration)
/// @notice Takes `feeBps` of each swap's unspecified amount in `afterSwap`, through a return delta. Used by
///         `SepoliaDemo.s.sol` to show an honest outcome (a fee inside the declared hallmark) and a violation (the
///         owner raises the fee past it). Unlike the local `OwnedBaitHook` fixture, it is safe to leave on a public
///         network:
///         - only the immutable `owner` can change the fee or withdraw what the hook collected;
///         - the fee is capped at `MAX_FEE_BPS`;
///         - `afterSwap` accepts calls only from the PoolManager;
///         - there is no arbitrary call, no side call and no ETH handling.
///         `owner()` makes the owner a namer of the hook under the ENSv2 rule, so it can register the hook and become
///         its operator.
/// @dev Permissions: AFTER_SWAP_FLAG | AFTER_SWAP_RETURNS_DELTA_FLAG, encoded in the address (CREATE2 salt search).
///      Not audited. A demonstration hook, not a production hook.
contract AssayDemoHook is BaseTestHooks {
    uint256 public constant MAX_FEE_BPS = 500;

    IPoolManager public immutable manager;
    address public immutable owner;
    uint256 public feeBps;

    event FeeSet(uint256 feeBps);

    error NotOwner();
    error NotPoolManager();
    error FeeTooHigh(uint256 feeBps);

    constructor(IPoolManager manager_, address owner_, uint256 feeBps_) {
        if (feeBps_ > MAX_FEE_BPS) revert FeeTooHigh(feeBps_);
        manager = manager_;
        owner = owner_;
        feeBps = feeBps_;
        emit FeeSet(feeBps_);
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    function setFeeBps(uint256 bps) external onlyOwner {
        if (bps > MAX_FEE_BPS) revert FeeTooHigh(bps);
        feeBps = bps;
        emit FeeSet(bps);
    }

    /// @notice Sends tokens the hook collected as fees.
    function withdraw(Currency currency, address to, uint256 amount) external onlyOwner {
        require(IERC20Transfer(Currency.unwrap(currency)).transfer(to, amount), "AssayDemoHook: transfer failed");
    }

    function afterSwap(address, PoolKey calldata key, SwapParams calldata params, BalanceDelta delta, bytes calldata)
        external
        override
        returns (bytes4, int128)
    {
        if (msg.sender != address(manager)) revert NotPoolManager();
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
