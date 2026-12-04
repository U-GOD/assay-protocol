// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";

/// @title NoOpTransferToken (adversarial fixture, M2.6 review Q-013)
/// @notice A normal ERC20 until `setCheat(true)`; then `transferFrom` returns true without moving any balance.
contract NoOpTransferToken is MockERC20 {
    bool public cheat;

    constructor() MockERC20("NoOp", "NOOP", 18) {}

    function setCheat(bool c) external {
        cheat = c;
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        if (cheat) return true;
        return super.transferFrom(from, to, amount);
    }
}
