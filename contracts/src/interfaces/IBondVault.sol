// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title IBondVault
/// @notice Bond custody for Assay hook operators (docs/IMPLEMENTATION_PLAN.md section 5.3, decision D-017).
///         Bonds are native ETH. Every outgoing transfer is a pull (`withdraw`, `claim`).
interface IBondVault {
    event Bonded(address indexed hook, address indexed operator, uint256 amount, uint256 total);
    event UnbondStarted(address indexed hook, uint64 at);
    event UnbondCancelled(address indexed hook);
    event Withdrawn(address indexed hook, address indexed operator, uint256 amount);
    event Frozen(address indexed hook, address indexed reporter, uint256 amount);
    event Settled(address indexed hook, address indexed reporter, uint256 bounty, uint256 burned);
    event Claimed(address indexed account, uint256 amount);

    /// @notice Deposit or top up the bond of `hook`. Operator only.
    function bond(address hook) external payable;

    /// @notice Start the unbonding delay. While unbonding, the hook is not bonded.
    function beginUnbond(address hook) external;

    /// @notice Cancel unbonding.
    function cancelUnbond(address hook) external;

    /// @notice Withdraw the whole bond after the unbonding delay.
    function withdraw(address hook) external;

    /// @notice Freeze the bond of `hook` after a violation. AssayRegistry only.
    function onViolation(address hook, address reporter) external;

    /// @notice After the bounty delay, credit the reporter's bounty and burn the remainder. Anyone may call.
    function settle(address hook) external;

    /// @notice Pull the caller's credited bounties.
    function claim() external;

    /// @return true when the bond is at least the minimum, not unbonding and not frozen.
    function isBonded(address hook) external view returns (bool);
}
