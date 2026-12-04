// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {IBondVault} from "../../src/interfaces/IBondVault.sol";
import {SepoliaPoolManager} from "../fork/SepoliaPoolManager.sol";
import {OwnedBaitHook} from "../fixtures/hooks/OwnedBaitHook.sol";
import {GasStarvingBaitHook} from "../fixtures/hooks/GasStarvingBaitHook.sol";
import {NoOpTransferToken} from "../fixtures/tokens/NoOpTransferToken.sol";

/// @title M2.6 security review: demonstrations (docs/reviews/M2.6-security-review.md)
/// @notice Each test reproduces a finding or answers a review question against the production contracts as they are
///         at the reviewed commit, on the deployed Sepolia PoolManager bytecode. Tests named `test_F..` pass when the
///         weakness is present: they document current behavior and must be inverted when the finding is fixed.
///         Tests named `test_R..` and `test_Q..` show that a suspected weakness is not present; they must keep passing.
contract M26FindingsTest is SepoliaPoolManager {
    uint256 internal constant T0 = 1_800_000_000;
    uint160 internal constant AFTER_DELTA = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    AssayRegistry internal registry;
    BondVault internal vault;
    AssayRouter internal router;
    address internal operator = makeAddr("operator");
    address internal trader = makeAddr("trader");
    address internal attacker = makeAddr("attacker");

    function setUp() public {
        _useDeployedPoolManager();
        vm.warp(T0);
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();
        registry = new AssayRegistry(makeAddr("ethRegistry"));
        vault = new BondVault(registry, 0.05 ether);
        router = new AssayRouter(manager, registry, 256, 64);
        registry.initialize("assay", makeAddr("resolver"), address(router), address(vault));
        vm.deal(operator, 10 ether);
    }

    function _approveRouter(address who, Currency a, Currency b) internal {
        MockERC20(Currency.unwrap(a)).mint(who, 1e30);
        MockERC20(Currency.unwrap(b)).mint(who, 1e30);
        vm.startPrank(who);
        MockERC20(Currency.unwrap(a)).approve(address(router), type(uint256).max);
        MockERC20(Currency.unwrap(b)).approve(address(router), type(uint256).max);
        vm.stopPrank();
    }

    function _params(PoolKey memory k, address to) internal pure returns (IAssayRouter.GuardedSwap memory) {
        return IAssayRouter.GuardedSwap({
            key: k,
            zeroForOne: true,
            amountSpecified: -1e18,
            sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1,
            limitAmount: 0,
            recipient: to,
            deadline: T0 + 1 days,
            hookData: ""
        });
    }

    function _addLiquidity(PoolKey memory k) internal {
        modifyLiquidityRouter.modifyLiquidity(k, ModifyLiquidityParams(-60_000, 60_000, 1e21, 0), "");
    }

    /// @dev An honest hook: OwnedBaitHook with feeBps 0 takes nothing and has no initialize permission, so anyone
    ///      can create pools that use it. Registered with maxLpFeePips 0.3% and 10 bps tolerance, bonded, active.
    function _honestActiveHook() internal returns (OwnedBaitHook h, PoolKey memory ownPool) {
        h = OwnedBaitHook(payable(address(AFTER_DELTA | (uint160(0xD1) << 144))));
        deployCodeTo("OwnedBaitHook.sol:OwnedBaitHook", abi.encode(manager, operator), address(h));
        ownPool = PoolKey(currency0, currency1, 3000, 60, IHooks(address(h)));
        manager.initialize(ownPool, SQRT_PRICE_1_1);
        _addLiquidity(ownPool);
        vm.startPrank(operator);
        registry.register("honest", address(h), IAssayRegistry.Hallmark(3000, 10, 10, 0), address(0));
        vault.bond{value: 1 ether}(address(h));
        registry.activate(address(h));
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // F-01: anyone can frame an honest hook through a pool whose static LP fee exceeds the hallmark
    // ------------------------------------------------------------------

    function test_F01_honestHookOwnPool_executes() public {
        (, PoolKey memory ownPool) = _honestActiveHook();
        _approveRouter(trader, currency0, currency1);
        vm.prank(trader);
        (IAssayRouter.Outcome o,,) = router.swap(_params(ownPool, trader));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed));
    }

    function test_F01_attackerPoolWithHighStaticFee_slashesHonestHook() public {
        (OwnedBaitHook h,) = _honestActiveHook();

        // The attacker uses two tokens of its own and creates a pool on the honest hook with a 1% static LP fee.
        vm.startPrank(attacker);
        MockERC20 ta = new MockERC20("A", "A", 18);
        MockERC20 tb = new MockERC20("B", "B", 18);
        vm.stopPrank();
        (Currency c0, Currency c1) = address(ta) < address(tb)
            ? (Currency.wrap(address(ta)), Currency.wrap(address(tb)))
            : (Currency.wrap(address(tb)), Currency.wrap(address(ta)));
        PoolKey memory bad = PoolKey(c0, c1, 10_000, 60, IHooks(address(h)));
        manager.initialize(bad, SQRT_PRICE_1_1);
        MockERC20(Currency.unwrap(c0)).mint(address(this), 1e30);
        MockERC20(Currency.unwrap(c1)).mint(address(this), 1e30);
        MockERC20(Currency.unwrap(c0)).approve(address(modifyLiquidityRouter), type(uint256).max);
        MockERC20(Currency.unwrap(c1)).approve(address(modifyLiquidityRouter), type(uint256).max);
        _addLiquidity(bad);
        _approveRouter(attacker, c0, c1);

        vm.prank(attacker);
        (IAssayRouter.Outcome o,,) = router.swap(_params(bad, attacker));

        // The honest hook is suspended, its whole bond frozen, and the attacker is the reporter.
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(uint8(registry.statusOf(address(h))), uint8(IAssayRegistry.Status.Suspended));
        assertEq(vault.bondOf(address(h)).reporter, attacker);
        vm.warp(T0 + 1 days);
        vault.settle(address(h));
        uint256 before = attacker.balance;
        vm.prank(attacker);
        vault.claim();
        assertEq(attacker.balance - before, 0.2 ether, "attacker earns the bounty");
        assertEq(vault.burned(), 0.8 ether, "the honest operator loses the rest");
    }

    // ------------------------------------------------------------------
    // F-03: an operator can dodge a pending report with beginUnbond, then cancelUnbond
    // ------------------------------------------------------------------

    function test_F03_unbondCancel_dodgesPendingReport() public {
        (OwnedBaitHook h, PoolKey memory ownPool) = _honestActiveHook();
        h.setFeeBps(50); // now cheating: 50 bps against 10 declared
        _approveRouter(trader, currency0, currency1);

        // The operator sees the trader's report in the mempool and front-runs it.
        vm.prank(operator);
        vault.beginUnbond(address(h));
        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(IAssayRouter.HookNotGuardable.selector, IAssayRouter.GuardFailure.NotBonded));
        router.swap(_params(ownPool, trader));
        // Then restores the hook at once: no strike, no freeze, guardable again in the next transaction.
        vm.prank(operator);
        vault.cancelUnbond(address(h));
        assertTrue(vault.isBonded(address(h)));
        assertEq(registry.record(address(h)).strikes, 0);
        assertEq(uint8(registry.statusOf(address(h))), uint8(IAssayRegistry.Status.Active));
    }

    // ------------------------------------------------------------------
    // R-01: can violation recording be starved of gas? (investigated: no silent failure)
    // ------------------------------------------------------------------

    function _baitActive(uint16 salt, uint256 feeBps, uint256 reserve)
        internal
        returns (GasStarvingBaitHook h, PoolKey memory k)
    {
        h = GasStarvingBaitHook(address(AFTER_DELTA | (uint160(salt) << 144)));
        deployCodeTo("GasStarvingBaitHook.sol:GasStarvingBaitHook", abi.encode(manager), address(h));
        h.configure(feeBps, reserve);
        k = PoolKey(currency0, currency1, 3000, 60, IHooks(address(h)));
        manager.initialize(k, SQRT_PRICE_1_1);
        _addLiquidity(k);
        vm.prank(address(h));
        registry.register("bait", address(h), IAssayRegistry.Hallmark(3000, 10, 10, 0), address(0));
        vm.deal(address(h), 1 ether);
        vm.prank(address(h));
        vault.bond{value: 1 ether}(address(h));
        vm.prank(address(h));
        registry.activate(address(h));
        _approveRouter(trader, currency0, currency1);
    }

    /// @dev Calls router.swap with exactly `g` gas. Returns whether the call succeeded and whether the hook was
    ///      suspended (the violation recorded); state is restored afterwards.
    function _tryWithGas(PoolKey memory k, address hook, uint256 g) internal returns (bool ok, bool recorded) {
        uint256 snap = vm.snapshotState();
        vm.prank(trader);
        (ok,) = address(router).call{gas: g}(abi.encodeCall(AssayRouter.swap, (_params(k, trader))));
        recorded = registry.statusOf(hook) == IAssayRegistry.Status.Suspended;
        vm.revertToState(snap);
    }

    /// @dev Property: at every gas limit in the sweep, a call that does not revert has recorded the violation. A
    ///      `try` whose callee runs out of gas leaves the caller 1/64 of the gas it forwarded; the `catch` branch
    ///      (event and return) needs more than 1/64 of what recording needs, so the transaction reverts instead of
    ///      reporting a violation it did not record.
    function _assertNoSilentFailure(PoolKey memory k, address hook, uint256 from, uint256 to, uint256 step)
        internal
        returns (uint256 firstSuccess)
    {
        for (uint256 g = from; g <= to; g += step) {
            (bool ok, bool recorded) = _tryWithGas(k, hook, g);
            if (ok) {
                assertTrue(recorded, "call succeeded without recording the violation");
                if (firstSuccess == 0) firstSuccess = g;
            }
        }
    }

    function test_R01_plainBait_noGasLimitRecordsSilentlyFails() public {
        (GasStarvingBaitHook h, PoolKey memory k) = _baitActive(0xE1, 50, type(uint256).max); // never burns
        uint256 first = _assertNoSilentFailure(k, address(h), 150_000, 400_000, 1_000);
        emit log_named_uint("smallest successful gas limit (plain bait)", first);
        assertGt(first, 0);
    }

    function test_R01_gasStarvingHook_noSilentFailure() public {
        uint256[3] memory reserves = [uint256(30_000), 40_000, 60_000];
        for (uint256 i; i < reserves.length; i++) {
            uint256 snap = vm.snapshotState();
            (GasStarvingBaitHook h, PoolKey memory k) = _baitActive(uint16(0xE2 + i), 50, reserves[i]);
            uint256 first = _assertNoSilentFailure(k, address(h), 200_000, 3_000_000, 25_000);
            emit log_named_uint("hook reserve", reserves[i]);
            emit log_named_uint("  smallest successful gas limit", first);
            (bool ok, bool recorded) = _tryWithGas(k, address(h), 16_000_000);
            assertTrue(ok && recorded, "recorded at a large gas limit");
            vm.revertToState(snap);
        }
    }

    // ------------------------------------------------------------------
    // Q-013: settlement without payment
    // ------------------------------------------------------------------

    function test_Q013_currencyWithoutCode_cannotBeSynced() public {
        Currency noCode = Currency.wrap(address(0xFFfFfFffFFfffFFfFFfFFFFFffFFFffffFfFFFfF));
        PoolKey memory k = PoolKey(currency0, noCode, 3000, 60, IHooks(address(0)));
        // A pool can be created with a currency that has no code (PoolManager does not check)...
        manager.initialize(k, SQRT_PRICE_1_1);
        // ...but no liquidity can be added, because settlement reads the token balance and that call reverts.
        vm.expectRevert();
        _addLiquidity(k);
    }

    function test_Q013_tokenThatDoesNotPay_cannotSettle() public {
        (OwnedBaitHook h,) = _honestActiveHook();
        NoOpTransferToken t = new NoOpTransferToken();
        Currency tc = Currency.wrap(address(t));
        (Currency c0, Currency c1) = address(t) < Currency.unwrap(currency1) ? (tc, currency1) : (currency1, tc);
        PoolKey memory k = PoolKey(c0, c1, 3000, 60, IHooks(address(h)));
        manager.initialize(k, SQRT_PRICE_1_1);
        t.mint(address(this), 1e30);
        t.approve(address(modifyLiquidityRouter), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(modifyLiquidityRouter), type(uint256).max);
        _addLiquidity(k);
        _approveRouter(trader, c0, c1);

        IAssayRouter.GuardedSwap memory p = _params(k, trader);
        p.zeroForOne = Currency.unwrap(c0) == address(t); // the trader pays in the cheating token
        p.sqrtPriceLimitX96 = p.zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1;
        uint256 pmOther = MockERC20(Currency.unwrap(currency1)).balanceOf(address(manager));
        t.setCheat(true);
        vm.prank(trader);
        vm.expectRevert(IPoolManager.CurrencyNotSettled.selector);
        router.swap(p);
        assertEq(MockERC20(Currency.unwrap(currency1)).balanceOf(address(manager)), pmOther);
    }
}
