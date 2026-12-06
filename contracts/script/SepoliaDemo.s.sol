// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {PoolModifyLiquidityTest} from "v4-core/src/test/PoolModifyLiquidityTest.sol";
import {AssayRegistry} from "../src/registry/AssayRegistry.sol";
import {AssayRouter} from "../src/router/AssayRouter.sol";
import {BondVault} from "../src/vault/BondVault.sol";
import {IAssayRegistry} from "../src/interfaces/IAssayRegistry.sol";
import {AssayDeployment} from "./Deploy.s.sol";
import {AssayDemoHook} from "./demo/AssayDemoHook.sol";

/// @title Sepolia demonstration stack (M4.4)
/// @notice Gives a finished Assay deployment on Sepolia something to guard: two demo tokens, two `AssayDemoHook`s
///         (`steady`, which takes 10 bp, and `bait`, which takes nothing until its owner raises it to 75 bp), one pool
///         per hook on the pinned PoolManager with liquidity, and both hooks registered, bonded and activated by the
///         operator. Not part of the protocol deployment: the protocol contracts are only called, never changed.
///
///         Every contract is created through the deterministic CREATE2 deployer, and every step first reads the
///         chain and skips what is already done. A run that stops partway (a dropped or reverted transaction, too
///         little ETH) is finished by running the same command again; nothing is created twice.
///
///         Environment:
///         - `DEMO_OPERATOR` (required): the signing account. It owns both hooks, registers them, provides the
///           liquidity and pays the bonds.
///         - `DEMO_BOND` (optional, wei): per hook; default the vault's `MIN_BOND`.
///         - `DEMO_TRADERS` (optional, comma-separated): accounts that receive demo tokens. Anyone can also mint
///           them: the tokens are test tokens with an open `mint`.
///         - `DEMO_STEADY_LABEL`, `DEMO_BAIT_LABEL` (optional): default `steady` and `bait`.
///         - `DEMO_BAIT_SALT_START` (optional): where the bait hook's salt search starts, default 0. A suspended hook
///           cannot be bonded again, so a second violation demonstration needs a new bait hook: set this above the
///           manifest's `hooks.bait.salt` and choose a new `DEMO_BAIT_LABEL`. Everything else is reused.
///         - `DEPLOYMENT_FILE` (optional): the protocol manifest, default `deployments/sepolia.json`.
///         - `DEMO_FILE` (optional): output, default `deployments/sepolia-demo.json`.
///
///         0. read-only: `forge script script/SepoliaDemo.s.sol --sig "preflight()" --rpc-url $SEPOLIA_RPC_URL`
///         1. `forge script script/SepoliaDemo.s.sol --rpc-url $SEPOLIA_RPC_URL --account <name>
///            --sender $DEMO_OPERATOR --broadcast --slow`
///         2. read-only: `forge script script/SepoliaDemo.s.sol --sig "check()" --rpc-url $SEPOLIA_RPC_URL`
///         3. for the violation demonstration: the same as 1 with `--sig "raiseBait()"`, then a guarded swap through
///            `bait` from the console.
contract SepoliaDemo is Script {
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;

    uint160 internal constant HOOK_FLAGS = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
    uint160 internal constant SQRT_PRICE_1_1 = 79228162514264337593543950336;
    uint24 internal constant POOL_FEE = 3000;
    int24 internal constant TICK_SPACING = 60;
    uint256 internal constant STEADY_FEE_BPS = 10;
    uint256 internal constant BAIT_FEE_BPS = 0;
    uint256 internal constant RAISED_FEE_BPS = 75;
    uint256 internal constant OPERATOR_MINT = 1_000_000e18;
    uint256 internal constant TRADER_MINT = 10_000e18;
    bytes32 internal constant SALT_TOKEN_A = keccak256("assay.sepolia-demo.token-a");
    bytes32 internal constant SALT_TOKEN_B = keccak256("assay.sepolia-demo.token-b");
    bytes32 internal constant SALT_LIQUIDITY = keccak256("assay.sepolia-demo.liquidity-router");

    struct Config {
        address operator;
        uint256 bond;
        address[] traders;
        string steadyLabel;
        string baitLabel;
        uint256 baitSaltStart; // 0 normally; larger to create a new bait hook after the first was suspended
    }

    struct Protocol {
        address poolManager;
        address registry;
        address vault;
        address router;
        uint256 deploymentBlock;
    }

    struct Demo {
        address token0;
        address token1;
        address liquidityRouter;
        address steady;
        bytes32 steadySalt;
        address bait;
        bytes32 baitSalt;
    }

    error WrongChain(uint256 chainId);
    error NotReady(string reason);
    error LabelTaken(string label, address hook);

    // ------------------------------------------------------------------
    // Entry points
    // ------------------------------------------------------------------

    /// @notice Read-only. Checks the protocol deployment, the configuration and the labels, and returns the addresses
    ///         a run would use.
    function preflight() external view returns (Demo memory d) {
        Config memory c = _config();
        Protocol memory p = _protocol(_protocolFile());
        _preflight(c, p);
        d = plan(c, p);
    }

    function run() external returns (Demo memory) {
        return runWith(_config(), _protocolFile(), _demoFile());
    }

    /// @notice Raises `bait` to 75 bp; its hallmark allows at most 30 bp of extra cost. The next guarded swap through it records a violation.
    function raiseBait() external {
        Config memory c = _config();
        Demo memory d = plan(c, _protocol(_protocolFile()));
        if (d.bait.code.length == 0) revert NotReady("bait is not deployed: run the stack first");
        vm.startBroadcast(c.operator);
        AssayDemoHook(d.bait).setFeeBps(RAISED_FEE_BPS);
        vm.stopBroadcast();
    }

    /// @notice Read-only. Fails unless both hooks are deployed, registered by the operator and have a pool with
    ///         liquidity. Returns each hook's status (1 Registered, 2 Active, 3 Suspended) and fee.
    function check() external view returns (uint8 steadyStatus, uint256 steadyFee, uint8 baitStatus, uint256 baitFee) {
        Config memory c = _config();
        Protocol memory p = _protocol(_protocolFile());
        Demo memory d = plan(c, p);
        (steadyStatus, steadyFee) = _checkHook(p, c, d, d.steady, c.steadyLabel);
        (baitStatus, baitFee) = _checkHook(p, c, d, d.bait, c.baitLabel);
    }

    /// @notice The stack, with an explicit configuration and file paths (also used by the fork test).
    function runWith(Config memory c, string memory protocolFile, string memory demoFile)
        public
        returns (Demo memory d)
    {
        Protocol memory p = _protocol(protocolFile);
        _preflight(c, p); // read-only: a bad configuration fails before anything is signed
        d = plan(c, p);
        uint256 startBlock = block.number;

        vm.startBroadcast(c.operator);
        _create2(SALT_TOKEN_A, _tokenCode("Assay Demo Token A", "DEMA"));
        _create2(SALT_TOKEN_B, _tokenCode("Assay Demo Token B", "DEMB"));
        _create2(SALT_LIQUIDITY, _liquidityCode(p));
        _create2(d.steadySalt, _hookCode(p, c, STEADY_FEE_BPS));
        _create2(d.baitSalt, _hookCode(p, c, BAIT_FEE_BPS));

        _fund(d.token0, c.operator, OPERATOR_MINT);
        _fund(d.token1, c.operator, OPERATOR_MINT);
        _approve(d.token0, c.operator, d.liquidityRouter);
        _approve(d.token1, c.operator, d.liquidityRouter);
        _pool(p, d, d.steady);
        _pool(p, d, d.bait);

        _activate(p, c, d.steady, c.steadyLabel);
        _activate(p, c, d.bait, c.baitLabel);

        for (uint256 i; i < c.traders.length; ++i) {
            _fund(d.token0, c.traders[i], TRADER_MINT);
            _fund(d.token1, c.traders[i], TRADER_MINT);
        }
        vm.stopBroadcast();

        _write(c, p, d, startBlock, demoFile);
    }

    /// @notice The addresses a run creates or reuses. Deterministic: the same operator and PoolManager always give
    ///         the same addresses.
    function plan(Config memory c, Protocol memory p) public pure returns (Demo memory d) {
        address a = _predict(SALT_TOKEN_A, _tokenCode("Assay Demo Token A", "DEMA"));
        address b = _predict(SALT_TOKEN_B, _tokenCode("Assay Demo Token B", "DEMB"));
        (d.token0, d.token1) = a < b ? (a, b) : (b, a);
        d.liquidityRouter = _predict(SALT_LIQUIDITY, _liquidityCode(p));
        (d.steady, d.steadySalt) = _mineHook(_hookCode(p, c, STEADY_FEE_BPS), 0);
        (d.bait, d.baitSalt) = _mineHook(_hookCode(p, c, BAIT_FEE_BPS), c.baitSaltStart);
    }

    // ------------------------------------------------------------------
    // Checks
    // ------------------------------------------------------------------

    function _preflight(Config memory c, Protocol memory p) internal view {
        if (block.chainid != AssayDeployment.CHAIN_ID) revert WrongChain(block.chainid);
        if (p.poolManager != AssayDeployment.POOL_MANAGER) {
            revert NotReady("manifest PoolManager is not the pinned one");
        }
        if (p.poolManager.codehash != AssayDeployment.POOL_MANAGER_CODEHASH) revert NotReady("PoolManager code hash");
        if (CREATE2_FACTORY.code.length == 0) revert NotReady("no CREATE2 deployer on this chain");
        AssayRegistry registry = AssayRegistry(p.registry);
        if (p.registry.code.length == 0 || !registry.initialized()) revert NotReady("registry not initialized");
        if (registry.router() != p.router || address(registry.vault()) != p.vault) revert NotReady("registry wiring");
        if (address(AssayRouter(p.router).manager()) != p.poolManager) revert NotReady("router PoolManager");
        if (c.operator == address(0)) revert NotReady("DEMO_OPERATOR");
        if (c.bond < BondVault(payable(p.vault)).MIN_BOND()) revert NotReady("DEMO_BOND below the vault minimum");
        Demo memory d = plan(c, p);
        _labelFree(registry, c.steadyLabel, d.steady);
        _labelFree(registry, c.baitLabel, d.bait);
    }

    /// A label is usable if nobody holds it, or if it already belongs to the planned hook (a resumed run).
    function _labelFree(AssayRegistry registry, string memory label, address hook) internal view {
        address holder = registry.hookOfLabel(keccak256(bytes(label)));
        if (holder != address(0) && holder != hook) revert LabelTaken(label, holder);
    }

    function _checkHook(Protocol memory p, Config memory c, Demo memory d, address hook, string memory label)
        internal
        view
        returns (uint8 status, uint256 fee)
    {
        if (hook.code.length == 0) revert NotReady(string.concat(label, ": hook not deployed"));
        AssayRegistry registry = AssayRegistry(p.registry);
        if (registry.hookOfLabel(keccak256(bytes(label))) != hook) revert NotReady(string.concat(label, ": label"));
        if (registry.operatorOf(hook) != c.operator) revert NotReady(string.concat(label, ": operator"));
        PoolId id = _key(d, hook).toId();
        if (IPoolManager(p.poolManager).getLiquidity(id) == 0) revert NotReady(string.concat(label, ": no liquidity"));
        status = uint8(registry.statusOf(hook));
        fee = AssayDemoHook(hook).feeBps();
    }

    // ------------------------------------------------------------------
    // Steps (each skips what is already done)
    // ------------------------------------------------------------------

    function _create2(bytes32 salt, bytes memory initCode) internal {
        address target = _predict(salt, initCode);
        if (target.code.length > 0) return;
        (bool ok,) = CREATE2_FACTORY.call(abi.encodePacked(salt, initCode));
        require(ok && target.code.length > 0, "SepoliaDemo: CREATE2 deployment failed");
    }

    function _fund(address token, address to, uint256 amount) internal {
        uint256 balance = MockERC20(token).balanceOf(to);
        if (balance < amount) MockERC20(token).mint(to, amount - balance);
    }

    function _approve(address token, address owner, address spender) internal {
        if (MockERC20(token).allowance(owner, spender) < type(uint128).max) {
            MockERC20(token).approve(spender, type(uint256).max);
        }
    }

    function _pool(Protocol memory p, Demo memory d, address hook) internal {
        PoolKey memory k = _key(d, hook);
        IPoolManager manager = IPoolManager(p.poolManager);
        (uint160 price,,,) = manager.getSlot0(k.toId());
        if (price == 0) manager.initialize(k, SQRT_PRICE_1_1);
        if (manager.getLiquidity(k.toId()) == 0) {
            PoolModifyLiquidityTest router = PoolModifyLiquidityTest(d.liquidityRouter);
            router.modifyLiquidity(k, ModifyLiquidityParams(-60_000, 60_000, 1e21, 0), "");
            router.modifyLiquidity(k, ModifyLiquidityParams(-600, 600, 1e21, bytes32(uint256(1))), "");
        }
    }

    function _activate(Protocol memory p, Config memory c, address hook, string memory label) internal {
        AssayRegistry registry = AssayRegistry(p.registry);
        BondVault vault = BondVault(payable(p.vault));
        IAssayRegistry.Status status = registry.statusOf(hook);
        if (status == IAssayRegistry.Status.None) {
            registry.register(label, hook, IAssayRegistry.Hallmark(POOL_FEE, 30, 30, 0), address(0));
            status = IAssayRegistry.Status.Registered;
        }
        // Active, Suspended or Revoked: nothing left to do (a suspended hook's bond is frozen, not missing).
        if (status != IAssayRegistry.Status.Registered) return;
        if (!vault.isBonded(hook)) vault.bond{value: c.bond}(hook);
        registry.activate(hook);
    }

    // ------------------------------------------------------------------
    // Addresses and init code
    // ------------------------------------------------------------------

    function _predict(bytes32 salt, bytes memory initCode) internal pure returns (address) {
        return address(
            uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), CREATE2_FACTORY, salt, keccak256(initCode)))))
        );
    }

    /// Searches salts from `start` for an address whose low 14 bits are exactly the hook's permissions.
    ///      One buffer is reused for every candidate: allocating per iteration runs out of memory (about 16,000
    ///      candidates are expected).
    function _mineHook(bytes memory initCode, uint256 start) internal pure returns (address hook, bytes32 salt) {
        bytes memory buf = abi.encodePacked(bytes1(0xff), CREATE2_FACTORY, bytes32(0), keccak256(initCode));
        for (uint256 i = start;; ++i) {
            salt = bytes32(i);
            assembly ("memory-safe") {
                mstore(add(buf, 53), salt) // 32 (length) + 1 (0xff) + 20 (factory)
            }
            hook = address(uint160(uint256(keccak256(buf))));
            if (uint160(hook) & Hooks.ALL_HOOK_MASK == HOOK_FLAGS) return (hook, salt);
        }
    }

    function _tokenCode(string memory name, string memory symbol) internal pure returns (bytes memory) {
        return abi.encodePacked(type(MockERC20).creationCode, abi.encode(name, symbol, uint8(18)));
    }

    function _liquidityCode(Protocol memory p) internal pure returns (bytes memory) {
        return abi.encodePacked(type(PoolModifyLiquidityTest).creationCode, abi.encode(p.poolManager));
    }

    function _hookCode(Protocol memory p, Config memory c, uint256 feeBps) internal pure returns (bytes memory) {
        return abi.encodePacked(type(AssayDemoHook).creationCode, abi.encode(p.poolManager, c.operator, feeBps));
    }

    function _key(Demo memory d, address hook) internal pure returns (PoolKey memory) {
        return PoolKey(Currency.wrap(d.token0), Currency.wrap(d.token1), POOL_FEE, TICK_SPACING, IHooks(hook));
    }

    // ------------------------------------------------------------------
    // Configuration and files
    // ------------------------------------------------------------------

    function _config() internal view returns (Config memory c) {
        c.operator = vm.envAddress("DEMO_OPERATOR");
        c.bond = vm.envOr("DEMO_BOND", uint256(0));
        c.traders = vm.envOr("DEMO_TRADERS", ",", new address[](0));
        c.steadyLabel = vm.envOr("DEMO_STEADY_LABEL", string("steady"));
        c.baitLabel = vm.envOr("DEMO_BAIT_LABEL", string("bait"));
        c.baitSaltStart = vm.envOr("DEMO_BAIT_SALT_START", uint256(0));
        if (c.bond == 0) c.bond = BondVault(payable(_protocol(_protocolFile()).vault)).MIN_BOND();
    }

    function _protocolFile() internal view returns (string memory) {
        return vm.envOr("DEPLOYMENT_FILE", string("deployments/sepolia.json"));
    }

    function _demoFile() internal view returns (string memory) {
        return vm.envOr("DEMO_FILE", string("deployments/sepolia-demo.json"));
    }

    /// Reads the protocol manifest written by `Deploy.s.sol`; refuses one that has not finished phase 2.
    function _protocol(string memory file) internal view returns (Protocol memory p) {
        string memory j = vm.readFile(file);
        if (keccak256(bytes(vm.parseJsonString(j, ".stage"))) != keccak256("registered")) {
            revert NotReady("protocol manifest stage is not registered");
        }
        if (vm.parseJsonUint(j, ".chainId") != block.chainid) {
            revert NotReady("protocol manifest is for another chain");
        }
        p.poolManager = vm.parseJsonAddress(j, ".poolManager");
        p.registry = vm.parseJsonAddress(j, ".contracts.registry");
        p.vault = vm.parseJsonAddress(j, ".contracts.vault");
        p.router = vm.parseJsonAddress(j, ".contracts.router");
        p.deploymentBlock = vm.parseJsonUint(j, ".deploymentBlock");
    }

    function _write(Config memory c, Protocol memory p, Demo memory d, uint256 startBlock, string memory file)
        internal
    {
        string memory s = "steady";
        vm.serializeString(s, "label", c.steadyLabel);
        vm.serializeBytes32(s, "salt", d.steadySalt);
        vm.serializeUint(s, "feeBps", AssayDemoHook(d.steady).feeBps());
        vm.serializeBytes32(s, "poolId", PoolId.unwrap(_key(d, d.steady).toId()));
        string memory steady = vm.serializeAddress(s, "address", d.steady);

        string memory b = "bait";
        vm.serializeString(b, "label", c.baitLabel);
        vm.serializeBytes32(b, "salt", d.baitSalt);
        vm.serializeUint(b, "feeBps", AssayDemoHook(d.bait).feeBps());
        vm.serializeBytes32(b, "poolId", PoolId.unwrap(_key(d, d.bait).toId()));
        string memory bait = vm.serializeAddress(b, "address", d.bait);

        string memory h = "hooks";
        vm.serializeString(h, "steady", steady);
        string memory hooks = vm.serializeString(h, "bait", bait);

        string memory t = "tokens";
        vm.serializeAddress(t, "token0", d.token0);
        string memory tokens = vm.serializeAddress(t, "token1", d.token1);

        string memory m = "demo";
        vm.serializeUint(m, "chainId", block.chainid);
        vm.serializeAddress(m, "operator", c.operator);
        vm.serializeUint(m, "bondPerHook", c.bond);
        vm.serializeUint(m, "startBlock", startBlock);
        vm.serializeUint(m, "protocolDeploymentBlock", p.deploymentBlock);
        vm.serializeAddress(m, "registry", p.registry);
        vm.serializeAddress(m, "liquidityRouter", d.liquidityRouter);
        vm.serializeString(m, "tokens", tokens);
        string memory out = vm.serializeString(m, "hooks", hooks);
        vm.writeJson(out, file);
        console2.log("Demo manifest written to", file);
    }
}
