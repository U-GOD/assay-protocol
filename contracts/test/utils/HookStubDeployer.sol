// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";

/// @title HookStubDeployer (test utility)
/// @notice Places hook stand-ins at addresses whose Uniswap v4 permission bits (the low 14 address bits) are chosen
///         explicitly. A contract created with `new` gets arbitrary low bits, which `AssayRegistry.register` reads as
///         permissions and may reject (D-023). Tests that are not about permissions use `SUPPORTED_STUB_FLAGS`.
abstract contract HookStubDeployer is Test {
    /// @notice A supported permission set: afterSwap with a return delta, as used by fee-adjustment hooks.
    uint160 internal constant SUPPORTED_STUB_FLAGS = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    /// @notice A deterministic address with exactly `flags` in its low 14 bits.
    function _stubAddress(uint160 flags, uint256 salt) internal pure returns (address) {
        uint160 base = uint160(uint256(keccak256(abi.encode("assay.hook-stub", salt))));
        return address((base & ~Hooks.ALL_HOOK_MASK) | (flags & Hooks.ALL_HOOK_MASK));
    }

    /// @notice Deploys `artifact` (constructor arguments `args`) at `_stubAddress(flags, salt)`.
    function _deployStub(string memory artifact, bytes memory args, uint160 flags, uint256 salt)
        internal
        returns (address a)
    {
        a = _stubAddress(flags, salt);
        deployCodeTo(artifact, args, a);
    }

    /// @notice An `OwnableHookStub` owned by `owner_`, at a supported address.
    function _ownableStub(address owner_, uint256 salt) internal returns (address) {
        return _deployStub("NamerStubs.sol:OwnableHookStub", abi.encode(owner_), SUPPORTED_STUB_FLAGS, salt);
    }
}
