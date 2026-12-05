// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {console2} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayResolver} from "../../src/registry/AssayResolver.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {IENSv2Registry} from "../../src/interfaces/IENSv2Registry.sol";
import {SepoliaPoolManager} from "./SepoliaPoolManager.sol";
import {OwnedBaitHook} from "../fixtures/hooks/OwnedBaitHook.sol";

interface IETHRegistrar {
    function commit(bytes32) external;
    function register(string calldata, address, bytes32, address, address, uint64, address, bytes32)
        external
        returns (uint256);
    function makeCommitment(string calldata, address, bytes32, address, address, uint64, bytes32)
        external
        pure
        returns (bytes32);
    function isAvailable(string calldata) external view returns (bool);
    function MIN_COMMITMENT_AGE() external view returns (uint64);
}

interface IETHRegistryLive {
    function getSubregistry(string calldata) external view returns (address);
    function getResolver(string calldata) external view returns (address);
    function setSubregistry(uint256, address) external;
    function setResolver(uint256, address) external;
    function getTokenId(uint256) external view returns (uint256);
    function ownerOf(uint256) external view returns (address);
    function grantRoles(uint256 anyId, uint256 roleBitmap, address account) external returns (bool);
    function unsafeTransfer(address to, uint256 tokenId, bytes calldata data) external;
}

struct RenewData {
    string label;
    uint64 duration;
    bytes32 referrer;
}

interface IETHRenewer {
    function renew(RenewData calldata rd, address paymentToken) external;
    function GRACE_PERIOD() external view returns (uint64);
}

interface IUniversalResolverV2 {
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory, address);
    function findResolver(bytes memory name) external view returns (address, bytes32, uint256);
}

interface IUniversalHelper {
    function findParentRegistry(bytes calldata name) external view returns (address);
    function findCanonicalName(address registry) external view returns (bytes memory);
}

struct Grant {
    address account;
    uint256 roleBitmap;
}

interface IPermissionedResolverLive {
    function initialize(Grant[] calldata grants, bytes[] calldata calls) external;
    function grantSetterRoles(bytes calldata setter, address account) external returns (bool);
    function setText(bytes calldata name, string calldata key, string calldata value) external;
}

interface IMintable {
    function mint(address, uint256) external;
    function approve(address, uint256) external returns (bool);
}

/// @notice A resolver anyone can set on a name they own, impersonating Assay records (always "active").
contract ImpersonatingResolver {
    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == 0x9061b923 || id == 0x59d1d43c || id == 0x3b3b57de;
    }

    function resolve(bytes calldata, bytes calldata data) external pure returns (bytes memory) {
        if (bytes4(data[:4]) == 0x3b3b57de) return abi.encode(address(0xbad));
        (, string memory key) = abi.decode(data[4:], (bytes32, string));
        if (keccak256(bytes(key)) == keccak256("assay.status")) return abi.encode("active");
        if (keccak256(bytes(key)) == keccak256("assay.guardable")) return abi.encode("true");
        return abi.encode("");
    }
}

