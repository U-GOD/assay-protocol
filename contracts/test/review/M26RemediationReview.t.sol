// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Vm} from "forge-std/Vm.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "v4-core/src/libraries/LPFeeLibrary.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {IBondVault} from "../../src/interfaces/IBondVault.sol";
import {RouterTestBase} from "../router/RouterTestBase.sol";
import {FeeOnlyHook} from "../utils/FeeOnlyHook.sol";
import {HookStubDeployer} from "../utils/HookStubDeployer.sol";
import {ScopeFreeRegistryStub} from "../utils/ScopeFreeRegistryStub.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {BaitHook} from "../fixtures/hooks/BaitHook.sol";
import {CustomCurveHook} from "../fixtures/hooks/CustomCurveHook.sol";
import {RebateHook} from "../fixtures/hooks/RebateHook.sol";

/// @title Adversarial review of the M2.6 remediation (router side)
/// @notice docs/reviews/M2.6-remediation-review.md. Reviewed commit `ce59c3c`. N-01 is resolved by D-023 (registry
///         scope); its `test_N01_*` tests require the fixed behavior and keep the mechanism as evidence. N-02 is
///         documented, not fixable on chain: its test demonstrates the limitation. The others challenge the fixes.
contract M26RemediationRouterReview is RouterTestBase {
    uint160 internal constant AFTER_DELTA = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
    uint24 internal constant DYNAMIC = LPFeeLibrary.DYNAMIC_FEE_FLAG;

    address internal attacker = makeAddr("attacker");
    address internal alice = makeAddr("alice");

    function _honest(uint16 salt) internal returns (BaitHook h) {
        h = BaitHook(_deployHook("BaitHook.sol:BaitHook", abi.encode(manager), AFTER_DELTA, salt));
        _activate(address(h), string(abi.encodePacked("h", vm.toString(uint256(salt)))), _hallmark(3000, 10));
    }

    // ------------------------------------------------------------------
    // N-01: third-party liquidity moves the baseline of a hook that prices from its own reserves
    // ------------------------------------------------------------------

    /// N-01 resolved (D-023): the custom-curve hook from the original reproduction cannot be registered, so the same
    /// attack sequence (deep third-party liquidity, then a report) reaches no slashable state: the router refuses the
    /// hook before measuring anything, and nothing is recorded.
    function test_N01_customCurveHookCannotEnterGuardedLifecycle() public {
        (CustomCurveHook h, PoolKey memory k) = _n01Hook();
        vm.prank(address(h));
        vm.expectRevert(
            abi.encodeWithSelector(
                IAssayRegistry.UnsupportedHookPermissions.selector, Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
            )
        );
        registry.register("curve", address(h), _hallmark(3000, 10), address(0));
        assertEq(uint8(registry.statusOf(address(h))), uint8(IAssayRegistry.Status.None));

        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-60, 60, 1e25, bytes32("attacker")), "");
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e19);
        p.reporter = attacker;
        vm.prank(attacker);
        vm.expectRevert(
            abi.encodeWithSelector(IAssayRouter.HookNotGuardable.selector, IAssayRouter.GuardFailure.NotActive)
        );
        router.swap(p);
        assertEq(vault.violationCalls(), 0);
    }

    /// The mechanism N-01 exploited, kept as evidence behind `ScopeFreeRegistryStub` (which admits any hook): a
    /// custom-curve hook quoting 0.994 per unit executes against its operator's own 1:1 pool, and the same quote
    /// becomes a violation once a third party adds deep liquidity at the same price. This is why the registry must
    /// refuse beforeSwapReturnDelta hooks; nothing in the router can tell the two cases apart.
    function test_N01_mechanism_onlyWithScopeFreeRegistry() public {
        (CustomCurveHook h, PoolKey memory k) = _n01Hook();
        ScopeFreeRegistryStub stub = new ScopeFreeRegistryStub();
        stub.activate(address(h), _hallmark(3000, 10));
        AssayRouter r = new AssayRouter(manager, IAssayRegistry(address(stub)), TEST_MAX_STEPS, TEST_MAX_CROSSINGS);
        vm.startPrank(trader);
        MockERC20(Currency.unwrap(currency0)).approve(address(r), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(r), type(uint256).max);
        vm.stopPrank();

        uint256 snap = vm.snapshotState();
        vm.prank(trader);
        (IAssayRouter.Outcome o,, uint256 out,) = r.swap(_params(k, true, -1e19));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed), "executes against the thin baseline");
        assertEq(out, 1e19 * 994 / 1000);
        vm.revertToState(snap);

        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-60, 60, 1e25, bytes32("attacker")), "");
        IAssayRouter.GuardedSwap memory p = _params(k, true, -1e19);
        p.reporter = attacker;
        vm.prank(attacker);
        (o,,,) = r.swap(p);
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.ViolationRecorded), "framed by liquidity alone");
        assertEq(stub.lastReporter(), attacker);
    }

    function _n01Hook() internal returns (CustomCurveHook h, PoolKey memory k) {
        h = CustomCurveHook(
            _deployHook(
                "CustomCurveHook.sol:CustomCurveHook",
                abi.encode(manager),
                Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG,
                0x0C1
            )
        );
        _fund(address(h), 1e30);
        h.setRate(994, 1000);
        k = _pool(address(h), 3000);
    }

    /// Control: the same liquidity change cannot frame a hook whose cost follows the pool (fee taken from output).
    function test_N01_control_feeTakingHookUnaffectedByLiquidity() public {
        BaitHook h = _honest(0x0C2);
        h.setFeeBps(5); // within the declared 10 bps
        PoolKey memory k = _pool(address(h), 3000);
        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-60, 60, 1e25, bytes32("attacker")), "");
        (IAssayRouter.Outcome o,,) = _swap(_params(k, true, -1e19));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        assertEq(vault.violationCalls(), 0);
    }

    // ------------------------------------------------------------------
    // F-01 challenges: fee encodings, key variants, overrides
    // ------------------------------------------------------------------

    /// Every 24-bit fee value in a key using an honest hook: if the pool can be created and the fee is static and
    /// above the hallmark, the swap is refused with PoolFeeAboveHallmark; nothing is ever recorded.
    /// forge-config: default.fuzz.runs = 512
    /// forge-config: deep.fuzz.runs = 5000
    function testFuzz_F01_anyFeeEncoding_neverRecords(uint24 fee) public {
        BaitHook h = _honest(0x0F1);
        PoolKey memory k = PoolKey(currency0, currency1, fee, 60, IHooks(address(h)));
        try manager.initialize(k, SQRT_PRICE_1_1) {
            modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-6000, 6000, 1e21, 0), "");
        } catch {}
        vm.prank(trader);
        (bool ok, bytes memory ret) = address(router).call(abi.encodeCall(router.swap, (_params(k, true, -1e18))));
        if (fee != DYNAMIC && fee > 3000) {
            assertFalse(ok);
            assertEq(ret, _nonConforming(IAssayRouter.NonConformity.PoolFeeAboveHallmark));
        }
        if (ok) {
            (IAssayRouter.Outcome o,,,) = abi.decode(ret, (IAssayRouter.Outcome, uint256, uint256, uint256));
            assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        }
        assertEq(vault.violationCalls(), 0);
    }

    function test_F01_flagBitsAreNotTreatedAsDynamic() public {
        BaitHook h = _honest(0x0F2);
        uint24[4] memory fees = [
            uint24(DYNAMIC | 1),
            LPFeeLibrary.OVERRIDE_FEE_FLAG | 3000,
            uint24(DYNAMIC | LPFeeLibrary.OVERRIDE_FEE_FLAG),
            type(uint24).max
        ];
        for (uint256 i; i < fees.length; i++) {
            PoolKey memory k = PoolKey(currency0, currency1, fees[i], 60, IHooks(address(h)));
            vm.expectRevert(); // LPFeeTooLarge: such a pool cannot exist
            manager.initialize(k, SQRT_PRICE_1_1);
            vm.prank(trader);
            vm.expectRevert(_nonConforming(IAssayRouter.NonConformity.PoolFeeAboveHallmark));
            router.swap(_params(k, true, -1e18));
        }
        assertEq(vault.violationCalls(), 0);
    }

    function test_F01_reversedCurrencyOrder_neverRecords() public {
        BaitHook h = _honest(0x0F3);
        _pool(address(h), 3000);
        PoolKey memory rev = PoolKey(currency1, currency0, 3000, 60, IHooks(address(h)));
        vm.prank(trader);
        (bool ok,) = address(router).call(abi.encodeCall(router.swap, (_params(rev, true, -1e18))));
        assertFalse(ok, "no pool exists under a reversed key");
        assertEq(vault.violationCalls(), 0);
    }

    /// A beforeSwap fee override is ignored by the PoolManager for static-fee pools, so a hook cannot use it to
    /// escape the static-fee rule, and a static pool's swaps are measured at its key fee.
    function test_F01_overrideIgnoredOnStaticPool() public {
        FeeOnlyHook h =
            FeeOnlyHook(_deployHook("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), Hooks.BEFORE_SWAP_FLAG, 0x0F4));
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "ovr", _hallmark(3000, 0));
        h.setOverride(50_000 | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        (IAssayRouter.Outcome o,,) = _swap(_params(k, true, -1e18));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        assertEq(vault.violationCalls(), 0);
    }

    // ------------------------------------------------------------------
    // F-04 challenge: amounts against real token movements for any rebate
    // ------------------------------------------------------------------

    /// forge-config: default.fuzz.runs = 256
    /// forge-config: deep.fuzz.runs = 2000
    function testFuzz_F04_amountsMatchTokenMovements(uint256 rebateSeed, bool zeroForOne) public {
        RebateHook h = RebateHook(_deployHook("RebateHook.sol:RebateHook", abi.encode(manager), AFTER_DELTA, 0x0F5));
        _fund(address(h), 1e30);
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "rebate", _hallmark(3000, 0));

        uint256 snap = vm.snapshotState();
        vm.prank(trader);
        (, uint256 b,,) = router.swap(_params(k, zeroForOne, 1e18));
        vm.revertToState(snap);

        uint256 rebate = bound(rebateSeed, 0, 3 * b);
        h.setRebate(rebate);
        (uint256 tIn0, uint256 rIn0, uint256 rOut0) = _balances(zeroForOne);
        vm.recordLogs();
        vm.prank(trader);
        (IAssayRouter.Outcome o, uint256 aIn, uint256 aOut, uint256 refund) = router.swap(_params(k, zeroForOne, 1e18));
        (uint256 tIn1, uint256 rIn1, uint256 rOut1) = _balances(zeroForOne);

        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
        assertEq(aIn, rebate < b ? b - rebate : 0, "amountIn");
        assertEq(refund, rebate > b ? rebate - b : 0, "inputRefund");
        assertEq(tIn0 - tIn1, aIn, "trader paid amountIn");
        assertEq(rIn1 - rIn0, refund, "recipient got inputRefund");
        assertEq(rOut1 - rOut0, aOut, "recipient got amountOut");
        assertEq(aOut, 1e18);
        assertTrue(aIn == 0 || refund == 0, "never both");

        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 n;
        for (uint256 i; i < logs.length; i++) {
            if (logs[i].emitter != address(router) || logs[i].topics[0] != IAssayRouter.GuardedSwapExecuted.selector) {
                continue;
            }
            n++;
            (uint256 eIn, uint256 eOut, uint256 eRefund,) =
                abi.decode(logs[i].data, (uint256, uint256, uint256, uint256));
            assertEq(eIn, aIn);
            assertEq(eOut, aOut);
            assertEq(eRefund, refund);
            assertEq(address(uint160(uint256(logs[i].topics[3]))), trader);
        }
        assertEq(n, 1);
    }

    function _balances(bool zeroForOne)
        internal
        view
        returns (uint256 traderIn, uint256 recipientIn, uint256 recipientOut)
    {
        (traderIn, recipientIn, recipientOut) = zeroForOne
            ? (_bal(currency0, trader), _bal(currency0, recipient), _bal(currency1, recipient))
            : (_bal(currency1, trader), _bal(currency1, recipient), _bal(currency0, recipient));
    }

    // ------------------------------------------------------------------
    // N-02: the reporter field is not authenticated
    // ------------------------------------------------------------------

    /// A front-runner who sees Alice's pending report does not need to copy it verbatim: it resends the same swap with
    /// its own address in `reporter`. It needs no tokens (the violation path settles nothing). Its report is recorded
    /// and Alice's then reverts because the hook is no longer Active. The field only protects against a byte-for-byte
    /// replay.
    function test_N02_frontRunnerRewritesReporterField() public {
        BaitHook h = _honest(0x0F6);
        h.setFeeBps(50); // cheating: 50 bps against 10
        PoolKey memory k = _pool(address(h), 3000);
        IAssayRouter.GuardedSwap memory alicesTx = _params(k, true, -1e18);
        alicesTx.reporter = alice;

        IAssayRouter.GuardedSwap memory frontRun = alicesTx;
        frontRun.reporter = attacker;
        vm.prank(attacker);
        (IAssayRouter.Outcome o,,,) = router.swap(frontRun);
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(vault.lastReporter(), attacker);

        vm.prank(trader);
        vm.expectRevert(
            abi.encodeWithSelector(IAssayRouter.HookNotGuardable.selector, IAssayRouter.GuardFailure.NotActive)
        );
        router.swap(alicesTx);
    }
}

