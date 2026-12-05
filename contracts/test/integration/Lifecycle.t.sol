// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {CurveMeter} from "../../src/meter/CurveMeter.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {IBondVault} from "../../src/interfaces/IBondVault.sol";
import {SepoliaPoolManager} from "../fork/SepoliaPoolManager.sol";
import {OwnedBaitHook} from "../fixtures/hooks/OwnedBaitHook.sol";
import {ReturnBombHook} from "../fixtures/hooks/ReturnBombHook.sol";

/// @title Core lifecycle with the real contracts (milestone M2.5)
/// @notice AssayRegistry, BondVault and AssayRouter wired together as in deployment (D-018 caps), on the PoolManager
///         deployed on Sepolia (its recorded, hash-verified bytecode; a live fork when SEPOLIA_RPC_URL is set).
///
///         Not covered here: resolution of the hook name through the live ENSv2 root (`<label>.assay.eth` with the
///         parent name's subregistry set to AssayRegistry) and AssayResolver records. Those are M3.1 and M3.3. Name
///         binding is tested through AssayRegistry's own IRegistry views.
/// @dev Times are computed from the constant T0 (via_ir rule in docs/STATUS.md).
contract LifecycleTest is SepoliaPoolManager {
    using StateLibrary for IPoolManager;

    uint256 internal constant T0 = 1_800_000_000;
    uint256 internal constant MIN_BOND = 0.05 ether;
    uint160 internal constant AFTER_DELTA = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
    uint160 internal constant BEFORE = Hooks.BEFORE_SWAP_FLAG;

    AssayRegistry internal registry;
    BondVault internal vault;
    AssayRouter internal router;
    address internal ethRegistry = makeAddr("ethRegistry");
    address internal resolver = makeAddr("assayResolver");
    address internal operator = makeAddr("operator");
    address internal trader = makeAddr("trader");
    address internal recipient = makeAddr("recipient");
    address internal stranger = makeAddr("stranger");

    OwnedBaitHook internal hook;

    struct Snapshot {
        uint160 sqrtPriceX96;
        uint256 trader0;
        uint256 trader1;
        uint256 recipient0;
        uint256 recipient1;
        uint256 pm0;
        uint256 pm1;
    }

    function setUp() public {
        _useDeployedPoolManager();
        vm.warp(T0);
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();

        registry = new AssayRegistry(ethRegistry);
        vault = new BondVault(registry, MIN_BOND);
        router = new AssayRouter(manager, registry, 256, 64);
        registry.initialize("assay", resolver, address(router), address(vault));

        hook = OwnedBaitHook(payable(_deployHook("OwnedBaitHook.sol:OwnedBaitHook", abi.encode(manager, operator), AFTER_DELTA, 0xA1)));
        key = _pool(address(hook));

        _fund(trader, 1e30);
        vm.startPrank(trader);
        MockERC20(Currency.unwrap(currency0)).approve(address(router), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(router), type(uint256).max);
        vm.stopPrank();
        vm.deal(operator, 100 ether);
        vm.deal(stranger, 100 ether);
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    function _fund(address who, uint256 amount) internal {
        MockERC20(Currency.unwrap(currency0)).mint(who, amount);
        MockERC20(Currency.unwrap(currency1)).mint(who, amount);
    }

    function _deployHook(string memory artifact, bytes memory args, uint160 flags, uint16 salt)
        internal
        returns (address h)
    {
        h = address(flags | (uint160(salt) << 144));
        deployCodeTo(artifact, args, h);
    }

    function _pool(address h) internal returns (PoolKey memory k) {
        k = PoolKey(currency0, currency1, 3000, 60, IHooks(h));
        manager.initialize(k, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-60_000, 60_000, 1e21, 0), "");
        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-600, 600, 1e21, bytes32(uint256(1))), "");
    }

    function _params(PoolKey memory k, int256 amountSpecified) internal pure returns (IAssayRouter.GuardedSwap memory) {
        return IAssayRouter.GuardedSwap({
            key: k,
            zeroForOne: true,
            amountSpecified: amountSpecified,
            sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1,
            limitAmount: amountSpecified < 0 ? 0 : type(uint256).max,
            recipient: address(0x1234),
            deadline: T0 + 365 days,
            hookData: "",
            reporter: address(0)
        });
    }

    function _swap(PoolKey memory k, int256 amount) internal returns (IAssayRouter.Outcome o) {
        IAssayRouter.GuardedSwap memory p = _params(k, amount);
        p.recipient = recipient;
        vm.prank(trader);
        (o,,,) = router.swap(p);
    }

    function _bal(Currency c, address who) internal view returns (uint256) {
        return MockERC20(Currency.unwrap(c)).balanceOf(who);
    }

    function _snap(PoolKey memory k) internal view returns (Snapshot memory s) {
        (s.sqrtPriceX96,,,) = manager.getSlot0(k.toId());
        s.trader0 = _bal(currency0, trader);
        s.trader1 = _bal(currency1, trader);
        s.recipient0 = _bal(currency0, recipient);
        s.recipient1 = _bal(currency1, recipient);
        s.pm0 = _bal(currency0, address(manager));
        s.pm1 = _bal(currency1, address(manager));
    }

    function _assertUnchanged(Snapshot memory a, Snapshot memory b) internal pure {
        assertEq(a.sqrtPriceX96, b.sqrtPriceX96, "pool price moved");
        assertEq(a.trader0, b.trader0, "trader currency0 moved");
        assertEq(a.trader1, b.trader1, "trader currency1 moved");
        assertEq(a.recipient0, b.recipient0, "recipient currency0 moved");
        assertEq(a.recipient1, b.recipient1, "recipient currency1 moved");
        assertEq(a.pm0, b.pm0, "PoolManager currency0 moved");
        assertEq(a.pm1, b.pm1, "PoolManager currency1 moved");
    }

    function _assertVaultAccounting() internal view {
        assertEq(address(vault).balance, vault.totalBonded() + vault.totalClaimable() + vault.burned(), "I-9");
    }

    function _register(address h, string memory label, address as_) internal {
        vm.prank(as_);
        registry.register(label, h, IAssayRegistry.Hallmark(3000, 10, 10, 0), address(0));
    }

    function _bondAndActivate(address h, address op, uint256 amount) internal {
        vm.deal(op, op.balance + amount);
        vm.prank(op);
        vault.bond{value: amount}(h);
        vm.prank(op);
        registry.activate(h);
    }

    function _guardFailure(IAssayRouter.GuardFailure r) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(IAssayRouter.HookNotGuardable.selector, r);
    }

    function _nonConforming(IAssayRouter.NonConformity r) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(IAssayRouter.NonConforming.selector, r);
    }

    // ------------------------------------------------------------------
    // Full lifecycle
    // ------------------------------------------------------------------

    function test_fullLifecycle() public {
        assertEq(address(manager), SEPOLIA_POOL_MANAGER);

        // 1. Register under the name `bait.assay.eth` (the operator owns the hook: ENSv2 namer rule).
        _register(address(hook), "bait", operator);
        assertEq(registry.hookOfLabel(keccak256("bait")), address(hook));
        assertEq(registry.getResolver("bait"), resolver);
        assertEq(registry.operatorOf(address(hook)), operator);
        assertEq(uint8(registry.statusOf(address(hook))), uint8(IAssayRegistry.Status.Registered));

        // 2. Bond: activation needs a bond of at least MIN_BOND.
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotBonded.selector);
        registry.activate(address(hook));
        vm.prank(operator);
        vault.bond{value: 1 ether}(address(hook));
        assertTrue(vault.isBonded(address(hook)));
        vm.prank(operator);
        registry.activate(address(hook));
        (IAssayRegistry.Status st,, bool codeMatches, bool bonded) = registry.guardView(address(hook));
        assertEq(uint8(st), uint8(IAssayRegistry.Status.Active));
        assertTrue(codeMatches && bonded);

        // 3. Honest guarded swap (hook takes 5 bps, declared 10): executes, the bond is untouched.
        hook.setFeeBps(5);
        Snapshot memory before = _snap(key);
        assertEq(uint8(_swap(key, -1e18)), uint8(IAssayRouter.Outcome.Executed));
        assertEq(before.trader0 - _bal(currency0, trader), 1e18, "trader paid the exact input");
        assertGt(_bal(currency1, recipient), before.recipient1, "recipient received output");
        assertEq(vault.bondOf(address(hook)).amount, 1 ether);
        assertEq(vault.bondOf(address(hook)).frozenAt, 0);

        // 4. Clean measured violation (hook takes 50 bps, declared 10).
        hook.setFeeBps(50);
        before = _snap(key);
        vm.expectEmit(true, true, false, false, address(registry));
        emit IAssayRegistry.ViolationRecorded(address(hook), trader, bytes32(0), 1);
        vm.expectEmit(address(vault));
        emit IBondVault.Frozen(address(hook), trader, 1 ether);
        assertEq(uint8(_swap(key, -1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));

        // 5. The inner swap is rolled back: price and every balance unchanged.
        _assertUnchanged(before, _snap(key));
        assertEq(_bal(currency0, address(router)), 0);
        assertEq(_bal(currency1, address(router)), 0);

        // 6. The registry recorded it and suspended the hook.
        IAssayRegistry.HookRecord memory rec = registry.record(address(hook));
        assertEq(uint8(rec.status), uint8(IAssayRegistry.Status.Suspended));
        assertEq(rec.strikes, 1);
        assertEq(rec.suspendedAt, T0);

        // 7. The whole bond is frozen, with the trader as reporter; the hook is no longer guardable.
        IBondVault.Bond memory b = vault.bondOf(address(hook));
        assertEq(b.amount, 1 ether);
        assertEq(b.frozenAt, T0);
        assertEq(b.reporter, trader);
        assertFalse(vault.isBonded(address(hook)));
        hook.setFeeBps(0);
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotActive));
        router.swap(_params(key, -1e18));

        // The operator cannot get the frozen bond back.
        vm.startPrank(operator);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.beginUnbond(address(hook));
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.withdraw(address(hook));
        vm.stopPrank();
        _assertVaultAccounting();

        // Settlement after BOUNTY_DELAY: 20% to the reporter, 80% burned (locked).
        vm.warp(T0 + 1 days);
        vm.prank(stranger);
        vault.settle(address(hook));
        assertEq(vault.claimable(trader), 0.2 ether);
        assertEq(vault.burned(), 0.8 ether);
        uint256 traderEth = trader.balance;
        vm.prank(trader);
        vault.claim();
        assertEq(trader.balance - traderEth, 0.2 ether);
        _assertVaultAccounting();

        // Reinstate after REINSTATE_DELAY, re-bond, activate: guarded again.
        vm.warp(T0 + 2 days);
        vm.prank(operator);
        registry.reinstate(address(hook));
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotBonded.selector);
        registry.activate(address(hook));
        _bondAndActivate(address(hook), operator, 0.5 ether);
        assertEq(uint8(_swap(key, -1e18)), uint8(IAssayRouter.Outcome.Executed));

        // Retire, then unbond and withdraw after UNBOND_DELAY. The label stays bound.
        vm.prank(operator);
        registry.retire(address(hook));
        assertEq(uint8(registry.statusOf(address(hook))), uint8(IAssayRegistry.Status.Revoked));
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotActive));
        router.swap(_params(key, -1e18));
        vm.prank(operator);
        vault.beginUnbond(address(hook));
        vm.warp(T0 + 5 days);
        uint256 opEth = operator.balance;
        vm.prank(operator);
        vault.withdraw(address(hook));
        assertEq(operator.balance - opEth, 0.5 ether);
        assertEq(registry.hookOfLabel(keccak256("bait")), address(hook));
        assertEq(registry.getResolver("bait"), resolver);
        assertEq(address(vault).balance, 0.8 ether, "only the burned amount remains");
        _assertVaultAccounting();
    }

    function test_threeStrikes_revokeAndBurnEachBond() public {
        _register(address(hook), "bait", operator);
        uint256 t = T0;
        for (uint256 i = 1; i <= 3; i++) {
            if (i > 1) {
                vm.prank(operator);
                registry.reinstate(address(hook));
            }
            _bondAndActivate(address(hook), operator, 1 ether);
            hook.setFeeBps(50);
            assertEq(uint8(_swap(key, -1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
            assertEq(registry.record(address(hook)).strikes, i);
            t += 1 days;
            vm.warp(t);
            vault.settle(address(hook));
            t += 1 days;
            vm.warp(t);
        }
        assertEq(uint8(registry.statusOf(address(hook))), uint8(IAssayRegistry.Status.Revoked));
        assertEq(vault.claimable(trader), 0.6 ether);
        assertEq(vault.burned(), 2.4 ether);
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, IAssayRegistry.Status.Revoked));
        registry.reinstate(address(hook));
        _assertVaultAccounting();
    }

    // ------------------------------------------------------------------
    // Non-slashable failures leave the registry and the bond unchanged
    // ------------------------------------------------------------------

    function _assertUntouched(address h, uint256 amount) internal view {
        assertEq(uint8(registry.statusOf(h)), uint8(IAssayRegistry.Status.Active));
        assertEq(registry.record(h).strikes, 0);
        IBondVault.Bond memory b = vault.bondOf(h);
        assertEq(b.amount, amount);
        assertEq(b.frozenAt, 0);
        assertEq(b.reporter, address(0));
        assertTrue(vault.isBonded(h));
    }

    function _selfOperated(string memory artifact, bytes memory args, uint160 flags, uint16 salt, string memory label)
        internal
        returns (address h, PoolKey memory k)
    {
        h = _deployHook(artifact, args, flags, salt);
        k = _pool(h);
        _register(h, label, h); // the hook names itself and is its own operator
        _bondAndActivate(h, h, 1 ether);
    }

    function test_nonSlashable_gasBurner() public {
        (address h, PoolKey memory k) = _selfOperated("GasBurnerHook.sol:GasBurnerHook", "", BEFORE, 0xB1, "burner");
        Snapshot memory s = _snap(k);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.SwapFailed));
        router.swap{gas: 30_000_000}(_params(k, -1e18));
        _assertUnchanged(s, _snap(k));
        _assertUntouched(h, 1 ether);
    }

    function test_nonSlashable_returnBomb() public {
        (address h, PoolKey memory k) =
            _selfOperated("ReturnBombHook.sol:ReturnBombHook", "", BEFORE, 0xB2, "bomb");
        ReturnBombHook(h).setBombSize(200_000);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.SwapFailed));
        router.swap{gas: 30_000_000}(_params(k, -1e18));
        _assertUntouched(h, 1 ether);
    }

    function test_nonSlashable_fakeViolationPayload() public {
        (address h, PoolKey memory k) =
            _selfOperated("FakeViolationHook.sol:FakeViolationHook", "", BEFORE, 0xB3, "framer");
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.SwapFailed));
        router.swap(_params(k, -1e18));
        _assertUntouched(h, 1 ether);
    }

    function test_nonSlashable_partialFill() public {
        (address h, PoolKey memory k) =
            _selfOperated("PartialFillHook.sol:PartialFillHook", abi.encode(manager), BEFORE, 0xB4, "partial");
        _fund(h, 1e30);
        IAssayRouter.GuardedSwap memory p = _params(k, -1e18);
        p.sqrtPriceLimitX96 = TickMath.getSqrtPriceAtTick(-3000);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.ActualPartialFill));
        router.swap(p);
        _assertUntouched(h, 1 ether);
    }

    function test_nonSlashable_baselinePartialFill_andCaps() public {
        _register(address(hook), "bait", operator);
        _bondAndActivate(address(hook), operator, 1 ether);
        hook.setFeeBps(50); // would be a violation if it were measured

        IAssayRouter.GuardedSwap memory p = _params(key, -1e24);
        p.sqrtPriceLimitX96 = TickMath.getSqrtPriceAtTick(-10);
        vm.prank(trader);
        vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.BaselinePartialFill));
        router.swap(p);

        // A swap the meter cannot complete within the caps (tick spacing 1, far price move).
        PoolKey memory wide = PoolKey(currency0, currency1, 3000, 1, IHooks(address(hook)));
        manager.initialize(wide, SQRT_PRICE_1_1);
        modifyLiquidityRouter.modifyLiquidity(wide, ModifyLiquidityParams(-300_000, 300_000, 1e20, 0), "");
        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(CurveMeter.StepLimitExceeded.selector, uint32(256)));
        router.swap(_params(wide, -1e25));

        _assertUntouched(address(hook), 1 ether);
    }

    // ------------------------------------------------------------------
    // Authorization and reentrancy across the contracts
    // ------------------------------------------------------------------

    function test_authorization_acrossContracts() public {
        _register(address(hook), "bait", operator);
        _bondAndActivate(address(hook), operator, 1 ether);

        // I-6: only the router records; only the registry freezes.
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotRouter.selector);
        registry.recordViolation(address(hook), stranger, bytes32(0));
        vm.prank(address(router));
        vm.expectRevert(IBondVault.NotRegistry.selector);
        vault.onViolation(address(hook), stranger);
        vm.prank(operator);
        vm.expectRevert(IBondVault.NotRegistry.selector);
        vault.onViolation(address(hook), operator);

        // Router entry points that only the PoolManager or the router itself may call.
        vm.expectRevert(IAssayRouter.NotPoolManager.selector);
        router.unlockCallback("");

        // Bond actions belong to the registered operator only.
        vm.startPrank(stranger);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.bond{value: 1 ether}(address(hook));
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.beginUnbond(address(hook));
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.retire(address(hook));
        vm.stopPrank();

        // I-14: wiring is fixed. The registry cannot be initialized again; the vault and router have no setters.
        vm.expectRevert(IAssayRegistry.AlreadyInitialized.selector);
        registry.initialize("evil", stranger, stranger, stranger);
        assertEq(address(vault.registry()), address(registry));
        assertEq(registry.router(), address(router));
        assertEq(address(registry.vault()), address(vault));

        _assertUntouched(address(hook), 1 ether);
    }

    function test_reentrancy_hookActsAsOperatorDuringViolation() public {
        // A hook that is its own operator tries, inside the measured swap, to start unbonding and to retire itself,
        // so the freeze would find an unbonding bond and the status machine a revoked hook.
        OwnedBaitHook h = OwnedBaitHook(
            payable(_deployHook("OwnedBaitHook.sol:OwnedBaitHook", abi.encode(manager, address(0)), AFTER_DELTA, 0xC1))
        );
        PoolKey memory k = _pool(address(h));
        _register(address(h), "selfop", address(h));
        _bondAndActivate(address(h), address(h), 1 ether);

        address[] memory targets = new address[](2);
        bytes[] memory calls = new bytes[](2);
        targets[0] = address(vault);
        calls[0] = abi.encodeCall(BondVault.beginUnbond, (address(h)));
        targets[1] = address(registry);
        calls[1] = abi.encodeCall(AssayRegistry.retire, (address(h)));
        h.setSideCalls(targets, calls);
        h.setFeeBps(50);

        assertEq(uint8(_swap(k, -1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
        // The side calls ran inside the measured frame, which reverted: none of their effects remain.
        assertEq(uint8(registry.statusOf(address(h))), uint8(IAssayRegistry.Status.Suspended));
        IBondVault.Bond memory b = vault.bondOf(address(h));
        assertEq(b.unbondingAt, 0);
        assertEq(b.frozenAt, T0);
        assertEq(b.amount, 1 ether);
    }

    function test_reentrancy_hookSideCallsPersistOnlyWhenHonest() public {
        // The same side calls on an honest swap succeed (the hook is its own operator), and take effect after the
        // swap. Since M2.6 F-03 the unbonding bond stays guardable and freezable until it becomes withdrawable.
        OwnedBaitHook h = OwnedBaitHook(
            payable(_deployHook("OwnedBaitHook.sol:OwnedBaitHook", abi.encode(manager, address(0)), AFTER_DELTA, 0xC2))
        );
        PoolKey memory k = _pool(address(h));
        _register(address(h), "selfop2", address(h));
        _bondAndActivate(address(h), address(h), 1 ether);
        address[] memory targets = new address[](1);
        bytes[] memory calls = new bytes[](1);
        targets[0] = address(vault);
        calls[0] = abi.encodeCall(BondVault.beginUnbond, (address(h)));
        h.setSideCalls(targets, calls);

        assertEq(uint8(_swap(k, -1e18)), uint8(IAssayRouter.Outcome.Executed));
        assertEq(h.sideCallSuccesses(), 1);
        assertEq(vault.bondOf(address(h)).unbondingAt, T0);
        assertTrue(vault.isBonded(address(h)), "still guardable while the delay runs");

        // A violation during unbonding is recorded and freezes the bond.
        h.setSideCalls(new address[](0), new bytes[](0));
        h.setFeeBps(50);
        assertEq(uint8(_swap(k, -1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(vault.bondOf(address(h)).frozenAt, T0);
    }

    // ------------------------------------------------------------------
    // M2.6 F-03 and F-05 with the real contracts
    // ------------------------------------------------------------------

    function test_F03_operatorFrontRunsWithBeginUnbond_reportStillRecorded() public {
        _register(address(hook), "bait", operator);
        _bondAndActivate(address(hook), operator, 1 ether);
        hook.setFeeBps(50);
        vm.prank(operator);
        vault.beginUnbond(address(hook)); // front-run
        assertEq(uint8(_swap(key, -1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(uint8(registry.statusOf(address(hook))), uint8(IAssayRegistry.Status.Suspended));
        assertEq(vault.bondOf(address(hook)).frozenAt, T0);
        vm.warp(T0 + 3 days);
        vm.prank(operator);
        vm.expectRevert(IBondVault.BondFrozen.selector);
        vault.withdraw(address(hook));
    }

    function test_F03_beginAndCancelUnbond_reportStillRecorded() public {
        _register(address(hook), "bait", operator);
        _bondAndActivate(address(hook), operator, 1 ether);
        hook.setFeeBps(50);
        vm.startPrank(operator);
        vault.beginUnbond(address(hook));
        vault.cancelUnbond(address(hook));
        vm.stopPrank();
        assertEq(uint8(_swap(key, -1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(vault.bondOf(address(hook)).frozenAt, T0);
    }

    function test_F03_withdrawableBond_isNotGuardable() public {
        _register(address(hook), "bait", operator);
        _bondAndActivate(address(hook), operator, 1 ether);
        vm.prank(operator);
        vault.beginUnbond(address(hook));
        vm.warp(T0 + 3 days - 1);
        assertEq(uint8(_swap(key, -1e18)), uint8(IAssayRouter.Outcome.Executed), "guardable until withdrawable");
        vm.warp(T0 + 3 days);
        vm.prank(trader);
        vm.expectRevert(_guardFailure(IAssayRouter.GuardFailure.NotBonded));
        router.swap(_params(key, -1e18));
        uint256 before = operator.balance;
        vm.prank(operator);
        vault.withdraw(address(hook));
        assertEq(operator.balance - before, 1 ether);
    }

    function test_F05_namedReporterIsPaid_notTheSender() public {
        _register(address(hook), "bait", operator);
        _bondAndActivate(address(hook), operator, 1 ether);
        hook.setFeeBps(50);
        address agent = makeAddr("agent");
        IAssayRouter.GuardedSwap memory p = _params(key, -1e18);
        p.recipient = recipient;
        p.reporter = agent;
        vm.prank(trader); // a relayer sending a report that names someone else as reporter
        (IAssayRouter.Outcome o,,,) = router.swap(p);
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(vault.bondOf(address(hook)).reporter, agent);
        vm.warp(T0 + 1 days);
        vault.settle(address(hook));
        assertEq(vault.claimable(trader), 0);
        vm.prank(agent);
        vault.claim();
        assertEq(agent.balance, 0.2 ether);
        vm.prank(agent);
        vm.expectRevert(IBondVault.NothingToClaim.selector);
        vault.claim();
        _assertVaultAccounting();
    }

    function test_reentrancy_reporterReentersOnClaim() public {
        // The reporter is a contract that, when paid, tries to claim again and to run another guarded swap.
        ClaimReenterer rep = new ClaimReenterer(vault, router);
        _fund(address(rep), 1e24);
        rep.approve(currency0, currency1);
        _register(address(hook), "bait", operator);
        _bondAndActivate(address(hook), operator, 1 ether);
        hook.setFeeBps(50);
        assertEq(uint8(rep.swap(_params(key, -1e18))), uint8(IAssayRouter.Outcome.ViolationRecorded));
        vm.warp(T0 + 1 days);
        vault.settle(address(hook));

        rep.arm(_params(key, -1e18));
        rep.claim();
        assertEq(address(rep).balance, 0.2 ether, "paid once");
        assertFalse(rep.secondClaimSucceeded());
        // The nested swap reached the router and was refused by the guard (the hook is suspended), not by a lock.
        assertEq(rep.nestedSwapError(), _guardFailure(IAssayRouter.GuardFailure.NotActive));
        _assertVaultAccounting();
    }
}

/// @notice Reporter contract for the claim reentrancy test.
contract ClaimReenterer {
    BondVault internal vault;
    AssayRouter internal router;
    bool internal armed;
    IAssayRouter.GuardedSwap internal nested;
    bool public secondClaimSucceeded;
    bytes public nestedSwapError;

    constructor(BondVault vault_, AssayRouter router_) {
        vault = vault_;
        router = router_;
    }

    function approve(Currency c0, Currency c1) external {
        MockERC20(Currency.unwrap(c0)).approve(address(router), type(uint256).max);
        MockERC20(Currency.unwrap(c1)).approve(address(router), type(uint256).max);
    }

    function swap(IAssayRouter.GuardedSwap calldata p) external returns (IAssayRouter.Outcome o) {
        (o,,,) = router.swap(p);
    }

    function arm(IAssayRouter.GuardedSwap calldata p) external {
        nested = p;
        armed = true;
    }

    function claim() external {
        vault.claim();
    }

    receive() external payable {
        if (!armed) return;
        armed = false;
        (bool ok,) = address(vault).call(abi.encodeCall(BondVault.claim, ()));
        secondClaimSucceeded = ok;
        try router.swap(nested) {}
        catch (bytes memory err) {
            nestedSwapError = err;
        }
    }
}
