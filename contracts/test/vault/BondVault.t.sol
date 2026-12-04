// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IBondVault} from "../../src/interfaces/IBondVault.sol";
import {OwnableHookStub} from "../utils/NamerStubs.sol";

/// @notice An operator contract that re-enters the vault when it receives ETH.
contract ReentrantOperator {
    enum Mode {
        None,
        Withdraw,
        Claim,
        Bond,
        RejectAll
    }

    BondVault public vault;
    address public hook;
    Mode public mode;
    bool public swallow; // record the re-entered call's error instead of propagating it
    bool public reentered;
    bytes public reentryError;

    function setUp(BondVault vault_, address hook_) external {
        vault = vault_;
        hook = hook_;
    }

    function setMode(Mode m) external {
        mode = m;
    }

    function setSwallow(bool s) external {
        swallow = s;
    }

    function register(AssayRegistry registry, string calldata label) external {
        registry.register(label, hook, IAssayRegistry.Hallmark(3000, 0, 0, 0), address(0));
    }

    function bond() external payable {
        vault.bond{value: msg.value}(hook);
    }

    function beginUnbond() external {
        vault.beginUnbond(hook);
    }

    function withdraw() external {
        vault.withdraw(hook);
    }

    function claim() external {
        vault.claim();
    }

    receive() external payable {
        if (mode == Mode.RejectAll) revert("rejected");
        if (mode == Mode.None) return;
        reentered = true;
        bytes memory data;
        if (mode == Mode.Withdraw) data = abi.encodeCall(BondVault.withdraw, (hook));
        else if (mode == Mode.Claim) data = abi.encodeCall(BondVault.claim, ());
        else data = abi.encodeCall(BondVault.bond, (hook));
        (bool ok, bytes memory ret) = address(vault).call{value: mode == Mode.Bond ? msg.value : 0}(data);
        if (!ok && swallow) {
            reentryError = ret;
            return;
        }
        if (!ok) {
            assembly ("memory-safe") {
                revert(add(ret, 32), mload(ret))
            }
        }
    }
}

