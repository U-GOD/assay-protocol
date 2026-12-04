// SPDX-License-Identifier: BUSL-1.1
// DISPOSABLE G1 SPIKE: differential test of CurveMeterSpike vs a real v4 PoolManager swap.
pragma solidity 0.8.26;

import {Test, console2} from "forge-std/Test.sol";
import {Deployers} from "v4-core/test/utils/Deployers.sol";
import {CurrencySettler} from "v4-core/test/utils/CurrencySettler.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {LPFeeLibrary} from "v4-core/src/libraries/LPFeeLibrary.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {Pool} from "v4-core/src/libraries/Pool.sol";
import {BaseTestHooks} from "v4-core/src/test/BaseTestHooks.sol";
import {CurveMeterSpike} from "../src/CurveMeterSpike.sol";

/// Hook that only sets fees: beforeSwap returns an (optional) override, no deltas.
contract FeeHook is BaseTestHooks {
    IPoolManager immutable manager;
    uint24 public overrideFee; // 0 = no override, else fee | OVERRIDE_FEE_FLAG
    constructor(IPoolManager m) { manager = m; }
    function setOverride(uint24 f) external { overrideFee = f; }
    function setDynamic(PoolKey calldata key, uint24 f) external { manager.updateDynamicLPFee(key, f); }
    function beforeSwap(address, PoolKey calldata, SwapParams calldata, bytes calldata)
        external view override returns (bytes4, BeforeSwapDelta, uint24)
    {
        return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, overrideFee);
    }
}

/// Minimal executor: unlock -> PoolManager.swap -> settle/take. Returns exactly the swap's BalanceDelta.
contract Executor is IUnlockCallback {
    using CurrencySettler for Currency;
    IPoolManager immutable manager;
    constructor(IPoolManager m) { manager = m; }
    function exec(PoolKey calldata key, SwapParams calldata p) external returns (BalanceDelta d) {
        d = abi.decode(manager.unlock(abi.encode(key, p)), (BalanceDelta));
    }
    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        require(msg.sender == address(manager));
        (PoolKey memory key, SwapParams memory p) = abi.decode(data, (PoolKey, SwapParams));
        BalanceDelta d = manager.swap(key, p, "");
        _resolve(key.currency0, d.amount0());
        _resolve(key.currency1, d.amount1());
        return abi.encode(d);
    }
    function _resolve(Currency c, int128 a) private {
        if (a < 0) c.settle(manager, address(this), uint256(uint128(-a)), false);
        else if (a > 0) c.take(manager, address(this), uint256(uint128(a)), false);
    }
}

contract MeterHarness {
    function quote(IPoolManager m, PoolId id, int24 ts, bool z, int256 amt, uint160 lim, uint24 fee)
        external view returns (CurveMeterSpike.Result memory)
    {
        return CurveMeterSpike.quote(m, id, ts, z, amt, lim, fee, 0);
    }
    uint8 public mutation;
    function setMutation(uint8 m_) external { mutation = m_; }
    function quoteMut(IPoolManager m, PoolId id, int24 ts, bool z, int256 amt, uint160 lim, uint24 fee)
        external view returns (CurveMeterSpike.Result memory)
    {
        return CurveMeterSpike.quoteM(m, id, ts, z, amt, lim, fee, 0, mutation);
    }
}

