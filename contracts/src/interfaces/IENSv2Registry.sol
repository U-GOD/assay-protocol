// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title IENSv2Registry
/// @notice The subset of the ENSv2 registry interface that the live Sepolia Universal Resolver and UniversalHelper
///         use to walk names: verified on a fork in G3 (docs/feasibility/G3-ensv2.md). ENS sources are not imported
///         (decision D-006); this local interface is the compatibility contract.
interface IENSv2Registry {
    /// @return the registry responsible for names below `label`, or zero.
    function getSubregistry(string calldata label) external view returns (address);

    /// @return the resolver for `label`, or zero.
    function getResolver(string calldata label) external view returns (address);

    /// @return parent the parent registry, and label this registry's label in it.
    function getParent() external view returns (address parent, string memory label);
}
