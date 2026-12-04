// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";

/// @title ReentrantToken (adversarial fixture)
/// @notice An ERC-20 whose `transferFrom` first calls `target` with configured calldata (for example
///         `AssayRouter.swap` or `measuredHop`) and records whether the call succeeded, then transfers normally.
///         Used to show that settlement-time re-entry into the router cannot succeed.
contract ReentrantToken is MockERC20 {
    address public target;
    bytes public reentryCall;
    uint256 public attempts;
    uint256 public successes;

    constructor() MockERC20("Reentrant", "RE", 18) {}

    function configure(address target_, bytes calldata call_) external {
        target = target_;
        reentryCall = call_;
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        if (target != address(0)) {
            attempts++;
            (bool ok,) = target.call(reentryCall);
            if (ok) successes++;
        }
        return super.transferFrom(from, to, amount);
    }
}
