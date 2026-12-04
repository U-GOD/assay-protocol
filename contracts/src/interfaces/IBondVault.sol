// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title IBondVault
/// @notice Bond custody for Assay hook operators (docs/IMPLEMENTATION_PLAN.md section 5.3, decision D-017).
///         Bonds are native ETH. Every outgoing transfer is a pull (`withdraw`, `claim`).
interface IBondVault {
    struct Bond {
        uint128 amount;
        uint64 unbondingAt; // 0 if not unbonding
        uint64 frozenAt; // 0 if not frozen
        address reporter; // set when frozen
    }

    error InvalidAddress();
    error InvalidMinBond();
    error NotOperator();
    error NotRegistry();
    error ZeroAmount();
    error BelowMinBond(uint256 total, uint256 minBond);
    error BondFrozen();
    error NotFrozen();
    error AlreadyUnbonding();
    error NotUnbonding();
    error UnbondTooEarly(uint64 availableAt);
    error SettleTooEarly(uint64 availableAt);
    error NothingToWithdraw();
    error NothingToClaim();
    error TransferFailed();
    error Reentrancy();

    event Bonded(address indexed hook, address indexed operator, uint256 amount, uint256 total);
    event UnbondStarted(address indexed hook, uint64 at);
    event UnbondCancelled(address indexed hook);
    event Withdrawn(address indexed hook, address indexed operator, uint256 amount);
    event Frozen(address indexed hook, address indexed reporter, uint256 amount);
    event Settled(address indexed hook, address indexed reporter, uint256 bounty, uint256 burned);
    event Claimed(address indexed account, address indexed to, uint256 amount);

    /// @notice Deposit or top up the bond of `hook`. Operator only.
    function bond(address hook) external payable;

    /// @notice Start the unbonding delay. The bond keeps counting toward `isBonded`, and can still be frozen, until
    ///         the delay has passed and it becomes withdrawable (M2.6 F-03).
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

    /// @notice Pull the caller's credited bounties to `to` (for reporters that cannot receive ETH themselves).
    function claimTo(address to) external;

    /// @return true when the bond is at least the minimum, not frozen, and not yet withdrawable (not unbonding, or
    ///         unbonding with the delay still running).
    function isBonded(address hook) external view returns (bool);

    /// @notice The bond record of `hook`.
    function bondOf(address hook) external view returns (Bond memory);

    /// @notice Bounties credited to `account` and not yet claimed.
    function claimable(address account) external view returns (uint256);

    /// @notice Total amount burned. Burned ETH stays locked in the vault: no function can move it (draft, Q-009).
    function burned() external view returns (uint256);

    /// @notice Sum of all bonds (bonded, unbonding and frozen).
    function totalBonded() external view returns (uint256);

    /// @notice Sum of all unclaimed bounties.
    function totalClaimable() external view returns (uint256);
}
