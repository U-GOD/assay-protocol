// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IBondVault} from "../interfaces/IBondVault.sol";
import {IAssayRegistry} from "../interfaces/IAssayRegistry.sol";

/// @title BondVault
/// @notice Native ETH bonds of Assay hook operators (docs/IMPLEMENTATION_PLAN.md sections 3.5 and 5.3; decisions D-012,
///         D-017). The operator of a hook is the one recorded by AssayRegistry at registration.
///
///         Lifecycle: Empty -> Bonded (bond, total >= MIN_BOND) -> Unbonding (beginUnbond) -> Empty (withdraw after
///         UNBOND_DELAY). A bond counts toward `isBonded` until it becomes withdrawable: starting or cancelling
///         unbonding changes neither guardability nor reportability, so an operator cannot dodge a pending report
///         with them (M2.6 F-03). A violation recorded by the registry freezes the whole bond, bonded or unbonding. After
///         BOUNTY_DELAY anyone can settle it: BOUNTY_BPS of it is credited to the reporter, the rest is burned, and the
///         bond is reset. A frozen bond can never be withdrawn.
///
///         Value leaves the vault only through `withdraw` and `claim`, both pull-based, checks-effects-interactions,
///         and under one reentrancy lock. The violation path moves no value. Burned ETH stays in the vault, counted in
///         `burned`; no function can move it (draft burn mechanism, open question Q-009).
///
///         Accounting (I-9): address(this).balance == totalBonded + totalClaimable + burned, plus any ETH forced in
///         without a call (selfdestruct), which is never accounted and never movable.
contract BondVault is IBondVault {
    uint256 public constant UNBOND_DELAY = 3 days; // >= AssayRegistry.HALLMARK_TIMELOCK (D-012)
    uint256 public constant BOUNTY_DELAY = 1 days;
    uint256 public constant BOUNTY_BPS = 2_000; // 20%

    IAssayRegistry public immutable registry;
    uint256 public immutable MIN_BOND;

    mapping(address hook => Bond) internal _bonds;
    mapping(address account => uint256) public claimable;
    uint256 public burned;
    uint256 public totalBonded;
    uint256 public totalClaimable;

    /// @dev Transient reentrancy lock (EIP-1153).
    bytes32 private constant LOCK_SLOT = keccak256("assay.bondvault.lock");

    modifier nonReentrant() {
        bytes32 slot = LOCK_SLOT;
        uint256 locked;
        assembly ("memory-safe") {
            locked := tload(slot)
        }
        if (locked != 0) revert Reentrancy();
        assembly ("memory-safe") {
            tstore(slot, 1)
        }
        _;
        assembly ("memory-safe") {
            tstore(slot, 0)
        }
    }

    modifier onlyOperator(address hook) {
        if (msg.sender != registry.operatorOf(hook) || msg.sender == address(0)) revert NotOperator();
        _;
    }

    constructor(IAssayRegistry registry_, uint256 minBond) {
        if (address(registry_) == address(0)) revert InvalidAddress();
        if (minBond == 0 || minBond > type(uint128).max) revert InvalidMinBond();
        registry = registry_;
        MIN_BOND = minBond;
    }

    // ------------------------------------------------------------------
    // Operator
    // ------------------------------------------------------------------

    /// @inheritdoc IBondVault
    /// @dev A top-up while unbonding keeps the bond unbonding (it cancels nothing).
    function bond(address hook) external payable nonReentrant onlyOperator(hook) {
        if (msg.value == 0) revert ZeroAmount();
        Bond storage b = _bonds[hook];
        if (b.frozenAt != 0) revert BondFrozen();
        uint256 total = uint256(b.amount) + msg.value;
        if (total < MIN_BOND) revert BelowMinBond(total, MIN_BOND);
        // total is at most the vault's ETH balance, far below 2^128.
        // forge-lint: disable-next-line(unsafe-typecast)
        b.amount = uint128(total);
        totalBonded += msg.value;
        emit Bonded(hook, msg.sender, msg.value, total);
    }

    /// @inheritdoc IBondVault
    function beginUnbond(address hook) external onlyOperator(hook) {
        Bond storage b = _bonds[hook];
        if (b.frozenAt != 0) revert BondFrozen();
        if (b.amount == 0) revert NothingToWithdraw();
        if (b.unbondingAt != 0) revert AlreadyUnbonding();
        b.unbondingAt = uint64(block.timestamp);
        emit UnbondStarted(hook, uint64(block.timestamp));
    }

    /// @inheritdoc IBondVault
    function cancelUnbond(address hook) external onlyOperator(hook) {
        Bond storage b = _bonds[hook];
        if (b.frozenAt != 0) revert BondFrozen();
        if (b.unbondingAt == 0) revert NotUnbonding();
        b.unbondingAt = 0;
        emit UnbondCancelled(hook);
    }

    /// @inheritdoc IBondVault
    function withdraw(address hook) external nonReentrant onlyOperator(hook) {
        Bond storage b = _bonds[hook];
        if (b.frozenAt != 0) revert BondFrozen();
        if (b.unbondingAt == 0) revert NotUnbonding();
        uint64 availableAt = b.unbondingAt + uint64(UNBOND_DELAY);
        if (block.timestamp < availableAt) revert UnbondTooEarly(availableAt);
        uint256 amount = b.amount;
        delete _bonds[hook];
        totalBonded -= amount;
        emit Withdrawn(hook, msg.sender, amount);
        _send(msg.sender, amount);
    }

    // ------------------------------------------------------------------
    // Violation path
    // ------------------------------------------------------------------

    /// @inheritdoc IBondVault
    /// @dev Registry only (I-6). Never reverts for the caller it accepts: a revert here would make the registry fail
    ///      to record the violation. A bond that is empty or already frozen is left unchanged; neither can be reached
    ///      through the registry, because recording requires an Active hook, activation requires `isBonded`, and the
    ///      router checks `isBonded` before every swap.
    function onViolation(address hook, address reporter) external {
        if (msg.sender != address(registry)) revert NotRegistry();
        Bond storage b = _bonds[hook];
        if (b.frozenAt != 0 || b.amount == 0) return;
        b.frozenAt = uint64(block.timestamp);
        b.reporter = reporter;
        emit Frozen(hook, reporter, b.amount);
    }

    /// @inheritdoc IBondVault
    /// @dev Moves no value: the bounty is credited for `claim`, the remainder is counted as burned.
    function settle(address hook) external {
        Bond storage b = _bonds[hook];
        if (b.frozenAt == 0) revert NotFrozen();
        uint64 availableAt = b.frozenAt + uint64(BOUNTY_DELAY);
        if (block.timestamp < availableAt) revert SettleTooEarly(availableAt);
        uint256 amount = b.amount;
        address reporter = b.reporter;
        uint256 bounty = amount * BOUNTY_BPS / 10_000;
        if (reporter == address(0)) bounty = 0; // no one to pay: everything is burned
        uint256 burnt = amount - bounty;
        delete _bonds[hook];
        totalBonded -= amount;
        totalClaimable += bounty;
        claimable[reporter] += bounty;
        burned += burnt;
        emit Settled(hook, reporter, bounty, burnt);
    }

    /// @inheritdoc IBondVault
    function claim() external nonReentrant {
        _claim(msg.sender);
    }

    /// @inheritdoc IBondVault
    function claimTo(address to) external nonReentrant {
        if (to == address(0)) revert InvalidAddress();
        _claim(to);
    }

    function _claim(address to) private {
        uint256 amount = claimable[msg.sender];
        if (amount == 0) revert NothingToClaim();
        claimable[msg.sender] = 0;
        totalClaimable -= amount;
        emit Claimed(msg.sender, to, amount);
        _send(to, amount);
    }

    // ------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------

    /// @inheritdoc IBondVault
    function isBonded(address hook) external view returns (bool) {
        Bond storage b = _bonds[hook];
        if (b.amount < MIN_BOND || b.frozenAt != 0) return false;
        // Withdrawable exactly when `withdraw` would succeed (same boundary).
        return b.unbondingAt == 0 || block.timestamp < uint256(b.unbondingAt) + UNBOND_DELAY;
    }

    /// @inheritdoc IBondVault
    function bondOf(address hook) external view returns (Bond memory) {
        return _bonds[hook];
    }

    function _send(address to, uint256 amount) private {
        (bool ok,) = to.call{value: amount}("");
        if (!ok) revert TransferFailed();
    }
}
