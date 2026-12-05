// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";

/// @title ScopeFreeRegistryStub (test utility)
/// @notice Implements only what `AssayRouter` calls (`guardView`, `recordViolation`) and accepts any hook address,
///         including permissions `AssayRegistry.register` rejects (D-023). It exists to keep evidence of how the
///         router measures custom-curve hooks (and why the registry must refuse them) after the registry stopped
///         admitting them. Never a model of the production registry.
contract ScopeFreeRegistryStub {
    mapping(address hook => IAssayRegistry.Hallmark) internal _hallmark;
    mapping(address hook => IAssayRegistry.Status) public statusOf;
    uint256 public violations;
    address public lastReporter;

    function activate(address hook, IAssayRegistry.Hallmark calldata h) external {
        _hallmark[hook] = h;
        statusOf[hook] = IAssayRegistry.Status.Active;
    }

    function guardView(address hook)
        external
        view
        returns (IAssayRegistry.Status status, IAssayRegistry.Hallmark memory hallmark, bool codeMatches, bool bonded)
    {
        return (statusOf[hook], _hallmark[hook], true, true);
    }

    function recordViolation(address hook, address reporter, bytes32) external {
        violations++;
        lastReporter = reporter;
        statusOf[hook] = IAssayRegistry.Status.Suspended;
    }
}
