// SPDX-License-Identifier: MIT
// DISPOSABLE G3 SPIKE: runs against a FORK of Ethereum Sepolia (no live deployment).
pragma solidity 0.8.26;

import {Test, console2} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {AssayRegistrySpike} from "../src/AssayRegistrySpike.sol";
import {
    AssayResolverSpike, FakeAssayResolver, OwnableHookStub, NamerHookStub, PlainHookStub, NameLib
} from "../src/AssayResolverSpike.sol";

interface IETHRegistrar {
    function commit(bytes32) external;
    function register(string calldata, address, bytes32, address, address, uint64, address, bytes32) external returns (uint256);
    function makeCommitment(string calldata, address, bytes32, address, address, uint64, bytes32) external pure returns (bytes32);
    function isAvailable(string calldata) external view returns (bool);
    function MIN_COMMITMENT_AGE() external view returns (uint64);
}
interface IPermReg {
    function getSubregistry(string calldata) external view returns (address);
    function getResolver(string calldata) external view returns (address);
    function setSubregistry(uint256, address) external;
    function setResolver(uint256, address) external;
    function getTokenId(uint256) external view returns (uint256);
    function ownerOf(uint256) external view returns (address);
}
interface IURv2 {
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory, address);
    function findResolver(bytes memory name) external view returns (address, bytes32, uint256);
    function reverse(bytes calldata lookupAddress, uint256 coinType) external view returns (string memory, address, address);
}
interface IUniversalHelper {
    function findParentRegistry(bytes calldata name) external view returns (address);
    function findCanonicalName(address registry) external view returns (bytes memory);
    function findExactRegistry(bytes calldata name) external view returns (address);
}
struct Grant { address account; uint256 roleBitmap; }
interface IPermissionedResolverLive {
    function initialize(Grant[] calldata grants, bytes[] calldata calls) external;
    function grantSetterRoles(bytes calldata setter, address account) external returns (bool);
    function setText(bytes calldata name, string calldata key, string calldata value) external;
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory);
}
interface IMintable { function mint(address, uint256) external; function approve(address, uint256) external returns (bool); }
interface IRevAdapter { function claim(address account, address resolver) external returns (bytes32); }
interface IDefRevAdapter { function setName(address account, string calldata name) external; }

