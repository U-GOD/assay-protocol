// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IBondVault} from "../../src/interfaces/IBondVault.sol";
import {HookStubDeployer} from "../utils/HookStubDeployer.sol";
import {OwnableHookStub} from "../utils/NamerStubs.sol";

/// @notice Drives BondVault through random sequences of operator, registry, settlement and claim actions, and keeps
///         ghost totals of every value movement. It is the operator of every hook.
contract BondVaultHandler is Test {
    uint256 internal constant T0 = 1_800_000_000;

    BondVault public vault;
    address public registry;
    address[] public hooks;
    address[] public reporters;
    uint256 public time = T0; // tracked here: block.timestamp is not read back after vm.warp (via_ir rule)

    uint256 public ghostDeposited;
    uint256 public ghostWithdrawn;
    uint256 public ghostClaimed;
    uint256 public ghostSettledAmount;
    uint256 public ghostBounty;
    uint256 public ghostBurned;
    uint256 public ghostWithdrawnWhileFrozen;
    uint256 public ghostFrozenEarlySettle;
    mapping(bytes32 => uint256) public calls;

    constructor(BondVault vault_, address registry_, address[] memory hooks_) {
        vault = vault_;
        registry = registry_;
        hooks = hooks_;
        for (uint256 i; i < 3; i++) {
            reporters.push(makeAddr(string(abi.encodePacked("reporter", vm.toString(i)))));
        }
        vm.deal(address(this), 1e9 ether);
    }

    receive() external payable {}

    function _hook(uint256 i) internal view returns (address) {
        return hooks[i % hooks.length];
    }

    function bond(uint256 i, uint256 amount) external {
        calls["bond"]++;
        amount = bound(amount, 0.01 ether, 100 ether);
        try vault.bond{value: amount}(_hook(i)) {
            ghostDeposited += amount;
        } catch {}
    }

    function beginUnbond(uint256 i) external {
        calls["beginUnbond"]++;
        try vault.beginUnbond(_hook(i)) {} catch {}
    }

    function cancelUnbond(uint256 i) external {
        calls["cancelUnbond"]++;
        try vault.cancelUnbond(_hook(i)) {} catch {}
    }

    function withdraw(uint256 i) external {
        calls["withdraw"]++;
        address h = _hook(i);
        IBondVault.Bond memory b = vault.bondOf(h);
        try vault.withdraw(h) {
            ghostWithdrawn += b.amount;
            if (b.frozenAt != 0) ghostWithdrawnWhileFrozen += b.amount;
        } catch {}
    }

    function violate(uint256 i, uint256 r) external {
        calls["violate"]++;
        vm.prank(registry);
        vault.onViolation(_hook(i), reporters[r % reporters.length]);
    }

    function settle(uint256 i) external {
        calls["settle"]++;
        address h = _hook(i);
        IBondVault.Bond memory b = vault.bondOf(h);
        uint256 claimableBefore = vault.claimable(b.reporter);
        uint256 burnedBefore = vault.burned();
        try vault.settle(h) {
            if (b.frozenAt == 0 || time < b.frozenAt + vault.BOUNTY_DELAY()) ghostFrozenEarlySettle++;
            ghostSettledAmount += b.amount;
            ghostBounty += vault.claimable(b.reporter) - claimableBefore;
            ghostBurned += vault.burned() - burnedBefore;
        } catch {}
    }

    function claim(uint256 r) external {
        calls["claim"]++;
        address who = reporters[r % reporters.length];
        uint256 amount = vault.claimable(who);
        vm.prank(who);
        try vault.claim() {
            ghostClaimed += amount;
        } catch {}
    }

    function claimTo(uint256 r, uint256 t) external {
        calls["claimTo"]++;
        address who = reporters[r % reporters.length];
        address to = reporters[t % reporters.length];
        uint256 amount = vault.claimable(who);
        vm.prank(who);
        try vault.claimTo(to) {
            ghostClaimed += amount;
        } catch {}
    }

    function warp(uint256 dt) external {
        calls["warp"]++;
        time += bound(dt, 1, 4 days);
        vm.warp(time);
    }

    function reportersLength() external view returns (uint256) {
        return reporters.length;
    }

    function hooksLength() external view returns (uint256) {
        return hooks.length;
    }
}

