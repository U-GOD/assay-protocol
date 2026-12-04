// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";

/// @title Hook stand-ins for testing the ENSv2 namer rule (test utility)
/// @notice The registry only needs a hook address with code; these contracts exercise each branch of `isNamer`.

/// @notice Exposes `owner()`, like an Ownable hook.
contract OwnableHookStub {
    address public owner;

    constructor(address owner_) {
        owner = owner_;
    }

    function transferOwnership(address next) external {
        require(msg.sender == owner, "not owner");
        owner = next;
    }
}

/// @notice Approves namers through `isContractNamer` and has no `owner()`.
contract ContractNamerHookStub {
    mapping(address => bool) public approved;

    function approve(address namer) external {
        approved[namer] = true;
    }

    function isContractNamer(address namer) external view returns (bool) {
        return approved[namer];
    }
}

/// @notice `owner()` reverts; namer approval is via `isContractNamer`.
contract RevertingOwnerHookStub {
    address public immutable namer;

    constructor(address namer_) {
        namer = namer_;
    }

    function owner() external pure returns (address) {
        revert("no owner");
    }

    function isContractNamer(address a) external view returns (bool) {
        return a == namer;
    }
}

/// @notice Has code but neither `owner()` nor `isContractNamer`.
contract PlainHookStub {
    uint256 public value;

    function set(uint256 v) external {
        value = v;
    }
}

/// @notice A hook that registers itself (namer rule: the account itself).
contract SelfRegisteringHookStub {
    function registerSelf(IAssayRegistry registry, string calldata label, IAssayRegistry.Hallmark calldata h)
        external
    {
        registry.register(label, address(this), h, address(0));
    }

    function activateSelf(IAssayRegistry registry) external {
        registry.activate(address(this));
    }
}