contract G3ForkTest is Test {
    IETHRegistrar constant REGISTRAR = IETHRegistrar(0xf633e7FC17e2bbE0D0965D18ec1821dcB754a3d3);
    IPermReg constant ETH_REGISTRY = IPermReg(0xD4eBcbBdF463C9c45784603Db0dDD499BC44A8B4);
    IURv2 constant URV2 = IURv2(0xeEeEEEeE14D718C2B47D9923Deab1335E144EeEe);
    IUniversalHelper constant HELPER = IUniversalHelper(0xd453e5Bdb62CC3beA84341B1e306319C8Ffd7DFe);
    address constant USDC = 0x240b0316Df57887DBBE58b586508b19e633a14aa;
    IRevAdapter constant REV_ADAPTER = IRevAdapter(0x56Bce5E727FAa9D237341Bb5B9E8a03D5919779d);
    IDefRevAdapter constant DEF_REV_ADAPTER = IDefRevAdapter(0x36f97328e843e37520cbF530e9402791c2754066);

    bytes4 constant TEXT = 0x59d1d43c;
    bytes4 constant ADDR = 0x3b3b57de;
    bytes4 constant DATA = bytes4(keccak256("data(bytes32,string)"));

    address operator = makeAddr("operator");
    address router = makeAddr("routerStandIn");
    address stranger = makeAddr("stranger");

    AssayRegistrySpike reg;
    AssayResolverSpike res;
    string parentLabel;

    // ---------------- helpers ----------------
    function _dns2(string memory a, string memory b) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(a).length), a, uint8(bytes(b).length), b, uint8(0));
    }
    function _dns3(string memory a, string memory b, string memory c) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(a).length), a, _dns2(b, c));
    }
    function _text(bytes memory name, string memory key) internal view returns (string memory) {
        (bytes memory r,) = URV2.resolve(name, abi.encodeWithSelector(TEXT, NameLib.namehash(name, 0), key));
        return abi.decode(r, (string));
    }
    function _addr(bytes memory name) internal view returns (address) {
        (bytes memory r,) = URV2.resolve(name, abi.encodeWithSelector(ADDR, NameLib.namehash(name, 0)));
        return abi.decode(r, (address));
    }
    function _data(bytes memory name, string memory key) internal view returns (bytes memory) {
        (bytes memory r,) = URV2.resolve(name, abi.encodeWithSelector(DATA, NameLib.namehash(name, 0), key));
        return abi.decode(r, (bytes));
    }

    function _register2LD(string memory label, address owner, address subregistry, address resolver) internal {
        assertTrue(REGISTRAR.isAvailable(label), "label not available on fork");
        IMintable(USDC).mint(address(this), 1_000_000e6);
        IMintable(USDC).approve(address(REGISTRAR), type(uint256).max);
        bytes32 secret = keccak256(abi.encode(label, "g3"));
        bytes32 c = REGISTRAR.makeCommitment(label, owner, secret, subregistry, resolver, 365 days, bytes32(0));
        REGISTRAR.commit(c);
        vm.warp(block.timestamp + REGISTRAR.MIN_COMMITMENT_AGE() + 1);
        REGISTRAR.register(label, owner, secret, subregistry, resolver, 365 days, USDC, bytes32(0));
    }

    /// Deploys the Assay spike namespace "<label>.eth": the parent token is OWNED BY the Assay registry itself.
    function _deployAssay(string memory label, bool nullVariant, address parentResolverOverride) internal {
        parentLabel = label;
        reg = new AssayRegistrySpike(address(ETH_REGISTRY));
        res = new AssayResolverSpike(reg);
        reg.initialize(label, address(res), router, nullVariant);
        res.setParentNode(NameLib.namehash(_dns2(label, "eth"), 0));
        address parentResolver = parentResolverOverride == address(0) ? address(res) : parentResolverOverride;
        _register2LD(label, address(reg), address(reg), parentResolver);
    }

    function _hallmark(uint24 fee, uint16 a, uint16 b) internal pure returns (AssayRegistrySpike.Hallmark memory) {
        return AssayRegistrySpike.Hallmark(fee, a, b, 0);
    }

    function _registerHook(string memory label) internal returns (address hook) {
        vm.startPrank(operator);
        hook = address(new OwnableHookStub(operator));
        reg.register(label, hook, _hallmark(3000, 10, 10));
        vm.stopPrank();
    }

    // ---------------- 1-7, 10: end-to-end flow ----------------
    function test_e2e_namespace_binding_resolution_suspension() public {
        _deployAssay("assayg3spike", false, address(0));
        uint256 lh = uint256(keccak256("assayg3spike"));

        // (1) parent name owns the namespace: subregistry + resolver set, token owned by the Assay registry
        assertEq(ETH_REGISTRY.getSubregistry("assayg3spike"), address(reg), "subregistry");
        assertEq(ETH_REGISTRY.getResolver("assayg3spike"), address(res), "parent resolver");
        assertEq(ETH_REGISTRY.ownerOf(ETH_REGISTRY.getTokenId(lh)), address(reg), "parent token owner");

        // (2)+(3) hook name registered with Ownable-owner binding
        address hook = _registerHook("bait");
        bytes memory name = _dns3("bait", "assayg3spike", "eth");
        assertEq(reg.hookOfLabel(keccak256("bait")), hook);

        // (5) URv2 end-to-end
        (address foundRes,, uint256 off) = URV2.findResolver(name);
        assertEq(foundRes, address(res)); assertEq(off, 0, "exact resolver");
        assertEq(_addr(name), hook, "addr");
        assertEq(_text(name, "assay.status"), "active");
        assertEq(_text(name, "assay.hallmark"), "v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=10");
        AssayRegistrySpike.Hallmark memory h = abi.decode(_data(name, "assay.hallmark"), (AssayRegistrySpike.Hallmark));
        assertEq(h.maxLpFeePips, 3000);
        console2.log("hook.text(assay.hook)", _text(name, "assay.hook"));

        // canonical checks (8 positive half)
        assertEq(HELPER.findParentRegistry(name), address(reg), "parent registry of hook name");
        assertEq(keccak256(HELPER.findCanonicalName(address(reg))), keccak256(_dns2("assayg3spike", "eth")), "canonical");

        // (10) router lookup: direct, keyed by hook
        (AssayRegistrySpike.Status st, AssayRegistrySpike.Hallmark memory gh, bytes32 ch, bool ok) = reg.guardView(hook);
        assertEq(uint8(st), uint8(AssayRegistrySpike.Status.Active)); assertEq(gh.version, 1);
        assertEq(ch, hook.codehash); assertTrue(ok);
        uint256 g = gasleft(); reg.guardView(hook); console2.log("gas guardView (warm, fork)", g - gasleft());
        g = gasleft(); _text(name, "assay.status"); console2.log("gas URv2 text resolve (warm, fork)", g - gasleft());

        // (6) suspension => explicit status, hallmark withheld
        vm.prank(router);
        reg.suspend(hook, keccak256("evidence"));
        assertEq(_text(name, "assay.status"), "suspended");
        assertEq(_text(name, "assay.hallmark"), "");
        assertEq(_data(name, "assay.hallmark").length, 0);
        assertEq(_addr(name), hook, "identity still resolves");

        // (7) no leak via ancestor/wildcard: unregistered sibling and deeper names get no Assay records
        bytes memory sib = _dns3("nohook", "assayg3spike", "eth");
        (foundRes,, off) = URV2.findResolver(sib);
        assertEq(foundRes, address(res)); assertGt(off, 0, "served by ancestor");
        assertEq(_text(sib, "assay.status"), ""); assertEq(_addr(sib), address(0));
        bytes memory deep = abi.encodePacked(uint8(1), "x", name);
        (foundRes,, off) = URV2.findResolver(deep);
        assertEq(foundRes, address(res)); assertGt(off, 0);
        assertEq(_text(deep, "assay.status"), ""); assertEq(_text(deep, "assay.hallmark"), "");
        assertEq(_text(_dns2("assayg3spike", "eth"), "assay.status"), "", "parent itself");
    }

    // ---------------- 7 (variant): what goes wrong if suspension nulls the child's resolver ----------------
    function test_variant_nullResolver_fallsBackToAncestor() public {
        FakeAssayResolver stale = new FakeAssayResolver(); // stands for a generic parent resolver with stale records
        _deployAssay("assayg3nullv", true, address(stale));
        address hook = _registerHook("bait");
        bytes memory name = _dns3("bait", "assayg3nullv", "eth");
        assertEq(_text(name, "assay.status"), "active");
        vm.prank(router);
        reg.suspend(hook, bytes32(0));
        (address foundRes,, uint256 off) = URV2.findResolver(name);
        assertEq(foundRes, address(stale)); assertGt(off, 0);
        string memory leaked = _text(name, "assay.status");
        console2.log("VARIANT: status after suspension when child resolver is nulled:", leaked);
        assertEq(leaked, "active", "ancestor fallback serves stale 'active'");
    }

    // ---------------- 8: fake records on unrelated names ----------------
    function test_fakeNamesDistinguishable() public {
        _deployAssay("assayg3canon", false, address(0));
        address hook = _registerHook("bait");
        FakeAssayResolver fake = new FakeAssayResolver();
        _register2LD("assayg3fakens", stranger, address(0), address(fake));
        bytes memory real = _dns3("bait", "assayg3canon", "eth");
        bytes memory forged = _dns3("bait", "assayg3fakens", "eth");
        assertEq(_text(forged, "assay.status"), "active", "fake name returns impersonated record");
        assertTrue(_isCanonical(real, "bait", hook));
        assertFalse(_isCanonical(forged, "bait", hook));
        console2.log("findParentRegistry(forged)", HELPER.findParentRegistry(forged));
    }

    /// The client-side canonical check proposed for agents/SDK.
    function _isCanonical(bytes memory name, string memory label, address hook) internal view returns (bool) {
        return HELPER.findParentRegistry(name) == address(reg) && reg.hookOfLabel(keccak256(bytes(label))) == hook
            && _addr(name) == hook;
    }

    // ---------------- 9: permissions / timelock ----------------
    function test_permissions_and_timelock() public {
        _deployAssay("assayg3perms", false, address(0));
        address hook = _registerHook("bait");
        bytes memory name = _dns3("bait", "assayg3perms", "eth");
        uint256 lh = uint256(keccak256("assayg3perms"));

        // nobody but the Assay registry contract holds roles on the parent token
        vm.expectRevert(); ETH_REGISTRY.setSubregistry(lh, address(0xdead));
        vm.prank(operator); vm.expectRevert(); ETH_REGISTRY.setResolver(lh, address(0xdead));

        // loosening is queued, not active
        vm.prank(operator); reg.proposeHallmark(hook, _hallmark(10000, 10, 10));
        assertEq(reg.activeHallmark(hook).maxLpFeePips, 3000);
        assertEq(_text(name, "assay.hallmark"), "v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=10");
        vm.warp(block.timestamp + 2 days);
        assertEq(reg.activeHallmark(hook).maxLpFeePips, 10000, "lazy promotion at eta");
        assertEq(_text(name, "assay.hallmark"), "v2;maxLpFeePips=10000;maxExtraBps0to1=10;maxExtraBps1to0=10");
        // tightening is immediate
        vm.prank(operator); reg.proposeHallmark(hook, _hallmark(500, 5, 5));
        assertEq(reg.activeHallmark(hook).maxLpFeePips, 500);
        // mixed change (one field looser) counts as loosening
        vm.prank(operator); reg.proposeHallmark(hook, _hallmark(400, 50, 5));
        assertEq(reg.activeHallmark(hook).maxLpFeePips, 500);

        // only operator / reporter
        vm.prank(stranger); vm.expectRevert(AssayRegistrySpike.NotOperator.selector); reg.proposeHallmark(hook, _hallmark(1, 1, 1));
        vm.prank(operator); vm.expectRevert(AssayRegistrySpike.NotReporter.selector); reg.suspend(hook, 0);

        // binding rules
        vm.prank(operator); vm.expectRevert(AssayRegistrySpike.HookAlreadyBound.selector); reg.register("other", hook, _hallmark(1, 1, 1));
        address h2 = address(new OwnableHookStub(stranger));
        vm.prank(operator); vm.expectRevert(AssayRegistrySpike.NotNamer.selector); reg.register("h2", h2, _hallmark(1, 1, 1));
        vm.prank(stranger); vm.expectRevert(AssayRegistrySpike.LabelTaken.selector); reg.register("bait", h2, _hallmark(1, 1, 1));
        address plain = address(new PlainHookStub());
        vm.prank(operator); vm.expectRevert(AssayRegistrySpike.NotNamer.selector); reg.register("plain", plain, _hallmark(1, 1, 1));
        address nh = address(new NamerHookStub(operator));
        vm.prank(operator); reg.register("namer", nh, _hallmark(1, 1, 1));
        vm.prank(operator); vm.expectRevert(AssayRegistrySpike.BadLabel.selector); reg.register("Upper", address(new OwnableHookStub(operator)), _hallmark(1, 1, 1));

        // hook ownership transfer does not move Assay accountability
        vm.prank(operator); OwnableHookStub(hook).transferOwnership(stranger);
        (, address op,) = reg.record(hook);
        assertEq(op, operator);
    }

    // ---------------- reverse adapters (display-only) ----------------
    function test_reverseAdapters_onFork() public {
        _deployAssay("assayg3rev", false, address(0));
        address hook = _registerHook("bait");
        vm.startPrank(stranger);
        try DEF_REV_ADAPTER.setName(hook, "bait.assayg3rev.eth") {
            console2.log("stranger setName SUCCEEDED (unexpected)");
        } catch (bytes memory err) {
            console2.log("stranger DefaultReverseRegistrarAdapter.setName REVERTED (expected)");
            console2.logBytes(err);
        }
        vm.stopPrank();
        vm.startPrank(operator);
        try REV_ADAPTER.claim(hook, address(0)) returns (bytes32 n) {
            console2.log("operator ReverseRegistrarAdapter.claim SUCCEEDED, reverse node:");
            console2.logBytes32(n);
        } catch (bytes memory err) {
            console2.log("operator ReverseRegistrarAdapter.claim REVERTED");
            console2.logBytes(err);
        }
        try DEF_REV_ADAPTER.setName(hook, "bait.assayg3rev.eth") {
            console2.log("operator DefaultReverseRegistrarAdapter.setName SUCCEEDED");
        } catch (bytes memory err) {
            console2.log("operator DefaultReverseRegistrarAdapter.setName REVERTED");
            console2.logBytes(err);
        }
        vm.stopPrank();
        try URV2.reverse(abi.encodePacked(hook), 60) returns (string memory primary, address r1, address r2) {
            console2.log("URv2.reverse(hook, 60) primary name:", primary);
            console2.log("  resolver / reverseResolver", r1, r2);
        } catch (bytes memory err) {
            console2.log("URv2.reverse(hook, 60) REVERTED");
            console2.logBytes(err);
        }
    }

    // ---------------- shared ReviewResolver: per-key, cross-name roles (LIVE PermissionedResolver impl) ----------------
    function test_reviewResolver_perKeyRoles() public {
        address impl = 0x115eb53F0c60696633855F90b138178Fb40b2b2C;
        address reviewer1 = makeAddr("reviewer1");
        address reviewer2 = makeAddr("reviewer2");
        Grant[] memory grants = new Grant[](1);
        grants[0] = Grant(address(this), (uint256(1) << 4) << 128); // ROLE_SET_TEXT_ADMIN at root
        IPermissionedResolverLive rr = IPermissionedResolverLive(address(new ERC1967Proxy(
            impl, abi.encodeCall(IPermissionedResolverLive.initialize, (grants, new bytes[](0)))
        )));
        rr.grantSetterRoles(abi.encodeCall(IPermissionedResolverLive.setText, ("", "assay.review.r1", "")), reviewer1);
        rr.grantSetterRoles(abi.encodeCall(IPermissionedResolverLive.setText, ("", "assay.review.r2", "")), reviewer2);

        _deployAssay("assayg3review", false, address(0));
        res.setReviewResolver(address(rr));
        address hookA = _registerHook("hooka");
        vm.prank(operator); address hookB = address(new OwnableHookStub(operator));
        vm.prank(operator); reg.register("hookb", hookB, _hallmark(3000, 10, 10));
        bytes memory a = _dns3("hooka", "assayg3review", "eth");
        bytes memory b = _dns3("hookb", "assayg3review", "eth");

        vm.startPrank(reviewer1);
        rr.setText(a, "assay.review.r1", "pass:static-analysis@v1");
        rr.setText(b, "assay.review.r1", "pass:static-analysis@v1"); // same key, ANY name
        vm.expectRevert(); rr.setText(a, "assay.review.r2", "forged");   // other reviewer's key
        vm.expectRevert(); rr.setText(a, "assay.status", "active");      // protected key
        vm.stopPrank();
        vm.prank(operator); vm.expectRevert(); rr.setText(a, "assay.review.r1", "operator-forged");

        assertEq(_text(a, "assay.review.r1"), "pass:static-analysis@v1", "URv2 -> AssayResolver -> ReviewResolver");
        assertEq(_text(b, "assay.review.r1"), "pass:static-analysis@v1");
        assertEq(_text(a, "assay.review.r2"), "");
        assertEq(_text(a, "assay.status"), "active", "status still computed from registry, not from review resolver");
        assertTrue(hookA != hookB);
    }
}
