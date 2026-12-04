// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title MockBondVault (test utility)
/// @notice Stands in for BondVault in registry and router tests until M2.2. Bonding is set directly by tests.
///         `onViolation` records the call and freezes (unbonds) the hook, as the real vault does.
contract MockBondVault {
    address public registry;
    mapping(address hook => bool) public bonded;

    uint256 public violationCalls;
    address public lastHook;
    address public lastReporter;
    bool public revertOnViolation;

    function setRegistry(address registry_) external {
        registry = registry_;
    }

    function setBonded(address hook, bool b) external {
        bonded[hook] = b;
    }

    function setRevertOnViolation(bool r) external {
        revertOnViolation = r;
    }

    function isBonded(address hook) external view returns (bool) {
        return bonded[hook];
    }

    function onViolation(address hook, address reporter) external {
        require(registry == address(0) || msg.sender == registry, "MockBondVault: not registry");
        require(!revertOnViolation, "MockBondVault: forced revert");
        violationCalls++;
        lastHook = hook;
        lastReporter = reporter;
        bonded[hook] = false;
    }
}