/// @title BondVault invariants (milestone M2.2; I-9, I-10)
/// @notice Runs and depth come from foundry.toml (default 256 runs, depth 50; deep profile 1,000 and 100).
contract BondVaultInvariantTest is HookStubDeployer {
    uint256 internal constant T0 = 1_800_000_000;

    AssayRegistry internal registry;
    BondVault internal vault;
    BondVaultHandler internal handler;

    function setUp() public {
        vm.warp(T0);
        registry = new AssayRegistry(makeAddr("ethRegistry"));
        vault = new BondVault(registry, 0.05 ether);
        registry.initialize("assay", makeAddr("resolver"), makeAddr("router"), address(vault));

        // The hook stubs are placed with deployCodeTo at supported permission addresses (D-023). They start owned by
        // this test and are handed to the handler, which must be their owner (namer) to register them.
        address[] memory hooks = new address[](3);
        for (uint256 i; i < 3; i++) {
            hooks[i] = _ownableStub(address(this), i);
        }
        handler = new BondVaultHandler(vault, address(registry), hooks);
        for (uint256 i; i < 3; i++) {
            OwnableHookStub(hooks[i]).transferOwnership(address(handler));
        }
        for (uint256 i; i < 3; i++) {
            vm.prank(address(handler));
            registry.register(
                string(abi.encodePacked("hook", vm.toString(i))),
                hooks[i],
                IAssayRegistry.Hallmark(3000, 0, 0, 0),
                address(0)
            );
        }
        targetContract(address(handler));
    }

    /// I-9: the vault holds exactly the bonds, the unclaimed bounties and the burned amount.
    function invariant_balanceEqualsAccounting() public view {
        assertEq(address(vault).balance, vault.totalBonded() + vault.totalClaimable() + vault.burned());
    }

    function invariant_totalsMatchRecords() public view {
        uint256 bonded;
        for (uint256 i; i < handler.hooksLength(); i++) {
            bonded += vault.bondOf(handler.hooks(i)).amount;
        }
        assertEq(vault.totalBonded(), bonded, "totalBonded");
        uint256 owed;
        for (uint256 i; i < handler.reportersLength(); i++) {
            owed += vault.claimable(handler.reporters(i));
        }
        assertEq(vault.totalClaimable(), owed, "totalClaimable");
    }

    /// Every wei deposited is still in the vault, was withdrawn by an operator, or was claimed by a reporter.
    function invariant_valueConservation() public view {
        assertEq(handler.ghostDeposited(), handler.ghostWithdrawn() + handler.ghostClaimed() + address(vault).balance);
    }

    /// I-10: a frozen bond is never withdrawn; at most BOUNTY_BPS of it is paid; the rest is burned.
    function invariant_frozenBondsOnlySettle() public view {
        assertEq(handler.ghostWithdrawnWhileFrozen(), 0, "frozen bond withdrawn");
        assertEq(handler.ghostFrozenEarlySettle(), 0, "settled before the bounty delay");
        assertEq(handler.ghostBounty() + handler.ghostBurned(), handler.ghostSettledAmount(), "bounty + burn");
        assertLe(handler.ghostBounty() * 10_000, handler.ghostSettledAmount() * vault.BOUNTY_BPS(), "bounty cap");
        assertEq(vault.burned(), handler.ghostBurned(), "burned counter");
    }

    /// A bond counts toward isBonded exactly when it meets the minimum, is not frozen and is not yet withdrawable
    /// (M2.6 F-03).
    function invariant_isBondedDefinition() public view {
        for (uint256 i; i < handler.hooksLength(); i++) {
            address h = handler.hooks(i);
            IBondVault.Bond memory b = vault.bondOf(h);
            bool withdrawable = b.unbondingAt != 0 && handler.time() >= uint256(b.unbondingAt) + vault.UNBOND_DELAY();
            assertEq(vault.isBonded(h), b.amount >= vault.MIN_BOND() && b.frozenAt == 0 && !withdrawable);
            if (b.frozenAt == 0) assertEq(b.reporter, address(0));
        }
    }

    /// The handler reaches every value movement: deposit, freeze, settlement, claim and withdrawal. The fuzz
    /// campaign's per-selector call counts are printed by `forge test -vvv`.
    function test_handlerReachesEveryTransition() public {
        handler.bond(0, 1 ether);
        handler.bond(1, 2 ether);
        handler.violate(0, 1);
        handler.beginUnbond(1);
        handler.warp(1 days);
        handler.settle(0);
        handler.claim(1);
        handler.warp(2 days);
        handler.withdraw(1);
        assertEq(handler.ghostDeposited(), 3 ether);
        assertEq(handler.ghostSettledAmount(), 1 ether);
        assertEq(handler.ghostBounty(), 0.2 ether);
        assertEq(handler.ghostClaimed(), 0.2 ether);
        assertEq(handler.ghostWithdrawn(), 2 ether);
        invariant_balanceEqualsAccounting();
        invariant_totalsMatchRecords();
        invariant_valueConservation();
        invariant_frozenBondsOnlySettle();
        invariant_isBondedDefinition();
    }
}