/// @title Adversarial review of the M2.6 remediation (vault side, real registry and vault)
contract M26RemediationVaultReview is HookStubDeployer {
    uint256 internal constant T0 = 1_800_000_000;
    uint256 internal constant MIN_BOND = 0.05 ether;

    AssayRegistry internal registry;
    BondVault internal vault;
    address internal router = makeAddr("router");
    address internal operator = makeAddr("operator");
    address internal reporter = makeAddr("reporter");
    address internal hook;

    function setUp() public {
        vm.warp(T0);
        registry = new AssayRegistry(makeAddr("ethRegistry"));
        vault = new BondVault(registry, MIN_BOND);
        registry.initialize("assay", makeAddr("resolver"), router, address(vault));
        hook = _ownableStub(operator, 0);
        vm.prank(operator);
        registry.register("hook", hook, IAssayRegistry.Hallmark(3000, 0, 0, 0), address(0));
        vm.deal(operator, 100 ether);
        vm.prank(operator);
        vault.bond{value: 1 ether}(hook);
    }

    /// At every time after beginUnbond, exactly one holds: the bond is eligible (isBonded, activatable) or it is
    /// withdrawable. No instant has both or neither.
    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_F03_eligibleXorWithdrawable(uint32 dt) public {
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + bound(dt, 0, 10 days));
        bool eligible = vault.isBonded(hook);

        vm.prank(operator);
        try registry.activate(hook) {
            assertTrue(eligible, "activated with an ineligible bond");
        } catch {
            assertFalse(eligible, "eligible bond refused");
        }
        vm.prank(operator);
        try vault.withdraw(hook) {
            assertFalse(eligible, "withdrew an eligible bond");
        } catch {
            assertTrue(eligible, "ineligible bond not withdrawable");
        }
    }

    function test_F03_boundaryTriple() public {
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 3 days - 1);
        assertTrue(vault.isBonded(hook));
        vm.prank(operator);
        vm.expectRevert();
        vault.withdraw(hook);

        vm.warp(T0 + 3 days);
        assertFalse(vault.isBonded(hook));
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotBonded.selector);
        registry.activate(hook);

        vm.warp(T0 + 3 days + 1);
        assertFalse(vault.isBonded(hook));
        vm.prank(operator);
        vault.withdraw(hook);
        assertEq(vault.bondOf(hook).amount, 0);
    }

    /// Repeated begin/cancel cycles never open a window: the bond stays eligible and freezable throughout, and a
    /// violation in the middle of any cycle freezes it.
    function test_F03_beginCancelCycling_neverIneligible() public {
        vm.prank(operator);
        registry.activate(hook);
        for (uint256 i; i < 5; i++) {
            vm.warp(T0 + i * 2 days);
            vm.prank(operator);
            vault.beginUnbond(hook);
            assertTrue(vault.isBonded(hook));
            vm.warp(T0 + i * 2 days + 2 days - 1);
            assertTrue(vault.isBonded(hook));
            vm.prank(operator);
            vault.cancelUnbond(hook);
            assertTrue(vault.isBonded(hook));
        }
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("e"));
        assertGt(vault.bondOf(hook).frozenAt, 0);
    }

    /// Reinstatement after a violation needs a fresh, eligible bond; an unbonding bond that is still eligible may
    /// activate (D-021 consequence), a withdrawable one may not.
    function test_F03_reinstateNeedsEligibleBond() public {
        vm.prank(operator);
        registry.activate(hook);
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("e"));
        vm.warp(T0 + 1 days);
        vault.settle(hook);
        vm.warp(T0 + 2 days);
        vm.prank(operator);
        registry.reinstate(hook);
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotBonded.selector);
        registry.activate(hook);

        vm.prank(operator);
        vault.bond{value: 1 ether}(hook);
        vm.prank(operator);
        vault.beginUnbond(hook);
        vm.warp(T0 + 5 days);
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotBonded.selector);
        registry.activate(hook);
    }

    /// claimTo moves only the caller's own claimable balance; naming another account's address as `to` moves nothing
    /// of theirs, and a stranger cannot claim to itself.
    function test_F05_claimToCannotRedirectOthers() public {
        vm.prank(operator);
        registry.activate(hook);
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("e"));
        vm.warp(T0 + 1 days);
        vault.settle(hook);
        address stranger = makeAddr("stranger");
        vm.prank(stranger);
        vm.expectRevert();
        vault.claimTo(stranger);
        vm.prank(operator);
        vm.expectRevert();
        vault.claimTo(operator);
        assertEq(vault.claimable(reporter), 0.2 ether);
        vm.prank(reporter);
        vault.claimTo(stranger);
        assertEq(stranger.balance, 0.2 ether);
        assertEq(vault.claimable(reporter), 0);
    }

    /// claimTo the vault itself would lower totalClaimable without changing the balance (breaking I-9) if the vault
    /// accepted plain ETH. It has no receive or fallback, so the claim reverts and nothing changes.
    function test_F05_claimToVaultItselfReverts() public {
        vm.prank(operator);
        registry.activate(hook);
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("e"));
        vm.warp(T0 + 1 days);
        vault.settle(hook);
        uint256 before = address(vault).balance;
        vm.prank(reporter);
        vm.expectRevert(IBondVault.TransferFailed.selector);
        vault.claimTo(address(vault));
        assertEq(vault.claimable(reporter), 0.2 ether);
        assertEq(address(vault).balance, before);
        assertEq(address(vault).balance, vault.totalBonded() + vault.totalClaimable() + vault.burned());
    }
}