/// @title BondVault unit and adversarial tests (milestone M2.2; invariants I-6, I-10)
/// @dev Times are computed from the constant T0, never read back from block.timestamp after vm.warp (via_ir rule in
///      docs/STATUS.md).
contract BondVaultTest is Test {
    uint256 internal constant T0 = 1_800_000_000;
    uint256 internal constant MIN_BOND = 0.05 ether;

    AssayRegistry internal registry;
    BondVault internal vault;
    address internal router = makeAddr("router");
    address internal operator = makeAddr("operator");
    address internal reporter = makeAddr("reporter");
    address internal stranger = makeAddr("stranger");
    address internal hook;

    function setUp() public {
        vm.warp(T0);
        registry = new AssayRegistry(makeAddr("ethRegistry"));
        vault = new BondVault(registry, MIN_BOND);
        registry.initialize("assay", makeAddr("resolver"), router, address(vault));
        hook = address(new OwnableHookStub(operator));
        vm.prank(operator);
        registry.register("hook", hook, IAssayRegistry.Hallmark(3000, 0, 0, 0), address(0));
        vm.deal(operator, 100 ether);
        vm.deal(stranger, 100 ether);
    }

    function _bond(uint256 amount) internal {
        vm.prank(operator);
        vault.bond{value: amount}(hook);
    }

    function _activateAndViolate() internal {
        vm.prank(operator);
        registry.activate(hook);
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("evidence"));
    }

    function _accounted() internal view returns (uint256) {
        return vault.totalBonded() + vault.totalClaimable() + vault.burned();
    }

    // ------------------------------------------------------------------
    // Construction
    // ------------------------------------------------------------------

    function test_constructor() public view {
        assertEq(address(vault.registry()), address(registry));
        assertEq(vault.MIN_BOND(), MIN_BOND);
        assertEq(vault.UNBOND_DELAY(), 3 days);
        assertGe(vault.UNBOND_DELAY(), registry.HALLMARK_TIMELOCK());
        assertEq(vault.BOUNTY_DELAY(), 1 days);
        assertEq(vault.BOUNTY_BPS(), 2_000);
    }

    function test_constructor_rejectsBadArguments() public {
        vm.expectRevert(IBondVault.InvalidAddress.selector);
        new BondVault(IAssayRegistry(address(0)), MIN_BOND);
        vm.expectRevert(IBondVault.InvalidMinBond.selector);
        new BondVault(registry, 0);
        vm.expectRevert(IBondVault.InvalidMinBond.selector);
        new BondVault(registry, uint256(type(uint128).max) + 1);
    }

    function test_noReceive_plainTransferReverts() public {
        vm.prank(stranger);
        (bool ok,) = address(vault).call{value: 1 ether}("");
        assertFalse(ok);
    }

    // ------------------------------------------------------------------
    // Bonding
    // ------------------------------------------------------------------

    function test_bond_andTopUp() public {
        vm.expectEmit(address(vault));
        emit IBondVault.Bonded(hook, operator, MIN_BOND, MIN_BOND);
        _bond(MIN_BOND);
        assertTrue(vault.isBonded(hook));
        _bond(1 ether);
        assertEq(vault.bondOf(hook).amount, MIN_BOND + 1 ether);
        assertEq(vault.totalBonded(), MIN_BOND + 1 ether);
        assertEq(address(vault).balance, _accounted());
    }

    function test_bond_onlyOperator() public {
        vm.prank(stranger);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.bond{value: 1 ether}(hook);
    }

    function test_bond_unregisteredHook() public {
        // operatorOf is the zero address for an unregistered hook; no caller can match it.
        vm.prank(operator);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.bond{value: 1 ether}(makeAddr("unregistered"));
    }

    function test_bond_zeroAmount() public {
        vm.prank(operator);
        vm.expectRevert(IBondVault.ZeroAmount.selector);
        vault.bond{value: 0}(hook);
    }

    function test_bond_belowMinimum() public {
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IBondVault.BelowMinBond.selector, MIN_BOND - 1, MIN_BOND));
        vault.bond{value: MIN_BOND - 1}(hook);
    }

    function test_isBonded_conditions() public {
        assertFalse(vault.isBonded(hook));
        _bond(MIN_BOND);
        assertTrue(vault.isBonded(hook));
        vm.prank(operator);
        vault.beginUnbond(hook);
        // M2.6 F-03: an unbonding bond counts until it becomes withdrawable.
        assertTrue(vault.isBonded(hook), "unbonding counts while the delay runs");
        vm.warp(T0 + 3 days - 1);
        assertTrue(vault.isBonded(hook), "one second before withdrawable");
        vm.warp(T0 + 3 days);
        assertFalse(vault.isBonded(hook), "withdrawable is not bonded");
        vm.prank(operator);
        vault.cancelUnbond(hook);
        assertTrue(vault.isBonded(hook));
        _activateAndViolate();
        assertFalse(vault.isBonded(hook), "frozen is not bonded");
    }

    function test_topUpWhileUnbonding_staysUnbonding() public {
        _bond(MIN_BOND);
        vm.prank(operator);
        vault.beginUnbond(hook);
        _bond(1 ether);
        assertEq(vault.bondOf(hook).unbondingAt, T0, "a top-up does not restart or cancel unbonding");
        assertTrue(vault.isBonded(hook));
        vm.warp(T0 + 3 days);
        assertFalse(vault.isBonded(hook));
    }

    // ------------------------------------------------------------------
    // Unbonding and withdrawal
    // ------------------------------------------------------------------

    function test_unbondAndWithdraw_afterDelay() public {
        _bond(2 ether);
        vm.prank(operator);
        vault.beginUnbond(hook);

        vm.warp(T0 + 3 days - 1);
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IBondVault.UnbondTooEarly.selector, uint64(T0 + 3 days)));
        vault.withdraw(hook);

        vm.warp(T0 + 3 days);
        uint256 before = operator.balance;
        vm.expectEmit(address(vault));
        emit IBondVault.Withdrawn(hook, operator, 2 ether);
        vm.prank(operator);
        vault.withdraw(hook);
        assertEq(operator.balance - before, 2 ether);
        assertEq(vault.bondOf(hook).amount, 0);
        assertEq(vault.totalBonded(), 0);
        assertEq(address(vault).balance, 0);
    }

    function test_withdraw_requiresUnbonding() public {
        _bond(MIN_BOND);
        vm.warp(T0 + 30 days);
        vm.prank(operator);
        vm.expectRevert(IBondVault.NotUnbonding.selector);
        vault.withdraw(hook);
    }

    function test_unbondFunctions_onlyOperator() public {
        _bond(MIN_BOND);
        vm.startPrank(stranger);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.beginUnbond(hook);
        vm.stopPrank();
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 3 days);
        vm.startPrank(stranger);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.cancelUnbond(hook);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.withdraw(hook);
        vm.stopPrank();
    }

    function test_beginUnbond_twiceAndEmpty() public {
        vm.prank(operator);
        vm.expectRevert(IBondVault.NothingToWithdraw.selector);
        vault.beginUnbond(hook);
        _bond(MIN_BOND);
        vm.startPrank(operator);
        vault.beginUnbond(hook);
        vm.expectRevert(IBondVault.AlreadyUnbonding.selector);
        vault.beginUnbond(hook);
        vault.cancelUnbond(hook);
        vm.expectRevert(IBondVault.NotUnbonding.selector);
        vault.cancelUnbond(hook);
        vm.stopPrank();
    }

    function test_cancelUnbond_restartsTheDelay() public {
        _bond(MIN_BOND);
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 2 days);
        vm.prank(operator);
        vault.cancelUnbond(hook);
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 3 days);
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IBondVault.UnbondTooEarly.selector, uint64(T0 + 5 days)));
        vault.withdraw(hook);
    }

    // ------------------------------------------------------------------
    // Violation, freezing and settlement (I-6, I-10)
    // ------------------------------------------------------------------

    function test_onViolation_onlyRegistry() public {
        _bond(MIN_BOND);
        vm.prank(router);
        vm.expectRevert(IBondVault.NotRegistry.selector);
        vault.onViolation(hook, reporter);
        vm.prank(operator);
        vm.expectRevert(IBondVault.NotRegistry.selector);
        vault.onViolation(hook, reporter);
    }

    function test_violation_freezesWholeBond() public {
        _bond(1 ether);
        vm.prank(operator);
        registry.activate(hook);
        vm.expectEmit(address(vault));
        emit IBondVault.Frozen(hook, reporter, 1 ether);
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("evidence"));
        IBondVault.Bond memory b = vault.bondOf(hook);
        assertEq(b.amount, 1 ether);
        assertEq(b.frozenAt, T0);
        assertEq(b.reporter, reporter);
        assertEq(uint8(registry.statusOf(hook)), uint8(IAssayRegistry.Status.Suspended));
    }

    function test_frozen_blocksEveryOperatorAction() public {
        _bond(1 ether);
        _activateAndViolate();
        vm.warp(T0 + 365 days);
        vm.startPrank(operator);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.bond{value: 1 ether}(hook);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.beginUnbond(hook);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.cancelUnbond(hook);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.withdraw(hook);
        vm.stopPrank();
    }

    function test_frozenWhileUnbonding_cannotBeWithdrawn() public {
        _bond(1 ether);
        vm.prank(operator);
        registry.activate(hook);
        // Unbonding stops the hook being guardable, so no swap can be measured; the registry path is exercised
        // directly here to show the vault freezes an unbonding bond and keeps it frozen.
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("e"));
        assertEq(vault.bondOf(hook).frozenAt, T0);
        vm.warp(T0 + 3 days);
        vm.prank(operator);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.withdraw(hook);
    }

    function test_onViolation_alreadyFrozenOrEmpty_isNoOp() public {
        vm.prank(address(registry));
        vault.onViolation(hook, reporter); // empty: unchanged, no revert
        assertEq(vault.bondOf(hook).frozenAt, 0);

        _bond(1 ether);
        vm.prank(address(registry));
        vault.onViolation(hook, reporter);
        vm.warp(T0 + 10);
        vm.prank(address(registry));
        vault.onViolation(hook, stranger); // first freeze and reporter kept
        assertEq(vault.bondOf(hook).frozenAt, T0);
        assertEq(vault.bondOf(hook).reporter, reporter);
    }

    function test_settle_splitsBountyAndBurn() public {
        _bond(1 ether);
        _activateAndViolate();

        vm.warp(T0 + 1 days - 1);
        vm.expectRevert(abi.encodeWithSelector(IBondVault.SettleTooEarly.selector, uint64(T0 + 1 days)));
        vault.settle(hook);

        vm.warp(T0 + 1 days);
        vm.expectEmit(address(vault));
        emit IBondVault.Settled(hook, reporter, 0.2 ether, 0.8 ether);
        vm.prank(stranger); // anyone can settle
        vault.settle(hook);

        assertEq(vault.claimable(reporter), 0.2 ether);
        assertEq(vault.burned(), 0.8 ether);
        assertEq(vault.totalBonded(), 0);
        assertEq(vault.bondOf(hook).amount, 0);
        assertEq(vault.bondOf(hook).frozenAt, 0);
        assertEq(address(vault).balance, 1 ether, "burned ETH stays locked in the vault");
        assertEq(address(vault).balance, _accounted());

        vm.expectRevert(IBondVault.NotFrozen.selector);
        vault.settle(hook);
    }

    function test_settle_roundsBountyDown() public {
        _bond(MIN_BOND + 3); // 0.05 ether + 3 wei
        _activateAndViolate();
        vm.warp(T0 + 1 days);
        vault.settle(hook);
        uint256 amount = MIN_BOND + 3;
        assertEq(vault.claimable(reporter), amount * 2_000 / 10_000);
        assertEq(vault.burned(), amount - amount * 2_000 / 10_000);
    }

    function test_settle_zeroReporter_burnsEverything() public {
        _bond(1 ether);
        vm.prank(address(registry));
        vault.onViolation(hook, address(0));
        vm.warp(T0 + 1 days);
        vault.settle(hook);
        assertEq(vault.claimable(address(0)), 0);
        assertEq(vault.burned(), 1 ether);
    }

    function test_claim() public {
        _bond(1 ether);
        _activateAndViolate();
        vm.warp(T0 + 1 days);
        vault.settle(hook);

        uint256 before = reporter.balance;
        vm.expectEmit(address(vault));
        emit IBondVault.Claimed(reporter, reporter, 0.2 ether);
        vm.prank(reporter);
        vault.claim();
        assertEq(reporter.balance - before, 0.2 ether);
        assertEq(vault.totalClaimable(), 0);

        vm.prank(reporter);
        vm.expectRevert(IBondVault.NothingToClaim.selector);
        vault.claim();
    }

    function test_afterSettle_operatorCanRebondAndReactivate() public {
        _bond(1 ether);
        _activateAndViolate();
        vm.warp(T0 + 2 days);
        vault.settle(hook);
        _bond(MIN_BOND);
        vm.prank(operator);
        registry.reinstate(hook);
        vm.prank(operator);
        registry.activate(hook);
        assertEq(uint8(registry.statusOf(hook)), uint8(IAssayRegistry.Status.Active));
    }

    function test_selfReporting_recoversAtMostTheBounty() public {
        // D-012: an operator reporting its own hook gets back at most BOUNTY_BPS of the bond.
        _bond(1 ether);
        vm.prank(operator);
        registry.activate(hook);
        vm.prank(router);
        registry.recordViolation(hook, operator, bytes32("self"));
        vm.warp(T0 + 1 days);
        vault.settle(hook);
        uint256 before = operator.balance;
        vm.prank(operator);
        vault.claim();
        assertEq(operator.balance - before, 0.2 ether);
        assertEq(vault.burned(), 0.8 ether);
    }

    // ------------------------------------------------------------------
    // Reentrancy and failing receivers
    // ------------------------------------------------------------------

    function _contractOperator(string memory label) internal returns (ReentrantOperator op, address h) {
        op = new ReentrantOperator();
        h = address(new OwnableHookStub(address(op)));
        op.setUp(vault, h);
        op.register(registry, label);
        vm.deal(address(op), 10 ether);
    }

    function test_reentrancy_withdraw() public {
        (ReentrantOperator op,) = _contractOperator("reentrant");
        op.bond{value: 1 ether}();
        op.beginUnbond();
        vm.warp(T0 + 3 days);
        op.setMode(ReentrantOperator.Mode.Withdraw);
        // The re-entered withdraw fails on the lock; the receiver propagates it, so the outer transfer fails and
        // the whole withdrawal reverts with nothing moved.
        vm.expectRevert(IBondVault.TransferFailed.selector);
        op.withdraw();
        assertEq(vault.bondOf(op.hook()).amount, 1 ether);
        assertEq(address(vault).balance, 1 ether);

        op.setMode(ReentrantOperator.Mode.None);
        op.withdraw();
        assertEq(address(vault).balance, 0);
    }

    function test_reentrancy_withdrawIntoBond() public {
        (ReentrantOperator op,) = _contractOperator("reentrant");
        op.bond{value: 1 ether}();
        op.beginUnbond();
        vm.warp(T0 + 3 days);
        op.setMode(ReentrantOperator.Mode.Bond);
        vm.expectRevert(IBondVault.TransferFailed.selector);
        op.withdraw();
        assertEq(vault.bondOf(op.hook()).amount, 1 ether);
    }

    function test_reentrancy_innerCallFailsOnTheLock() public {
        // The operator swallows the failure of its re-entered call: the outer withdrawal completes once, and the
        // recorded error of the inner call is the reentrancy lock.
        (ReentrantOperator op,) = _contractOperator("reentrant");
        op.bond{value: 1 ether}();
        op.beginUnbond();
        vm.warp(T0 + 3 days);
        op.setMode(ReentrantOperator.Mode.Withdraw);
        op.setSwallow(true);
        uint256 before = address(op).balance;
        op.withdraw();
        assertTrue(op.reentered());
        assertEq(op.reentryError(), abi.encodeWithSelector(IBondVault.Reentrancy.selector));
        assertEq(address(op).balance - before, 1 ether, "paid exactly once");
        assertEq(address(vault).balance, 0);
    }

    function test_reentrancy_claim() public {
        (ReentrantOperator op, address h) = _contractOperator("reentrant");
        op.bond{value: 1 ether}();
        vm.prank(address(op));
        registry.activate(h);
        vm.prank(router);
        registry.recordViolation(h, address(op), bytes32("e"));
        vm.warp(T0 + 1 days);
        vault.settle(h);

        op.setMode(ReentrantOperator.Mode.Claim);
        vm.expectRevert(IBondVault.TransferFailed.selector);
        op.claim();
        assertEq(vault.claimable(address(op)), 0.2 ether);

        op.setMode(ReentrantOperator.Mode.None);
        op.claim();
        assertEq(vault.claimable(address(op)), 0);
        assertEq(address(vault).balance, 0.8 ether);
    }

    function test_rejectingReceiver_keepsFunds() public {
        (ReentrantOperator op,) = _contractOperator("rejecting");
        op.bond{value: 1 ether}();
        op.beginUnbond();
        vm.warp(T0 + 3 days);
        op.setMode(ReentrantOperator.Mode.RejectAll);
        vm.expectRevert(IBondVault.TransferFailed.selector);
        op.withdraw();
        assertEq(vault.bondOf(op.hook()).amount, 1 ether);
        assertEq(vault.totalBonded(), 1 ether);
    }

    // ------------------------------------------------------------------
    // M2.6 F-03: unbonding cannot be used to dodge a report
    // ------------------------------------------------------------------

    function _violate() internal {
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("e"));
    }

    function _activeAndBonded(uint256 amount) internal {
        _bond(amount);
        vm.prank(operator);
        registry.activate(hook);
    }

    function test_F03_beginUnbond_thenViolation_freezes() public {
        _activeAndBonded(1 ether);
        vm.prank(operator);
        vault.beginUnbond(hook);
        assertTrue(vault.isBonded(hook), "still guardable");
        _violate();
        assertEq(vault.bondOf(hook).frozenAt, T0);
        vm.warp(T0 + 3 days);
        vm.prank(operator);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.withdraw(hook);
    }

    function test_F03_beginCancel_thenViolation_freezes() public {
        _activeAndBonded(1 ether);
        vm.startPrank(operator);
        vault.beginUnbond(hook);
        vault.cancelUnbond(hook);
        vm.stopPrank();
        _violate();
        assertEq(vault.bondOf(hook).frozenAt, T0);
        assertEq(vault.bondOf(hook).amount, 1 ether);
    }

    function test_F03_beginUnbond_thenWithdraw_afterDelay() public {
        _activeAndBonded(1 ether);
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 3 days);
        uint256 before = operator.balance;
        vm.prank(operator);
        vault.withdraw(hook);
        assertEq(operator.balance - before, 1 ether);
        assertFalse(vault.isBonded(hook));
    }

    /// A violation in each unbonding state: reportable (frozen) at every instant before the bond is withdrawable.
    function test_F03_violationInEveryUnbondingState() public {
        uint256[4] memory offsets = [uint256(0), 1 days, 3 days - 1, 3 days];
        for (uint256 i; i < offsets.length; i++) {
            uint256 snap = vm.snapshotState();
            _activeAndBonded(1 ether);
            vm.prank(operator);
            vault.beginUnbond(hook);
            vm.warp(T0 + offsets[i]);
            (,,, bool bonded) = registry.guardView(hook);
            if (offsets[i] < 3 days) {
                assertTrue(bonded, "guardable while the delay runs");
                _violate();
                assertEq(vault.bondOf(hook).frozenAt, T0 + offsets[i], "frozen");
            } else {
                // Withdrawable: no longer guardable, so the router refuses the swap before measuring anything.
                assertFalse(bonded, "not guardable once withdrawable");
            }
            vm.revertToState(snap);
        }
    }

    function test_F03_violationAfterWithdrawal_isNoOp() public {
        _activeAndBonded(1 ether);
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 3 days);
        vm.prank(operator);
        vault.withdraw(hook);
        vm.prank(address(registry));
        vault.onViolation(hook, reporter); // empty bond: unchanged
        assertEq(vault.bondOf(hook).frozenAt, 0);
    }

    function test_F03_legitimateCancelThenWithdrawRestartsDelay() public {
        _activeAndBonded(1 ether);
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 1 days);
        vm.prank(operator);
        vault.cancelUnbond(hook);
        assertTrue(vault.isBonded(hook));
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 4 days - 1);
        assertTrue(vault.isBonded(hook));
        vm.warp(T0 + 4 days);
        vm.prank(operator);
        vault.withdraw(hook);
        assertEq(vault.bondOf(hook).amount, 0);
    }

    // ------------------------------------------------------------------
    // M2.6 F-05: claimTo
    // ------------------------------------------------------------------

    function _settledBountyFor(address rep) internal {
        _activeAndBonded(1 ether);
        vm.prank(router);
        registry.recordViolation(hook, rep, bytes32("e"));
        vm.warp(T0 + 1 days);
        vault.settle(hook);
    }

    function test_F05_claimTo_paysRecipientOnce() public {
        _settledBountyFor(reporter);
        address payee = makeAddr("payee");
        vm.expectEmit(address(vault));
        emit IBondVault.Claimed(reporter, payee, 0.2 ether);
        vm.prank(reporter);
        vault.claimTo(payee);
        assertEq(payee.balance, 0.2 ether);
        vm.prank(reporter);
        vm.expectRevert(IBondVault.NothingToClaim.selector);
        vault.claimTo(payee);
        vm.prank(reporter);
        vm.expectRevert(IBondVault.NothingToClaim.selector);
        vault.claim();
        assertEq(address(vault).balance, _accounted());
    }

    function test_F05_claimTo_zeroAddressRejected() public {
        _settledBountyFor(reporter);
        vm.prank(reporter);
        vm.expectRevert(IBondVault.InvalidAddress.selector);
        vault.claimTo(address(0));
    }

    function test_F05_onlyTheReporterCanClaim() public {
        _settledBountyFor(reporter);
        vm.prank(stranger);
        vm.expectRevert(IBondVault.NothingToClaim.selector);
        vault.claimTo(stranger);
        assertEq(vault.claimable(reporter), 0.2 ether);
    }

    function test_F05_contractReporterThatRejectsEth_claimsTo() public {
        (ReentrantOperator op,) = _contractOperator("rep");
        op.setMode(ReentrantOperator.Mode.RejectAll);
        _settledBountyFor(address(op));
        vm.prank(address(op));
        vm.expectRevert(IBondVault.TransferFailed.selector);
        vault.claim();
        address payee = makeAddr("payee");
        vm.prank(address(op));
        vault.claimTo(payee);
        assertEq(payee.balance, 0.2 ether);
    }

    function test_F05_claimTo_reentrancyBlocked() public {
        // The recipient re-enters claim when paid; the lock refuses it and the recipient swallows the failure.
        (ReentrantOperator op,) = _contractOperator("rep");
        _settledBountyFor(reporter);
        op.setMode(ReentrantOperator.Mode.Claim);
        op.setSwallow(true);
        vm.prank(reporter);
        vault.claimTo(address(op));
        assertTrue(op.reentered());
        assertEq(op.reentryError(), abi.encodeWithSelector(IBondVault.Reentrancy.selector));
        assertEq(address(op).balance - 10 ether, 0.2 ether, "paid once");
    }
}