contract G1EquivalenceTest is Test, Deployers {
    using StateLibrary for IPoolManager;

    FeeHook hook;
    Executor executor;
    MeterHarness meter;
    uint256 meterGas = 30_000_000;

    struct Stats {
        uint256 cases;
        uint256 swapsAttempted;
        uint256 compared; // both succeeded and amounts compared
        uint256 mismatches; // compared but amounts differ
        uint256 maxAbsDiff;
        uint256 bothRevert;
        uint256 pmOnlyRevert; // meter succeeded, PoolManager reverted
        uint256 meterOnlyRevert; // meter reverted, PoolManager succeeded
        uint256 fullFills;
        uint256 partialFills;
        uint256 exactOut;
        uint256 withProtocolFee;
        uint256 dynamicFee;
        uint256 maxCrossings;
        uint256 totalCrossings;
        uint256 swapsWithCrossings;
        uint256 positionsAdded;
        uint256 positionsFailed;
        uint256 firstBadSeed;
        uint256 maxMeterGas;
        uint256 meterOutOfGas;
        uint256 maxSteps;
        uint256 stepsOver100;
    }

    function setUp() public {
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();
        manager.setProtocolFeeController(address(this));
        address hookAddr = address(uint160(Hooks.BEFORE_SWAP_FLAG) | (uint160(0xA55A) << 144));
        deployCodeTo("G1Equivalence.t.sol:FeeHook", abi.encode(manager), hookAddr);
        hook = FeeHook(hookAddr);
        executor = new Executor(manager);
        MockERC20(Currency.unwrap(currency0)).mint(address(executor), 2 ** 250);
        MockERC20(Currency.unwrap(currency1)).mint(address(executor), 2 ** 250);
        meter = new MeterHarness();
    }

    // ---------------- PRNG helpers ----------------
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

    // ---------------- one randomized case ----------------
    function _runCase(uint256 seed, Stats memory st) internal {
        uint256[1] memory s = [seed];
        st.cases++;

        int24 ts;
        {
            uint256 k = _rb(s, 0, 9);
            ts = k == 0 ? int24(1) : k == 1 ? int24(10) : k == 2 ? int24(60) : k == 3 ? int24(200)
                : k == 4 ? int24(32767) : int24(int256(_rb(s, 1, 2000)));
        }
        uint256 feeMode = _rb(s, 0, 3); // 0 static, 1 dyn override, 2 dyn slot0, 3 dyn slot0 + override
        uint24 staticFee;
        {
            uint256 k = _rb(s, 0, 7);
            staticFee = k == 0 ? 0 : k == 1 ? 100 : k == 2 ? 500 : k == 3 ? 3000 : k == 4 ? 10000
                : k == 5 ? 1_000_000 : uint24(_rb(s, 0, 1_000_000));
        }
        PoolKey memory key = PoolKey(currency0, currency1, staticFee, ts, IHooks(address(0)));
        if (feeMode != 0) {
            key.fee = LPFeeLibrary.DYNAMIC_FEE_FLAG;
            key.hooks = IHooks(address(hook));
            st.dynamicFee++;
        }

        // initial price
        uint160 p0;
        {
            int24 t = _rb(s, 0, 2) == 0
                ? int24(_ri(s, TickMath.MIN_TICK + 1, TickMath.MAX_TICK - 2))
                : int24(_ri(s, -20000, 20000));
            p0 = TickMath.getSqrtPriceAtTick(t);
            if (_rb(s, 0, 2) != 0) {
                uint160 p1 = TickMath.getSqrtPriceAtTick(t + 1);
                p0 = p0 + uint160(_r(s) % (p1 - p0));
            }
        }
        manager.initialize(key, p0);
        PoolId id = key.toId();

        if (_rb(s, 0, 4) >= 2) {
            uint24 a = uint24(_rb(s, 0, 3) == 0 ? 1000 : _rb(s, 0, 1000));
            uint24 b = uint24(_rb(s, 0, 3) == 0 ? 1000 : _rb(s, 0, 1000));
            manager.setProtocolFee(key, (b << 12) | a);
        }

        // liquidity positions
        {
            (, int24 cur,,) = manager.getSlot0(id);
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
                try modifyLiquidityRouter.modifyLiquidity(
                    key, ModifyLiquidityParams(lo, hi, int256(liq), bytes32(i)), ""
                ) {
                    st.positionsAdded++;
                } catch {
                    st.positionsFailed++;
                }
            }
        }

        // sequence of swaps, each compared against the meter on the state right before it
        uint256 nSwaps = _rb(s, 1, 4);
        for (uint256 j; j < nSwaps; j++) {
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

            bool mOk;
            CurveMeterSpike.Result memory mr;
            uint256 g0 = gasleft();
            try meter.quoteMut{gas: meterGas}(manager, id, ts, z, amt, lim, effLp) returns (CurveMeterSpike.Result memory r_) {
                mOk = true;
                mr = r_;
            } catch {}
            uint256 used = g0 - gasleft();
            if (used > st.maxMeterGas) st.maxMeterGas = used;
            if (!mOk && used >= meterGas * 63 / 64 - 50_000) st.meterOutOfGas++;

            bool pOk;
            BalanceDelta d;
            try executor.exec(key, SwapParams(z, amt, lim)) returns (BalanceDelta d_) {
                pOk = true;
                d = d_;
            } catch {}

            if (mOk && pOk) {
                st.compared++;
                uint256 d0 = _absDiff(mr.amount0, d.amount0());
                uint256 d1 = _absDiff(mr.amount1, d.amount1());
                uint256 dm = d0 > d1 ? d0 : d1;
                if (dm > st.maxAbsDiff) st.maxAbsDiff = dm;
                if (dm != 0) {
                    st.mismatches++;
                    if (st.firstBadSeed == 0) st.firstBadSeed = seed;
                }
                if (mr.fullFill) st.fullFills++; else st.partialFills++;
                // full fill => specified side equals amountSpecified exactly
                if (mr.fullFill) {
                    int128 spec = (z == (amt < 0)) ? d.amount0() : d.amount1();
                    if (int256(spec) != amt) {
                        st.mismatches++;
                        if (st.firstBadSeed == 0) st.firstBadSeed = seed;
                    }
                }
                if (mr.steps > st.maxSteps) st.maxSteps = mr.steps;
                if (mr.steps > 100) st.stepsOver100++;
                if (mr.crossings > 0) st.swapsWithCrossings++;
                st.totalCrossings += mr.crossings;
                if (mr.crossings > st.maxCrossings) st.maxCrossings = mr.crossings;
            } else if (!mOk && !pOk) {
                st.bothRevert++;
            } else if (mOk) {
                st.pmOnlyRevert++;
                if (st.firstBadSeed == 0) st.firstBadSeed = seed;
            } else {
                st.meterOnlyRevert++;
                if (st.firstBadSeed == 0) st.firstBadSeed = seed;
            }
        }
    }

    function _absDiff(int128 a, int128 b) internal pure returns (uint256) {
        return a > b ? uint256(int256(a) - int256(b)) : uint256(int256(b) - int256(a));
    }

    function _assertClean(Stats memory st) internal pure {
        require(st.mismatches == 0, "amount mismatch");
        require(st.pmOnlyRevert == 0, "PoolManager reverted where meter succeeded");
        require(st.meterOnlyRevert == 0, "meter reverted where PoolManager succeeded");
    }

    // ---------- fuzz entry point: one random case per run ----------
    function testFuzz_equivalence(uint256 seed) public {
        Stats memory st;
        _runCase(seed, st);
        _assertClean(st);
    }

    // ---------- batch runner with aggregated statistics ----------
    function _batch(uint256 base, uint256 n) internal {
        Stats memory st;
        for (uint256 i; i < n; i++) {
            uint256 snap = vm.snapshotState();
            _runCase(uint256(keccak256(abi.encode(base, i))), st);
            vm.revertToState(snap);
        }
        console2.log("cases", st.cases);
        console2.log("swapsAttempted", st.swapsAttempted);
        console2.log("compared", st.compared);
        console2.log("mismatches", st.mismatches);
        console2.log("maxAbsDiff", st.maxAbsDiff);
        console2.log("bothRevert", st.bothRevert);
        console2.log("pmOnlyRevert", st.pmOnlyRevert);
        console2.log("meterOnlyRevert", st.meterOnlyRevert);
        console2.log("fullFills", st.fullFills);
        console2.log("partialFills", st.partialFills);
        console2.log("exactOut", st.exactOut);
        console2.log("withProtocolFee", st.withProtocolFee);
        console2.log("dynamicFeeCases", st.dynamicFee);
        console2.log("swapsWithCrossings", st.swapsWithCrossings);
        console2.log("totalCrossings", st.totalCrossings);
        console2.log("maxCrossings", st.maxCrossings);
        console2.log("positionsAdded", st.positionsAdded);
        console2.log("positionsFailed", st.positionsFailed);
        console2.log("firstBadSeed", st.firstBadSeed);
        console2.log("maxMeterGas", st.maxMeterGas);
        console2.log("meterOutOfGas", st.meterOutOfGas);
        console2.log("maxSteps", st.maxSteps);
        console2.log("stepsOver100", st.stepsOver100);
        _assertClean(st);
    }

    function test_batch_smoke() public { _batch(1, 200); }
    function test_batch_smoke_unboundedGas() public { meterGas = 4_000_000_000; _batch(1, 200); }

    // ---------- 100k-case campaign: 20 batches x 5000 cases ----------
    function test_campaign_00() public { meterGas = 4_000_000_000; _batch(1000, 5000); }
    function test_campaign_01() public { meterGas = 4_000_000_000; _batch(1001, 5000); }
    function test_campaign_02() public { meterGas = 4_000_000_000; _batch(1002, 5000); }
    function test_campaign_03() public { meterGas = 4_000_000_000; _batch(1003, 5000); }
    function test_campaign_04() public { meterGas = 4_000_000_000; _batch(1004, 5000); }
    function test_campaign_05() public { meterGas = 4_000_000_000; _batch(1005, 5000); }
    function test_campaign_06() public { meterGas = 4_000_000_000; _batch(1006, 5000); }
    function test_campaign_07() public { meterGas = 4_000_000_000; _batch(1007, 5000); }
    function test_campaign_08() public { meterGas = 4_000_000_000; _batch(1008, 5000); }
    function test_campaign_09() public { meterGas = 4_000_000_000; _batch(1009, 5000); }
    function test_campaign_10() public { meterGas = 4_000_000_000; _batch(1010, 5000); }
    function test_campaign_11() public { meterGas = 4_000_000_000; _batch(1011, 5000); }
    function test_campaign_12() public { meterGas = 4_000_000_000; _batch(1012, 5000); }
    function test_campaign_13() public { meterGas = 4_000_000_000; _batch(1013, 5000); }
    function test_campaign_14() public { meterGas = 4_000_000_000; _batch(1014, 5000); }
    function test_campaign_15() public { meterGas = 4_000_000_000; _batch(1015, 5000); }
    function test_campaign_16() public { meterGas = 4_000_000_000; _batch(1016, 5000); }
    function test_campaign_17() public { meterGas = 4_000_000_000; _batch(1017, 5000); }
    function test_campaign_18() public { meterGas = 4_000_000_000; _batch(1018, 5000); }
    function test_campaign_19() public { meterGas = 4_000_000_000; _batch(1019, 5000); }

    // ---------- negative controls: a deliberately wrong meter MUST be detected ----------
    function _controlDetects(uint8 m) internal {
        meter.setMutation(m);
        Stats memory st;
        for (uint256 i; i < 300; i++) {
            uint256 snap = vm.snapshotState();
            meter.setMutation(m);
            _runCase(uint256(keccak256(abi.encode(77, i))), st);
            vm.revertToState(snap);
        }
        console2.log("mutation", m);
        console2.log("  compared", st.compared);
        console2.log("  mismatches", st.mismatches);
        console2.log("  maxAbsDiff", st.maxAbsDiff);
        console2.log("  pmOnlyRevert", st.pmOnlyRevert);
        console2.log("  meterOnlyRevert", st.meterOnlyRevert);
        assertGt(st.mismatches + st.pmOnlyRevert + st.meterOnlyRevert, 0, "harness failed to detect mutation");
    }
    function test_control_ignoreProtocolFee() public { _controlDetects(1); }
    function test_control_skipLiquidityNet() public { _controlDetects(2); }
    function test_control_wrongBoundaryTick() public { _controlDetects(3); }

    // ---------- deterministic cases ----------
    function _det(PoolKey memory key, uint160 p0, int24[] memory lo, int24[] memory hi, uint128 liq, bool z, int256 amt, uint160 lim, uint24 pf)
        internal returns (CurveMeterSpike.Result memory mr, BalanceDelta d)
    {
        manager.initialize(key, p0);
        if (pf != 0) manager.setProtocolFee(key, pf);
        for (uint256 i; i < lo.length; i++) {
            modifyLiquidityRouter.modifyLiquidity(key, ModifyLiquidityParams(lo[i], hi[i], int256(uint256(liq)), bytes32(i)), "");
        }
        mr = meter.quote(manager, key.toId(), key.tickSpacing, z, amt, lim, key.fee == LPFeeLibrary.DYNAMIC_FEE_FLAG ? hook.overrideFee() & ~LPFeeLibrary.OVERRIDE_FEE_FLAG : key.fee);
        d = executor.exec(key, SwapParams(z, amt, lim));
        assertEq(mr.amount0, d.amount0(), "amount0");
        assertEq(mr.amount1, d.amount1(), "amount1");
    }
    function _ranges3() internal pure returns (int24[] memory lo, int24[] memory hi) {
        lo = new int24[](3); hi = new int24[](3);
        lo[0] = -600; hi[0] = 600; lo[1] = -120; hi[1] = 60; lo[2] = 0; hi[2] = 1200;
    }
    function test_det_exactIn_zeroForOne_crossings() public {
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        (CurveMeterSpike.Result memory r,) = _det(PoolKey(currency0, currency1, 3000, 60, IHooks(address(0))), SQRT_PRICE_1_1, lo, hi, 1e18, true, -5e17, MIN_PRICE_LIMIT, 0);
        assertGt(r.crossings, 0);
    }
    function test_det_exactOut_oneForZero_crossings_protocolFee() public {
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        (CurveMeterSpike.Result memory r,) = _det(PoolKey(currency0, currency1, 500, 60, IHooks(address(0))), SQRT_PRICE_1_1, lo, hi, 1e18, false, 4e16, MAX_PRICE_LIMIT, (1000 << 12) | 250);
        assertGt(r.crossings, 0);
        assertTrue(r.fullFill);
    }
    function test_det_priceLimit_partialFill() public {
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        (CurveMeterSpike.Result memory r,) = _det(PoolKey(currency0, currency1, 3000, 60, IHooks(address(0))), SQRT_PRICE_1_1, lo, hi, 1e18, true, -1e30, TickMath.getSqrtPriceAtTick(-90), 0);
        assertFalse(r.fullFill);
    }
    function test_det_liquidityExhausted_partialFill() public {
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        (CurveMeterSpike.Result memory r,) = _det(PoolKey(currency0, currency1, 3000, 60, IHooks(address(0))), SQRT_PRICE_1_1, lo, hi, 1e12, false, -1e30, MAX_PRICE_LIMIT, 0);
        assertFalse(r.fullFill);
    }
    function test_det_dynamicOverride_withProtocolFee() public {
        hook.setOverride(uint24(12345) | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        _det(PoolKey(currency0, currency1, LPFeeLibrary.DYNAMIC_FEE_FLAG, 60, IHooks(address(hook))), SQRT_PRICE_1_1, lo, hi, 1e18, true, -3e17, MIN_PRICE_LIMIT, (300 << 12) | 700);
    }
    function test_det_startOnTickBoundaryAfterSwap() public {
        PoolKey memory key = PoolKey(currency0, currency1, 3000, 60, IHooks(address(0)));
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        _det(key, SQRT_PRICE_1_1, lo, hi, 1e18, true, -1e30, TickMath.getSqrtPriceAtTick(-120), 0); // ends exactly on initialized tick -120
        (uint160 sp, int24 t,,) = manager.getSlot0(key.toId());
        assertEq(sp, TickMath.getSqrtPriceAtTick(-120)); assertEq(t, -121);
        CurveMeterSpike.Result memory r = meter.quote(manager, key.toId(), 60, false, -1e17, MAX_PRICE_LIMIT, 3000);
        BalanceDelta d = executor.exec(key, SwapParams(false, -1e17, MAX_PRICE_LIMIT));
        assertEq(r.amount0, d.amount0()); assertEq(r.amount1, d.amount1());
        r = meter.quote(manager, key.toId(), 60, true, -2e17, MIN_PRICE_LIMIT, 3000);
        d = executor.exec(key, SwapParams(true, -2e17, MIN_PRICE_LIMIT));
        assertEq(r.amount0, d.amount0()); assertEq(r.amount1, d.amount1());
    }
    function test_det_fee100pct_exactIn_and_exactOutReverts() public {
        hook.setOverride(uint24(1_000_000) | LPFeeLibrary.OVERRIDE_FEE_FLAG);
        PoolKey memory key = PoolKey(currency0, currency1, LPFeeLibrary.DYNAMIC_FEE_FLAG, 60, IHooks(address(hook)));
        (int24[] memory lo, int24[] memory hi) = _ranges3();
        (CurveMeterSpike.Result memory r, BalanceDelta d) = _det(key, SQRT_PRICE_1_1, lo, hi, 1e18, true, -1e15, MIN_PRICE_LIMIT, 0);
        assertEq(d.amount1(), 0); assertEq(r.amount1, 0);
        vm.expectRevert();
        meter.quote(manager, key.toId(), 60, true, 1e15, MIN_PRICE_LIMIT, 1_000_000);
        vm.expectRevert();
        executor.exec(key, SwapParams(true, 1e15, MIN_PRICE_LIMIT));
    }
}