/// @title ENSv2 integration on a Sepolia fork (M3.1, M3.3)
/// @notice Production `AssayRegistry`, `AssayResolver`, `BondVault` and `AssayRouter`, the deployed Sepolia
///         PoolManager, and the live ENSv2 set from docs/DEPLOYMENTS.md: `ETHRegistrar`, `.eth` registry, Universal
///         Resolver, `UniversalHelper` and the `PermissionedResolver` implementation. Every record is read through
///         the Universal Resolver, as a client would. Nothing is sent to the network.
/// @dev Needs SEPOLIA_RPC_URL; skipped otherwise. Block: SEPOLIA_FORK_BLOCK, default 12265490 (the G3 block).
///      `SEPOLIA_RPC_URL=https://ethereum-sepolia-rpc.publicnode.com forge test --mp test/fork/AssayEns.fork.t.sol`
contract AssayEnsForkTest is SepoliaPoolManager {
    IETHRegistrar internal constant REGISTRAR = IETHRegistrar(0xf633e7FC17e2bbE0D0965D18ec1821dcB754a3d3);
    IETHRegistryLive internal constant ETH_REGISTRY = IETHRegistryLive(0xD4eBcbBdF463C9c45784603Db0dDD499BC44A8B4);
    IUniversalResolverV2 internal constant UR = IUniversalResolverV2(0xeEeEEEeE14D718C2B47D9923Deab1335E144EeEe);
    IUniversalHelper internal constant HELPER = IUniversalHelper(0xd453e5Bdb62CC3beA84341B1e306319C8Ffd7DFe);
    address internal constant USDC = 0x240b0316Df57887DBBE58b586508b19e633a14aa;
    address internal constant ROOT_REGISTRY = 0xB458D6a3a77919449d03e7A6903C26827c1eC43f;
    address internal constant PERMISSIONED_RESOLVER_IMPL = 0x115eb53F0c60696633855F90b138178Fb40b2b2C;

    bytes4 internal constant ADDR = 0x3b3b57de;
    bytes4 internal constant TEXT = 0x59d1d43c;
    bytes4 internal constant DATA = 0xecbfada3;
    uint64 internal constant PARENT_DURATION = 365 days;
    uint160 internal constant AFTER_DELTA = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    AssayRegistry internal registry;
    AssayResolver internal resolver;
    BondVault internal vault;
    AssayRouter internal router;
    IPermissionedResolverLive internal review;

    address internal operator = makeAddr("operator");
    address internal trader = makeAddr("trader");
    address internal stranger = makeAddr("stranger");
    address internal reviewer = makeAddr("reviewer");

    string internal parent;
    uint256 internal t; // current time; tracked here because block.timestamp is not re-read after vm.warp (via_ir)
    OwnedBaitHook internal hook;
    PoolKey internal hookKey;

    function setUp() public {
        if (bytes(vm.envOr("SEPOLIA_RPC_URL", string(""))).length == 0) {
            vm.skip(true);
            return;
        }
        _useDeployedPoolManager();
        t = block.timestamp;
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();

        Grant[] memory grants = new Grant[](1);
        grants[0] = Grant(address(this), (uint256(1) << 4) << 128); // ROLE_SET_TEXT_ADMIN at the root (G3)
        review = IPermissionedResolverLive(
            address(
                new ERC1967Proxy(
                    PERMISSIONED_RESOLVER_IMPL,
                    abi.encodeCall(IPermissionedResolverLive.initialize, (grants, new bytes[](0)))
                )
            )
        );
        review.grantSetterRoles(
            abi.encodeCall(IPermissionedResolverLive.setText, ("", "assay.review.r1", "")), reviewer
        );

        registry = new AssayRegistry(address(ETH_REGISTRY));
        vault = new BondVault(registry, 0.05 ether);
        router = new AssayRouter(manager, registry, 256, 64);
        resolver = new AssayResolver(registry, IENSv2Registry(ROOT_REGISTRY), address(review));
        parent = _freeLabel("assaym3x");
        registry.initialize(parent, address(resolver), address(router), address(vault));
        _register2LD(parent, address(registry), address(registry), address(resolver));

        hook = OwnedBaitHook(
            payable(_deployHook("OwnedBaitHook.sol:OwnedBaitHook", abi.encode(manager, operator), AFTER_DELTA, 0xE1))
        );
        hookKey = _pool(address(hook));
        MockERC20(Currency.unwrap(currency0)).mint(trader, 1e30);
        vm.prank(trader);
        MockERC20(Currency.unwrap(currency0)).approve(address(router), type(uint256).max);
        vm.deal(operator, 100 ether);
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    function _freeLabel(string memory prefix) internal view returns (string memory label) {
        for (uint256 i; i < 50; i++) {
            label = string.concat(prefix, vm.toString(i));
            if (REGISTRAR.isAvailable(label)) return label;
        }
        revert("no free label");
    }

    function _register2LD(string memory label, address owner, address subregistry, address res) internal {
        IMintable(USDC).mint(address(this), 1e15 * 1e6); // covers the premium on a just-released name
        IMintable(USDC).approve(address(REGISTRAR), type(uint256).max);
        bytes32 secret = keccak256(abi.encode(label, "m3"));
        REGISTRAR.commit(REGISTRAR.makeCommitment(label, owner, secret, subregistry, res, PARENT_DURATION, bytes32(0)));
        t += REGISTRAR.MIN_COMMITMENT_AGE() + 1;
        vm.warp(t);
        REGISTRAR.register(label, owner, secret, subregistry, res, PARENT_DURATION, USDC, bytes32(0));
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
    }

    function _swap(int256 amount) internal returns (IAssayRouter.Outcome o) {
        IAssayRouter.GuardedSwap memory p = IAssayRouter.GuardedSwap({
            key: hookKey,
            zeroForOne: true,
            amountSpecified: amount,
            sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1,
            limitAmount: 0,
            recipient: trader,
            deadline: t + 365 days,
            hookData: "",
            reporter: address(0)
        });
        vm.prank(trader);
        (o,,,) = router.swap(p);
    }

    function _dns(string memory a, string memory b) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(a).length), a, uint8(bytes(b).length), b, uint8(0));
    }

    function _hookName(string memory label) internal view returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(label).length), label, _dns(parent, "eth"));
    }

    function _node(bytes memory name) internal pure returns (bytes32) {
        return _nodeAt(name, 0);
    }

    function _nodeAt(bytes memory name, uint256 off) internal pure returns (bytes32) {
        uint256 len = uint8(name[off]);
        if (len == 0) return bytes32(0);
        bytes memory label = new bytes(len);
        for (uint256 i; i < len; i++) {
            label[i] = name[off + 1 + i];
        }
        return keccak256(abi.encodePacked(_nodeAt(name, off + 1 + len), keccak256(label)));
    }

    /// Text record through the live Universal Resolver.
    function _text(bytes memory name, string memory key) internal view returns (string memory) {
        (bytes memory r,) = UR.resolve(name, abi.encodeWithSelector(TEXT, _node(name), key));
        return abi.decode(r, (string));
    }

    function _addr(bytes memory name) internal view returns (address) {
        (bytes memory r,) = UR.resolve(name, abi.encodeWithSelector(ADDR, _node(name)));
        return abi.decode(r, (address));
    }

    function _data(bytes memory name, string memory key) internal view returns (bytes memory) {
        (bytes memory r,) = UR.resolve(name, abi.encodeWithSelector(DATA, _node(name), key));
        return abi.decode(r, (bytes));
    }

    /// The hook name is served by AssayResolver itself (offset 0), never by an ancestor (D-007, I-12).
    function _assertExactResolver(bytes memory name) internal view {
        (address found,, uint256 offset) = UR.findResolver(name);
        assertEq(found, address(resolver), "resolver");
        assertEq(offset, 0, "served by the name's own resolver, not an ancestor");
    }

    function _register(string memory label) internal {
        vm.prank(operator);
        registry.register(label, address(hook), IAssayRegistry.Hallmark(3000, 10, 10, 0), address(0));
    }

    function _bondAndActivate() internal {
        vm.startPrank(operator);
        vault.bond{value: 1 ether}(address(hook));
        registry.activate(address(hook));
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // Namespace and identity
    // ------------------------------------------------------------------

    function test_namespaceWiring_onLiveEns() public view {
        assertEq(IENSv2Registry(ROOT_REGISTRY).getSubregistry("eth"), address(ETH_REGISTRY), "root routes eth");
        assertEq(ETH_REGISTRY.getSubregistry(parent), address(registry), "subregistry");
        assertEq(ETH_REGISTRY.getResolver(parent), address(resolver), "parent resolver");
        uint256 tokenId = ETH_REGISTRY.getTokenId(uint256(keccak256(bytes(parent))));
        assertEq(ETH_REGISTRY.ownerOf(tokenId), address(registry), "parent token held by the registry (D-009)");
        assertEq(
            keccak256(HELPER.findCanonicalName(address(registry))), keccak256(_dns(parent, "eth")), "canonical name"
        );
        assertEq(_text(_dns(parent, "eth"), "description"), "Assay hook namespace");
        assertEq(_text(_dns(parent, "eth"), "assay.status"), "");
    }

    /// Full lifecycle with every transition read through the Universal Resolver; the violation is a real measured
    /// violation recorded by the production router on the deployed PoolManager.
    function test_lifecycle_throughUniversalResolver() public {
        _register("bait");
        bytes memory n = _hookName("bait");
        _assertExactResolver(n);
        assertEq(_addr(n), address(hook));
        assertEq(_text(n, "assay.status"), "registered");
        assertEq(_text(n, "assay.hallmark"), "");
        assertEq(_text(n, "assay.operator"), vm.toLowercase(vm.toString(operator)));
        assertEq(HELPER.findParentRegistry(n), address(registry));
        (address ch, IAssayRegistry.Status cs) = resolver.canonicalHook(n);
        assertEq(ch, address(hook));
        assertEq(uint8(cs), uint8(IAssayRegistry.Status.Registered));

        // Active.
        _bondAndActivate();
        assertEq(_text(n, "assay.status"), "active");
        assertEq(_text(n, "assay.hallmark"), "v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=10");
        assertEq(abi.decode(_data(n, "assay.hallmark"), (IAssayRegistry.Hallmark)).maxExtraBps0to1, 10);
        assertEq(_text(n, "assay.guardable"), "true");
        assertEq(_text(n, "assay.bond"), "1000000000000000000");

        // Honest swap: nothing changes.
        hook.setFeeBps(5);
        assertEq(uint8(_swap(-1e18)), uint8(IAssayRouter.Outcome.Executed));
        assertEq(_text(n, "assay.status"), "active");

        // Measured violation through the production router: the very next read shows it.
        hook.setFeeBps(50);
        assertEq(uint8(_swap(-1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
        _assertExactResolver(n);
        assertEq(_addr(n), address(hook), "identity still resolves");
        assertEq(_text(n, "assay.status"), "suspended");
        assertEq(_text(n, "assay.hallmark"), "");
        assertEq(_data(n, "assay.hallmark").length, 0);
        assertEq(_text(n, "assay.guardable"), "false");
        assertEq(_text(n, "assay.strikes"), "1");
        assertEq(_text(n, "assay.bond"), "0");

        // Reinstated: registered until a fresh bond and activation.
        t += 2 days;
        vm.warp(t);
        vault.settle(address(hook));
        vm.prank(operator);
        registry.reinstate(address(hook));
        assertEq(_text(n, "assay.status"), "registered");
        _bondAndActivate();
        assertEq(_text(n, "assay.status"), "active");

        // Retired: revoked forever, still resolving to the same hook from the same resolver.
        vm.prank(operator);
        registry.retire(address(hook));
        _assertExactResolver(n);
        assertEq(_text(n, "assay.status"), "revoked");
        assertEq(_text(n, "assay.revocation"), "retired");
        assertEq(_text(n, "assay.hallmark"), "");
        assertEq(_addr(n), address(hook));
    }

    function test_revokedByViolations_throughUniversalResolver() public {
        _register("bait");
        bytes memory n = _hookName("bait");
        hook.setFeeBps(50);
        for (uint256 i; i < 3; i++) {
            _bondAndActivate();
            assertEq(uint8(_swap(-1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
            t += 2 days;
            vm.warp(t);
            vault.settle(address(hook));
            if (i < 2) {
                vm.prank(operator);
                registry.reinstate(address(hook));
            }
        }
        _assertExactResolver(n);
        assertEq(_text(n, "assay.status"), "revoked");
        assertEq(_text(n, "assay.revocation"), "violations");
        assertEq(_text(n, "assay.strikes"), "3");
        // The label can never name another hook.
        address other = _deployHook("OwnedBaitHook.sol:OwnedBaitHook", abi.encode(manager, stranger), AFTER_DELTA, 0xE2);
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.LabelTaken.selector);
        registry.register("bait", other, IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));
        assertEq(_addr(n), address(hook));
    }

    // ------------------------------------------------------------------
    // Fallback, fake names and impersonation
    // ------------------------------------------------------------------

    /// Unbound siblings and deeper names fall back to the parent's resolver (AssayResolver) and get no Assay records.
    function test_parentFallback_givesNothing() public {
        _register("bait");
        _bondAndActivate();
        bytes[2] memory names = [_hookName("nohook"), abi.encodePacked(uint8(1), "x", _hookName("bait"))];
        for (uint256 i; i < 2; i++) {
            (address found,, uint256 offset) = UR.findResolver(names[i]);
            assertEq(found, address(resolver));
            assertGt(offset, 0, "served by an ancestor");
            assertEq(_text(names[i], "assay.status"), "");
            assertEq(_text(names[i], "assay.hallmark"), "");
            assertEq(_text(names[i], "assay.guardable"), "");
            assertEq(_addr(names[i]), address(0));
            (address ch,) = resolver.canonicalHook(names[i]);
            assertEq(ch, address(0));
        }
    }

    /// A name outside the Assay namespace with an impersonating resolver returns "active", and a name outside it that
    /// uses the real AssayResolver returns nothing. Neither passes the canonical checks.
    function test_impersonation_isDetected() public {
        _register("bait");
        _bondAndActivate();
        string memory fakeParent = _freeLabel("assaym3fake");
        _register2LD(fakeParent, stranger, address(0), address(new ImpersonatingResolver()));
        bytes memory forged = abi.encodePacked(uint8(4), "bait", _dns(fakeParent, "eth"));
        assertEq(_text(forged, "assay.status"), "active", "impersonated record");
        assertEq(_addr(forged), address(0xbad));
        (address ch,) = resolver.canonicalHook(forged);
        assertEq(ch, address(0), "on-chain canonical check rejects it");
        assertTrue(HELPER.findParentRegistry(forged) != address(registry), "client canonical check rejects it");

        // The real resolver set on an unrelated name serves nothing there.
        string memory borrowed = _freeLabel("assaym3borrow");
        _register2LD(borrowed, stranger, address(0), address(resolver));
        bytes memory b = abi.encodePacked(uint8(4), "bait", _dns(borrowed, "eth"));
        assertEq(_text(b, "assay.status"), "");
        assertEq(_addr(b), address(0));
        assertEq(_text(_dns(borrowed, "eth"), "assay.status"), "");
    }

    /// An unregistered hook cannot be presented as registered: no name resolves to it, and a hook outside the v1
    /// permission scope (D-023) never gets a name.
    function test_unregisteredHook_hasNoName() public {
        address custom = _deployHook(
            "OwnedBaitHook.sol:OwnedBaitHook",
            abi.encode(manager, operator),
            Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG,
            0xE3
        );
        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAssayRegistry.UnsupportedHookPermissions.selector, Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
            )
        );
        registry.register("custom", custom, IAssayRegistry.Hallmark(3000, 10, 10, 0), address(0));
        bytes memory n = _hookName("custom");
        assertEq(_addr(n), address(0));
        assertEq(_text(n, "assay.status"), "");
        assertEq(registry.getResolver("custom"), address(0));
    }

    // ------------------------------------------------------------------
    // Unauthorized changes
    // ------------------------------------------------------------------

    /// Nobody, including the deployer, the operator and a stranger, can change the parent's subregistry or resolver:
    /// the registry holds the token and has no function that calls the `.eth` registry (I-14).
    function test_parentWiring_cannotBeChanged() public {
        uint256 tokenId = ETH_REGISTRY.getTokenId(uint256(keccak256(bytes(parent))));
        address[3] memory callers = [address(this), operator, stranger];
        for (uint256 i; i < 3; i++) {
            vm.startPrank(callers[i]);
            vm.expectRevert();
            ETH_REGISTRY.setSubregistry(tokenId, stranger);
            vm.expectRevert();
            ETH_REGISTRY.setResolver(tokenId, stranger);
            vm.stopPrank();
        }
        assertEq(ETH_REGISTRY.getSubregistry(parent), address(registry));
        assertEq(ETH_REGISTRY.getResolver(parent), address(resolver));
    }

    function test_unauthorizedNameClaims_refused() public {
        _register("bait");
        address strangers =
            _deployHook("OwnedBaitHook.sol:OwnedBaitHook", abi.encode(manager, stranger), AFTER_DELTA, 0xE4);
        // Not a namer of the hook.
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotNamer.selector);
        registry.register("mine", strangers, IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));
        // Label already bound.
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.LabelTaken.selector);
        registry.register("bait", strangers, IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));
        // Hook already named.
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.HookAlreadyRegistered.selector);
        registry.register("bait2", address(hook), IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));
        assertEq(_addr(_hookName("mine")), address(0));
        assertEq(_addr(_hookName("bait2")), address(0));
        assertEq(_addr(_hookName("bait")), address(hook));
    }

    /// Reviewer records arrive through AssayResolver from the live PermissionedResolver. A review-resolver role on a
    /// protected key changes nothing: protocol records are computed, never read from another resolver.
    function test_reviewResolver_forwarding_and_protectedKeys() public {
        _register("bait");
        _bondAndActivate();
        bytes memory n = _hookName("bait");
        vm.prank(reviewer);
        review.setText(n, "assay.review.r1", "pass:static-analysis@v1");
        assertEq(_text(n, "assay.review.r1"), "pass:static-analysis@v1", "UR -> AssayResolver -> review resolver");
        vm.prank(reviewer);
        vm.expectRevert();
        review.setText(n, "assay.review.r2", "forged");
        vm.prank(operator);
        vm.expectRevert();
        review.setText(n, "assay.review.r1", "operator-forged");

        // Even a role on `assay.status` in the review resolver cannot affect what Assay reports.
        address rogue = makeAddr("rogue");
        review.grantSetterRoles(abi.encodeCall(IPermissionedResolverLive.setText, ("", "assay.status", "")), rogue);
        hook.setFeeBps(50);
        assertEq(uint8(_swap(-1e18)), uint8(IAssayRouter.Outcome.ViolationRecorded));
        vm.prank(rogue);
        review.setText(n, "assay.status", "active");
        assertEq(_text(n, "assay.status"), "suspended");
    }

    // ------------------------------------------------------------------
    // Parent expiry (Q-002)
    // ------------------------------------------------------------------

    /// After the parent name expires, the canonical check stops vouching for any hook name, and if someone else
    /// registers the label, their records are never canonical. Renewal itself is milestone M3.4.
    function test_parentExpiry_canonicalCheckFailsClosed() public {
        _register("bait");
        _bondAndActivate();
        bytes memory n = _hookName("bait");
        (address ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(hook));

        t += PARENT_DURATION + 1;
        vm.warp(t);
        address sub = ETH_REGISTRY.getSubregistry(parent);
        console2.log("subregistry of the expired parent:", sub);
        (ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(0), "expired parent: not canonical");
        try UR.resolve(n, abi.encodeWithSelector(TEXT, _node(n), "assay.status")) returns (bytes memory r, address) {
            console2.log("UR after expiry returned assay.status:", abi.decode(r, (string)));
        } catch {
            console2.log("UR after expiry: resolution reverted");
        }

        // Step forward until the label can be registered again (grace period), then let a stranger take it.
        uint256 waited;
        while (!REGISTRAR.isAvailable(parent) && waited < 400 days) {
            waited += 1 days;
            t += 1 days;
            vm.warp(t);
        }
        console2.log("days after expiry until the label was available again:", waited / 1 days);
        assertTrue(REGISTRAR.isAvailable(parent), "label never became available");
        _register2LD(parent, stranger, address(0), address(new ImpersonatingResolver()));
        assertEq(_text(n, "assay.status"), "active", "the new owner can serve anything");
        (ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(0), "never canonical");
        assertTrue(HELPER.findParentRegistry(n) != address(registry), "client check rejects it too");
    }

    // ------------------------------------------------------------------
    // Parent ownership and renewal (Q-002, D-025)
    // ------------------------------------------------------------------

    function _waitUntilAvailable() internal {
        uint256 waited;
        while (!REGISTRAR.isAvailable(parent) && waited < 400 days) {
            waited += 1 days;
            t += 1 days;
            vm.warp(t);
        }
        assertTrue(REGISTRAR.isAvailable(parent), "label never became available");
    }

    function _parentOwner() internal view returns (address) {
        return ETH_REGISTRY.ownerOf(ETH_REGISTRY.getTokenId(uint256(keccak256(bytes(parent)))));
    }

    /// Review finding R-01: after the parent is lost, a new owner can point it at the Assay registry and resolver.
    /// Records are then still computed by Assay, but the new owner can change the routing at any moment, so the name
    /// must not be reported as canonical.
    function test_R01_parentRoutedToAssayByAnotherOwner_notCanonical() public {
        _register("bait");
        _bondAndActivate();
        bytes memory n = _hookName("bait");
        t += PARENT_DURATION;
        vm.warp(t);
        _waitUntilAvailable();
        _register2LD(parent, stranger, address(registry), address(resolver));
        assertEq(_parentOwner(), stranger);
        assertEq(ETH_REGISTRY.getSubregistry(parent), address(registry));
        assertEq(_text(n, "assay.status"), "active", "records still computed by Assay");
        (address ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(0), "Assay no longer controls the parent");
    }

    /// Independent review IR-05, on the live registry: after release, a stranger registers the parent to itself routed
    /// to Assay, grants ROLE_SET_RESOLVER to an accomplice, and moves the token into the registry with
    /// `unsafeTransfer` (which skips the only-assignee check and moves only the sender's roles). The registry then
    /// owns the parent, but the accomplice can still re-route it, so it is not canonical.
    function test_IR05_transferredInWithLeftoverRole_notCanonical() public {
        _register("bait");
        bytes memory n = _hookName("bait");
        t += PARENT_DURATION;
        vm.warp(t);
        _waitUntilAvailable();
        _register2LD(parent, stranger, address(registry), address(resolver));
        address accomplice = makeAddr("accomplice");
        uint256 labelId = uint256(keccak256(bytes(parent)));
        vm.startPrank(stranger);
        ETH_REGISTRY.grantRoles(ETH_REGISTRY.getTokenId(labelId), 1 << 24, accomplice); // ROLE_SET_RESOLVER
        ETH_REGISTRY.unsafeTransfer(address(registry), ETH_REGISTRY.getTokenId(labelId), "");
        vm.stopPrank();
        assertEq(_parentOwner(), address(registry), "the registry owns the parent again");
        assertEq(_addr(n), address(hook), "and names resolve through Assay");
        (address ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(0), "but another account can re-route it");

        // The leftover role is real: the accomplice re-points the parent.
        address evil = address(new ImpersonatingResolver());
        uint256 tokenId = ETH_REGISTRY.getTokenId(labelId);
        vm.prank(accomplice);
        ETH_REGISTRY.setResolver(tokenId, evil);
        assertEq(ETH_REGISTRY.getResolver(parent), evil);
    }

    /// Independent review IR-02 and IR-03, on the live PermissionedResolver: a reviewer's write on the root name (the
    /// default record) is never served for a hook, and a long review on the hook's own record passes the forwarding
    /// caps through the proxy and the Universal Resolver.
    function test_IR02_IR03_liveReviewResolver_defaultRecordAndLongValue() public {
        _register("bait");
        bytes memory n = _hookName("bait");
        vm.prank(reviewer);
        review.setText(hex"00", "assay.review.r1", "pass");
        assertEq(_text(n, "assay.review.r1"), "", "default record not served");

        bytes memory long = new bytes(3900);
        for (uint256 i; i < long.length; i++) {
            long[i] = "a";
        }
        vm.prank(reviewer);
        review.setText(n, "assay.review.r1", string(long));
        assertEq(_text(n, "assay.review.r1"), string(long), "3,900 bytes from storage behind the proxy");
    }

    /// Anyone can renew the parent through the live registrar, paying the fee; ownership and wiring are unchanged.
    function test_renewal_permissionless_keepsOwnershipAndWiring() public {
        _register("bait");
        bytes memory n = _hookName("bait");
        IMintable(USDC).mint(stranger, 1_000e6);
        vm.startPrank(stranger);
        IMintable(USDC).approve(address(REGISTRAR), type(uint256).max);
        IETHRenewer(address(REGISTRAR)).renew(RenewData(parent, 365 days, bytes32(0)), USDC);
        vm.stopPrank();
        assertEq(_parentOwner(), address(registry));
        // A year after the original expiry the namespace still resolves.
        t += PARENT_DURATION + 300 days;
        vm.warp(t);
        assertEq(ETH_REGISTRY.getSubregistry(parent), address(registry));
        assertEq(_addr(n), address(hook));
        (address ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(hook));
    }

    /// Recovery inside the grace period: names stop resolving at expiry, and a renewal by anyone restores them with
    /// the same owner and wiring.
    function test_renewal_inGrace_restoresNamespace() public {
        _register("bait");
        bytes memory n = _hookName("bait");
        assertEq(IETHRenewer(address(REGISTRAR)).GRACE_PERIOD(), 28 days);
        t += PARENT_DURATION + 27 days;
        vm.warp(t);
        (address ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(0), "expired: not canonical");
        assertFalse(REGISTRAR.isAvailable(parent), "still in grace");
        IMintable(USDC).mint(stranger, 1_000e6);
        vm.startPrank(stranger);
        IMintable(USDC).approve(address(REGISTRAR), type(uint256).max);
        IETHRenewer(address(REGISTRAR)).renew(RenewData(parent, 365 days, bytes32(0)), USDC);
        vm.stopPrank();
        assertEq(_parentOwner(), address(registry));
        assertEq(ETH_REGISTRY.getSubregistry(parent), address(registry));
        assertEq(_addr(n), address(hook));
        (ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(hook), "restored");
    }

    /// Recovery after release, if nobody else took the label: anyone can register it again with the registry as owner
    /// and the same wiring, which restores every hook name (the registry accepts the token from the .eth registry).
    function test_recovery_afterRelease_reRegisterToRegistry() public {
        _register("bait");
        bytes memory n = _hookName("bait");
        t += PARENT_DURATION;
        vm.warp(t);
        _waitUntilAvailable();
        vm.prank(stranger);
        this.registerFor(parent, address(registry), address(registry), address(resolver));
        assertEq(_parentOwner(), address(registry));
        assertEq(_addr(n), address(hook));
        (address ch,) = resolver.canonicalHook(n);
        assertEq(ch, address(hook));
    }

    /// External entry so a test can register from a different caller context.
    function registerFor(string calldata label, address owner, address sub, address res) external {
        _register2LD(label, owner, sub, res);
    }
}

