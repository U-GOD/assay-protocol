// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test, console2} from "forge-std/Test.sol";
import {Deployers} from "v4-core/test/utils/Deployers.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {LPFeeLibrary} from "v4-core/src/libraries/LPFeeLibrary.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {Pool} from "v4-core/src/libraries/Pool.sol";
import {CurveMeter} from "../../src/meter/CurveMeter.sol";
import {MeterHarness} from "../utils/MeterHarness.sol";
import {SwapExecutor} from "../utils/SwapExecutor.sol";
import {FeeOnlyHook} from "../utils/FeeOnlyHook.sol";

/// @title CurveMeter differential suite (milestone M1.2, invariant I-1)
/// @notice Compares CurveMeter.quote with the BalanceDelta a real PoolManager (pinned v4-core) returns for the
///         same swap on the same state. Exact equality is required; there is no tolerance.
/// @dev Methodology follows the G1 feasibility spike (docs/feasibility/G1-curvemeter.md). Each random case creates
///      a pool with random tick spacing, fee mode, initial price, protocol fee and positions, then performs 1 to 4
///      swaps, comparing each against a quote taken on the state immediately before it.
///
///      Case counts: campaign tests run `ASSAY_DIFF_CASES` cases each (default 25, or 5000 when FOUNDRY_PROFILE=deep,
///      so 20 batches give 100,000 cases). Run: `FOUNDRY_PROFILE=deep forge test --mt test_campaign -vv -j 4`.
///
///      Negative controls do not modify CurveMeter. They perturb the inputs or the state between the quote and the
///      swap, emulating the classes of meter bug seen in G1 (wrong fee, ignored protocol fee, wrong liquidity),
///      and require the suite to detect them.
contract CurveMeterDifferentialTest is Test, Deployers {
    using StateLibrary for IPoolManager;

    uint32 internal constant UNCAPPED = type(uint32).max;
    uint256 internal constant METER_GAS = 4_000_000_000;

    enum Perturb {
        None,
        FeePlusOne, // meter quoted with the wrong LP fee
        ProtocolFeeChanged, // protocol fee changed between quote and swap
        LiquidityAdded // liquidity added around the current price between quote and swap
    }

    struct Stats {
        uint256 cases;
        uint256 swapsAttempted;
        uint256 compared;
        uint256 mismatches;
        uint256 maxAbsDiff;
        uint256 bothRevert;
        uint256 pmOnlyRevert;
        uint256 meterOnlyRevert;
        uint256 meterOutOfGas;
        uint256 fullFills;
        uint256 partialFills;
        uint256 exactOut;
        uint256 withProtocolFee;
        uint256 dynamicFeeCases;
        uint256 swapsWithCrossings;
        uint256 totalCrossings;
        uint256 maxCrossings;
        uint256 maxSteps;
        uint256 maxMeterGas;
        uint256 positionsAdded;
        uint256 positionsFailed;
        uint256 firstBadSeed;
    }

    FeeOnlyHook internal hook;
    SwapExecutor internal executor;
    MeterHarness internal meter;

    function setUp() public {
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();
        manager.setProtocolFeeController(address(this));
        address hookAddr = address(uint160(Hooks.BEFORE_SWAP_FLAG) | (uint160(0xA55A) << 144));
        deployCodeTo("FeeOnlyHook.sol:FeeOnlyHook", abi.encode(manager), hookAddr);
        hook = FeeOnlyHook(hookAddr);
        executor = new SwapExecutor(manager);
        MockERC20(Currency.unwrap(currency0)).mint(address(executor), 2 ** 250);
        MockERC20(Currency.unwrap(currency1)).mint(address(executor), 2 ** 250);
        meter = new MeterHarness();
    }

    // ------------------------------------------------------------------
    // Deterministic pseudo-random generator
    // ------------------------------------------------------------------

    function _r(uint256[1] memory s) internal pure returns (uint256) {
        s[0] = uint256(keccak256(abi.encode(s[0])));
        return s[0];
    }

    function _rb(uint256[1] memory s, uint256 lo, uint256 hi) internal pure returns (uint256) {
        return lo + _r(s) % (hi - lo + 1);
    }

    function _ri(uint256[1] memory s, int256 lo, int256 hi) internal pure returns (int256) {
        return lo + int256(_r(s) % uint256(hi - lo + 1));
    }

    function _floor(int24 t, int24 ts) internal pure returns (int24) {
        int24 c = t / ts;
        if (t < 0 && t % ts != 0) c--;
        return c * ts;
    }

    // ------------------------------------------------------------------
    // One random case
    // ------------------------------------------------------------------

    function _runCase(uint256 seed, Stats memory st, Perturb perturb) internal {
        uint256[1] memory s = [seed];
        st.cases++;

        int24 ts;
        {
            uint256 k = _rb(s, 0, 9);
            ts = k == 0
                ? int24(1)
                : k == 1 ? int24(10) : k == 2 ? int24(60) : k == 3 ? int24(200) : k == 4 ? int24(32767) : int24(int256(_rb(s, 1, 2000)));
        }
        uint256 feeMode = _rb(s, 0, 3); // 0 static, 1 override, 2 slot0 dynamic, 3 slot0 dynamic and override
        uint24 staticFee;
        {
            uint256 k = _rb(s, 0, 7);
            staticFee = k == 0
                ? 0
                : k == 1 ? 100 : k == 2 ? 500 : k == 3 ? 3000 : k == 4 ? 10000 : k == 5 ? 1_000_000 : uint24(_rb(s, 0, 1_000_000));
        }
        PoolKey memory key = PoolKey(currency0, currency1, staticFee, ts, IHooks(address(0)));
        if (feeMode != 0) {
            key.fee = LPFeeLibrary.DYNAMIC_FEE_FLAG;
            key.hooks = IHooks(address(hook));
            st.dynamicFeeCases++;
        }

        {
            int24 t = _rb(s, 0, 2) == 0
                ? int24(_ri(s, TickMath.MIN_TICK + 1, TickMath.MAX_TICK - 2))
                : int24(_ri(s, -20000, 20000));
            uint160 p0 = TickMath.getSqrtPriceAtTick(t);
            if (_rb(s, 0, 2) != 0) {
                uint160 p1 = TickMath.getSqrtPriceAtTick(t + 1);
                p0 = p0 + uint160(_r(s) % (p1 - p0));
            }
            manager.initialize(key, p0);
        }
        PoolId id = key.toId();

        if (_rb(s, 0, 4) >= 2) {
            uint24 a = uint24(_rb(s, 0, 3) == 0 ? 1000 : _rb(s, 0, 1000));
            uint24 b = uint24(_rb(s, 0, 3) == 0 ? 1000 : _rb(s, 0, 1000));
            manager.setProtocolFee(key, (b << 12) | a);
        }

        _addPositions(s, key, st);

        uint256 nSwaps = _rb(s, 1, 4);
        for (uint256 j; j < nSwaps; j++) {
            _runSwap(s, key, feeMode, staticFee, st, perturb, seed);
        }
    }

    function _addPositions(uint256[1] memory s, PoolKey memory key, Stats memory st) internal {
        int24 ts = key.tickSpacing;
        (, int24 cur,,) = manager.getSlot0(key.toId());
        int24 minT = TickMath.minUsableTick(ts);
        int24 maxT = TickMath.maxUsableTick(ts);
        uint256 n = _rb(s, 0, 4) == 0 ? _rb(s, 20, 40) : _rb(s, 0, 6);
        uint128 maxPer = Pool.tickSpacingToMaxLiquidityPerTick(ts);
        for (uint256 i; i < n; i++) {
            int24 lo;
            int24 hi;
            if (_rb(s, 0, 4) == 0) {
                (lo, hi) = (minT, maxT);
            } else {
                int256 span = int256(ts) * int256(_rb(s, 1, n > 6 ? 300 : 60));
                int256 a = int256(cur) + _ri(s, -span, span);
                int256 b = a + int256(ts) * int256(_rb(s, 1, n > 6 ? 5 : 40));
                if (a < minT) a = minT;
                if (b > maxT) b = maxT;
                lo = _floor(int24(a), ts);
                hi = _floor(int24(b), ts);
                if (lo < minT) lo = minT;
                if (hi <= lo) continue;
            }
            uint256 liq = (uint256(1) << _rb(s, 0, 100)) + _rb(s, 0, 1e6);
            if (liq > maxPer / 8) liq = maxPer / 8;
            if (liq == 0) continue;
            try modifyLiquidityRouter.modifyLiquidity(key, ModifyLiquidityParams(lo, hi, int256(liq), bytes32(i)), "") {
                st.positionsAdded++;
            } catch {
                st.positionsFailed++;
            }
        }
    }

    function _runSwap(
        uint256[1] memory s,
        PoolKey memory key,
        uint256 feeMode,
        uint24 staticFee,
        Stats memory st,
        Perturb perturb,
        uint256 seed
    ) internal {
        PoolId id = key.toId();
        if (feeMode == 1 || feeMode == 3) {
            hook.setOverride(uint24(_rb(s, 0, 1_000_000)) | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        }
        if (feeMode == 2 || feeMode == 3) hook.setDynamic(key, uint24(_rb(s, 0, 1_000_000)));

        (uint160 sp,, uint24 protoFee, uint24 slotLp) = manager.getSlot0(id);
        uint24 effLp = staticFee;
        if (feeMode == 1 || feeMode == 3) effLp = hook.overrideFee() & ~LPFeeLibrary.OVERRIDE_FEE_FLAG;
        else if (feeMode == 2) effLp = slotLp;

        bool z = _rb(s, 0, 1) == 0;
        bool exactOut = _rb(s, 0, 3) == 0;
        int256 mag = int256((uint256(1) << _rb(s, 0, 100)) + _rb(s, 0, 1e9));
        int256 amt = exactOut ? mag : -mag;
        uint160 lim;
        {
            uint256 k = _rb(s, 0, 9);
            if (k < 6) {
                lim = z ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1;
            } else if (k < 9) {
                lim = z
                    ? uint160(_rb(s, TickMath.MIN_SQRT_PRICE + 1, sp > TickMath.MIN_SQRT_PRICE + 1 ? sp - 1 : sp))
                    : uint160(_rb(s, sp < TickMath.MAX_SQRT_PRICE - 1 ? sp + 1 : sp, TickMath.MAX_SQRT_PRICE - 1));
            } else {
                lim = uint160(_rb(s, TickMath.MIN_SQRT_PRICE - 1, TickMath.MAX_SQRT_PRICE)); // may be invalid
            }
        }
        if (protoFee != 0) st.withProtocolFee++;
        if (exactOut) st.exactOut++;
        st.swapsAttempted++;

        uint24 quoteFee = effLp;
        if (perturb == Perturb.FeePlusOne) quoteFee = effLp < LPFeeLibrary.MAX_LP_FEE ? effLp + 1 : effLp - 1;

        bool mOk;
        CurveMeter.Quote memory q;
        uint256 g0 = gasleft();
        try meter.quote{gas: METER_GAS}(manager, id, key.tickSpacing, z, amt, lim, quoteFee, UNCAPPED, UNCAPPED) returns (
            CurveMeter.Quote memory q_
        ) {
            mOk = true;
            q = q_;
        } catch {}
        uint256 used = g0 - gasleft();
        if (used > st.maxMeterGas) st.maxMeterGas = used;
        if (!mOk && used >= METER_GAS * 63 / 64 - 50_000) st.meterOutOfGas++;

        if (perturb == Perturb.ProtocolFeeChanged) {
            manager.setProtocolFee(key, protoFee == 0 ? uint24((500 << 12) | 500) : 0);
        } else if (perturb == Perturb.LiquidityAdded) {
            _addLiquidityAroundPrice(key);
        }

        bool pOk;
        BalanceDelta d;
        try executor.exec(key, SwapParams(z, amt, lim)) returns (BalanceDelta d_) {
            pOk = true;
            d = d_;
        } catch {}

        _classify(st, seed, mOk, pOk, q, d, z, amt);
    }

    function _addLiquidityAroundPrice(PoolKey memory key) internal {
        int24 ts = key.tickSpacing;
        (, int24 cur,,) = manager.getSlot0(key.toId());
        int24 minT = TickMath.minUsableTick(ts);
        int24 maxT = TickMath.maxUsableTick(ts);
        int256 lo = int256(_floor(cur, ts)) - int256(ts) * 10;
        int256 hi = lo + int256(ts) * 20;
        if (lo < minT) lo = minT;
        if (hi > maxT) hi = maxT;
        if (hi <= lo) return;
        uint256 liq = 1e18;
        uint128 maxPer = Pool.tickSpacingToMaxLiquidityPerTick(ts);
        if (liq > maxPer / 8) liq = maxPer / 8;
        try modifyLiquidityRouter.modifyLiquidity(
            key, ModifyLiquidityParams(int24(lo), int24(hi), int256(liq), bytes32(uint256(0xbeef))), ""
        ) {} catch {}
    }

    function _classify(
        Stats memory st,
        uint256 seed,
        bool mOk,
        bool pOk,
        CurveMeter.Quote memory q,
        BalanceDelta d,
        bool z,
        int256 amt
    ) internal pure {
        if (mOk && pOk) {
            st.compared++;
            uint256 d0 = _absDiff(q.amount0, d.amount0());
            uint256 d1 = _absDiff(q.amount1, d.amount1());
            uint256 dm = d0 > d1 ? d0 : d1;
            if (dm > st.maxAbsDiff) st.maxAbsDiff = dm;
            bool bad = dm != 0;
            if (q.fullFill) {
                st.fullFills++;
                // Full fill: the specified side equals amountSpecified exactly.
                int128 spec = (z == (amt < 0)) ? d.amount0() : d.amount1();
                if (int256(spec) != amt) bad = true;
            } else {
                st.partialFills++;
            }
            if (bad) {
                st.mismatches++;
                if (st.firstBadSeed == 0) st.firstBadSeed = seed;
            }
            if (q.steps > st.maxSteps) st.maxSteps = q.steps;
            if (q.crossings > 0) st.swapsWithCrossings++;
            st.totalCrossings += q.crossings;
            if (q.crossings > st.maxCrossings) st.maxCrossings = q.crossings;
        } else if (!mOk && !pOk) {
            st.bothRevert++;
        } else {
            if (mOk) st.pmOnlyRevert++;
            else st.meterOnlyRevert++;
            if (st.firstBadSeed == 0) st.firstBadSeed = seed;
        }
    }

    function _absDiff(int128 a, int128 b) internal pure returns (uint256) {
        return a > b ? uint256(int256(a) - int256(b)) : uint256(int256(b) - int256(a));
    }

    function _assertClean(Stats memory st) internal pure {
        assertEq(st.mismatches, 0, "amount mismatch");
        assertEq(st.pmOnlyRevert, 0, "PoolManager reverted where meter succeeded");
        assertEq(st.meterOnlyRevert, 0, "meter reverted where PoolManager succeeded");
    }

    function _log(Stats memory st) internal pure {
        console2.log("cases", st.cases);
        console2.log("swapsAttempted", st.swapsAttempted);
        console2.log("compared", st.compared);
        console2.log("mismatches", st.mismatches);
        console2.log("maxAbsDiff", st.maxAbsDiff);
        console2.log("bothRevert", st.bothRevert);
        console2.log("pmOnlyRevert", st.pmOnlyRevert);
        console2.log("meterOnlyRevert", st.meterOnlyRevert);
        console2.log("meterOutOfGas", st.meterOutOfGas);
        console2.log("fullFills", st.fullFills);
        console2.log("partialFills", st.partialFills);
        console2.log("exactOut", st.exactOut);
        console2.log("withProtocolFee", st.withProtocolFee);
        console2.log("dynamicFeeCases", st.dynamicFeeCases);
        console2.log("swapsWithCrossings", st.swapsWithCrossings);
        console2.log("totalCrossings", st.totalCrossings);
        console2.log("maxCrossings", st.maxCrossings);
        console2.log("maxSteps", st.maxSteps);
        console2.log("maxMeterGas", st.maxMeterGas);
        console2.log("positionsAdded", st.positionsAdded);
        console2.log("positionsFailed", st.positionsFailed);
        console2.log("firstBadSeed", st.firstBadSeed);
    }

    function _batch(uint256 base, uint256 n, Perturb perturb) internal returns (Stats memory st) {
        for (uint256 i; i < n; i++) {
            uint256 snap = vm.snapshotState();
            _runCase(uint256(keccak256(abi.encode(base, i))), st, perturb);
            vm.revertToState(snap);
        }
    }

    function _casesPerBatch() internal view returns (uint256) {
        bool deep = keccak256(bytes(vm.envOr("FOUNDRY_PROFILE", string("default")))) == keccak256("deep");
        return vm.envOr("ASSAY_DIFF_CASES", deep ? uint256(5000) : uint256(25));
    }

    function _campaign(uint256 base) internal {
        Stats memory st = _batch(base, _casesPerBatch(), Perturb.None);
        _log(st);
        _assertClean(st);
    }

    // ------------------------------------------------------------------
    // Random equivalence
    // ------------------------------------------------------------------

    /// forge-config: default.fuzz.runs = 64
    function testFuzz_equivalence(uint256 seed) public {
        Stats memory st;
        _runCase(seed, st, Perturb.None);
        _assertClean(st);
    }

    function test_campaign_00() public { _campaign(1000); }
    function test_campaign_01() public { _campaign(1001); }
    function test_campaign_02() public { _campaign(1002); }
    function test_campaign_03() public { _campaign(1003); }
    function test_campaign_04() public { _campaign(1004); }
    function test_campaign_05() public { _campaign(1005); }
    function test_campaign_06() public { _campaign(1006); }
    function test_campaign_07() public { _campaign(1007); }
    function test_campaign_08() public { _campaign(1008); }
    function test_campaign_09() public { _campaign(1009); }
    function test_campaign_10() public { _campaign(1010); }
    function test_campaign_11() public { _campaign(1011); }
    function test_campaign_12() public { _campaign(1012); }
    function test_campaign_13() public { _campaign(1013); }
    function test_campaign_14() public { _campaign(1014); }
    function test_campaign_15() public { _campaign(1015); }
    function test_campaign_16() public { _campaign(1016); }
    function test_campaign_17() public { _campaign(1017); }
    function test_campaign_18() public { _campaign(1018); }
    function test_campaign_19() public { _campaign(1019); }

    // ------------------------------------------------------------------
    // Negative controls: the suite must detect each perturbation
    // ------------------------------------------------------------------

    function _controlDetects(Perturb p) internal {
        Stats memory st = _batch(77, 150, p);
        _log(st);
        assertGt(st.mismatches + st.pmOnlyRevert + st.meterOnlyRevert, 0, "suite failed to detect perturbation");
    }

    function test_control_wrongLpFee() public { _controlDetects(Perturb.FeePlusOne); }
    function test_control_protocolFeeChangedAfterQuote() public { _controlDetects(Perturb.ProtocolFeeChanged); }
    function test_control_liquidityChangedAfterQuote() public { _controlDetects(Perturb.LiquidityAdded); }

    // ------------------------------------------------------------------
    // Deterministic cases
    // ------------------------------------------------------------------

    function _ranges3() internal pure returns (int24[] memory lo, int24[] memory hi) {
        lo = new int24[](3);
        hi = new int24[](3);
        (lo[0], hi[0]) = (-600, 600);
        (lo[1], hi[1]) = (-120, 60);
        (lo[2], hi[2]) = (0, 1200);
    }

    function _setupPool(PoolKey memory key, uint160 p0, uint128 liq, uint24 protocolFee) internal {
        manager.initialize(key, p0);
        if (protocolFee != 0) manager.setProtocolFee(key, protocolFee);
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        for (uint256 i; i < lo.length; i++) {
            modifyLiquidityRouter.modifyLiquidity(
                key, ModifyLiquidityParams(lo[i], hi[i], int256(uint256(liq)), bytes32(i)), ""
            );
        }
    }

    function _compare(PoolKey memory key, uint24 lpFee, bool z, int256 amt, uint160 lim)
        internal
        returns (CurveMeter.Quote memory q, BalanceDelta d)
    {
        q = meter.quote(manager, key.toId(), key.tickSpacing, z, amt, lim, lpFee, UNCAPPED, UNCAPPED);
        d = executor.exec(key, SwapParams(z, amt, lim));
        assertEq(q.amount0, d.amount0(), "amount0");
        assertEq(q.amount1, d.amount1(), "amount1");
    }

    function _staticKey(uint24 fee) internal view returns (PoolKey memory) {
        return PoolKey(currency0, currency1, fee, 60, IHooks(address(0)));
    }

    function _dynamicKey() internal view returns (PoolKey memory) {
        return PoolKey(currency0, currency1, LPFeeLibrary.DYNAMIC_FEE_FLAG, 60, IHooks(address(hook)));
    }

    function test_exactIn_zeroForOne_crossesTicks() public {
        PoolKey memory key = _staticKey(3000);
        _setupPool(key, SQRT_PRICE_1_1, 1e18, 0);
        (CurveMeter.Quote memory q,) = _compare(key, 3000, true, -2e16, MIN_PRICE_LIMIT);
        assertGt(q.crossings, 0);
        assertTrue(q.fullFill);
        assertEq(uint256(q.swapFee), 3000);
    }

    function test_exactOut_oneForZero_crossesTicks_withProtocolFee() public {
        PoolKey memory key = _staticKey(500);
        _setupPool(key, SQRT_PRICE_1_1, 1e18, (1000 << 12) | 250);
        (CurveMeter.Quote memory q, BalanceDelta d) = _compare(key, 500, false, 4e16, MAX_PRICE_LIMIT);
        assertGt(q.crossings, 0);
        assertTrue(q.fullFill);
        assertEq(d.amount0(), 4e16, "exact output delivered");
        // oneForZero uses the upper 12 bits: 1000 pips protocol fee combined with 500 LP fee.
        // 1000 + 500 - floor(1000 * 500 / 1e6) = 1500
        assertEq(uint256(q.swapFee), 1500);
    }

    function test_priceLimit_partialFill() public {
        PoolKey memory key = _staticKey(3000);
        _setupPool(key, SQRT_PRICE_1_1, 1e18, 0);
        (CurveMeter.Quote memory q,) = _compare(key, 3000, true, -1e30, TickMath.getSqrtPriceAtTick(-90));
        assertFalse(q.fullFill);
    }

    function test_liquidityExhausted_partialFill() public {
        PoolKey memory key = _staticKey(3000);
        _setupPool(key, SQRT_PRICE_1_1, 1e12, 0);
        (CurveMeter.Quote memory q,) = _compare(key, 3000, false, -1e30, MAX_PRICE_LIMIT);
        assertFalse(q.fullFill);
    }

    function test_dynamicOverride_withProtocolFee() public {
        hook.setOverride(uint24(12345) | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        PoolKey memory key = _dynamicKey();
        _setupPool(key, SQRT_PRICE_1_1, 1e18, (300 << 12) | 700);
        _compare(key, 12345, true, -3e17, MIN_PRICE_LIMIT);
    }

    function test_dynamicSlot0Fee() public {
        PoolKey memory key = _dynamicKey();
        _setupPool(key, SQRT_PRICE_1_1, 1e18, 0);
        hook.setDynamic(key, 4321);
        _compare(key, 4321, false, -2e17, MAX_PRICE_LIMIT);
    }

    function test_startOnInitializedTickBoundary() public {
        PoolKey memory key = _staticKey(3000);
        _setupPool(key, SQRT_PRICE_1_1, 1e18, 0);
        // Ends exactly on initialized tick -120; slot0.tick becomes -121.
        _compare(key, 3000, true, -1e30, TickMath.getSqrtPriceAtTick(-120));
        (uint160 sp, int24 t,,) = manager.getSlot0(key.toId());
        assertEq(sp, TickMath.getSqrtPriceAtTick(-120));
        assertEq(t, -121);
        _compare(key, 3000, false, -1e17, MAX_PRICE_LIMIT);
        _compare(key, 3000, true, -2e17, MIN_PRICE_LIMIT);
    }

    function test_fullFeeExactIn_yieldsZeroOutput() public {
        hook.setOverride(uint24(1_000_000) | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        PoolKey memory key = _dynamicKey();
        _setupPool(key, SQRT_PRICE_1_1, 1e18, 0);
        (CurveMeter.Quote memory q, BalanceDelta d) = _compare(key, 1_000_000, true, -1e15, MIN_PRICE_LIMIT);
        assertEq(d.amount1(), 0);
        assertEq(q.amount1, 0);
    }

    function test_fullFeeExactOut_revertsOnBothSides() public {
        hook.setOverride(uint24(1_000_000) | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        PoolKey memory key = _dynamicKey();
        _setupPool(key, SQRT_PRICE_1_1, 1e18, 0);
        vm.expectRevert(CurveMeter.InvalidFeeForExactOut.selector);
        meter.quote(manager, key.toId(), 60, true, 1e15, MIN_PRICE_LIMIT, 1_000_000, UNCAPPED, UNCAPPED);
        vm.expectRevert(Pool.InvalidFeeForExactOut.selector);
        executor.exec(key, SwapParams(true, 1e15, MIN_PRICE_LIMIT));
    }

    function test_noLiquidity_movesPriceToLimitWithZeroAmounts() public {
        PoolKey memory key = _staticKey(3000);
        manager.initialize(key, SQRT_PRICE_1_1);
        uint160 lim = TickMath.getSqrtPriceAtTick(-6000);
        (CurveMeter.Quote memory q,) = _compare(key, 3000, true, -1e18, lim);
        assertEq(q.amount0, 0);
        assertEq(q.amount1, 0);
        assertFalse(q.fullFill);
    }

    function test_quoteIsIndependentOfActualLpFeeWhenFeeSuppliedExplicitly() public {
        // The baseline uses the supplied fee (the hallmark maximum), not the pool's static fee.
        PoolKey memory key = _staticKey(3000);
        _setupPool(key, SQRT_PRICE_1_1, 1e18, 0);
        CurveMeter.Quote memory atPool =
            meter.quote(manager, key.toId(), 60, true, -2e16, MIN_PRICE_LIMIT, 3000, UNCAPPED, UNCAPPED);
        CurveMeter.Quote memory atMax =
            meter.quote(manager, key.toId(), 60, true, -2e16, MIN_PRICE_LIMIT, 10000, UNCAPPED, UNCAPPED);
        assertLt(atMax.amount1, atPool.amount1, "higher fee yields less output");
        assertEq(uint256(atMax.swapFee), 10000);
        assertTrue(atPool.fullFill && atMax.fullFill, "both full fills");
    }
}
