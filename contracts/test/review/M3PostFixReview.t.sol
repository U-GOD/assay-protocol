// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayResolver} from "../../src/registry/AssayResolver.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IENSv2Registry} from "../../src/interfaces/IENSv2Registry.sol";
import {HookStubDeployer} from "../utils/HookStubDeployer.sol";
import {
    ExtendedRecordsResolver, GasBurnerRecordsResolver, EthRegistryStub
} from "../utils/RecordsResolverStubs.sol";

/// @notice Root registry stub answering `getSubregistry` with a configurable raw word or an oversized payload.
contract RawWordRegistry {
    uint256 public word;
    uint256 public extra; // bytes of trailing garbage after the word

    function setWord(uint256 w, uint256 extra_) external {
        word = w;
        extra = extra_;
    }

    fallback() external {
        uint256 w = word;
        uint256 n = 32 + extra;
        assembly {
            mstore(0, w)
            return(0, n)
        }
    }
}

/// @notice A review resolver that answers `resolve` but has no `getRecordId` (not a PermissionedResolver).
contract NoRecordIdReviewResolver is ExtendedRecordsResolver {}

/// @title Post-fix review of IR-02..IR-05 (offline)
contract M3PostFixReviewTest is HookStubDeployer {
    uint256 internal constant T0 = 1_800_000_000;
    bytes4 internal constant TEXT = 0x59d1d43c;

    // RegistryRolesLib (contracts-v2 0f10caf) L34-45 and ETHRegistrar L18-23.
    uint256 internal constant ROLE_SET_SUBREGISTRY = 1 << 20;
    uint256 internal constant ROLE_SET_RESOLVER = 1 << 24;
    uint256 internal constant ROLE_CAN_TRANSFER_ADMIN = (1 << 28) << 128;
    uint256 internal constant REGISTRATION_ROLE_BITMAP = ROLE_SET_SUBREGISTRY | (ROLE_SET_SUBREGISTRY << 128)
        | ROLE_SET_RESOLVER | (ROLE_SET_RESOLVER << 128) | ROLE_CAN_TRANSFER_ADMIN;
    // Same value as AssayResolver.PARENT_ROUTING_ROLES (internal there).
    uint256 internal constant PARENT_ROUTING_ROLES =
        ROLE_SET_SUBREGISTRY | (ROLE_SET_SUBREGISTRY << 128) | ROLE_SET_RESOLVER | (ROLE_SET_RESOLVER << 128);

    AssayRegistry internal registry;
    BondVault internal vault;
    AssayResolver internal resolver;
    EthRegistryStub internal eth;
    RawWordRegistry internal root;

    address internal router = makeAddr("router");
    address internal operator = makeAddr("operator");
    address internal hook;

    function setUp() public {
        vm.warp(T0);
        eth = new EthRegistryStub();
        root = new RawWordRegistry();
        root.setWord(uint256(uint160(address(eth))), 0);
        registry = new AssayRegistry(address(eth));
        vault = new BondVault(registry, 0.05 ether);
        resolver = new AssayResolver(registry, IENSv2Registry(address(root)), address(new NoRecordIdReviewResolver()));
        registry.initialize("assay", address(resolver), router, address(vault));
        eth.set("assay", address(registry), address(resolver));
        eth.setOwner("assay", address(registry));
        hook = _ownableStub(operator, 0);
        vm.prank(operator);
        registry.register("bait", hook, IAssayRegistry.Hallmark(3000, 10, 20, 0), address(0));
    }

    function _name(string memory label) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(label).length), label, uint8(5), "assay", uint8(3), "eth", uint8(0));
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

    // ------------------------------------------------------------------
    // Item 2: _ensRead
    // ------------------------------------------------------------------

    function test_PF_ensRead_correctWord_isCanonical() public view {
        (address h,) = resolver.canonicalHook(_name("bait"));
        assertEq(h, hook);
    }

    /// Dirty high bits on an address answer never match: fail closed, no revert.
    function test_PF_ensRead_dirtyHighBits_failClosed() public {
        root.setWord((uint256(1) << 200) | uint256(uint160(address(eth))), 0);
        (address h, IAssayRegistry.Status s) = resolver.canonicalHook(_name("bait"));
        assertEq(h, address(0));
        assertEq(uint8(s), 0);
    }

    /// Short (empty) and oversized answers: no revert. An oversized answer whose first word is right is accepted,
    /// which is the same value an ABI decoder would take.
    function test_PF_ensRead_shortAndOversized() public {
        root.setWord(uint256(uint160(address(eth))), 64 * 1024);
        (address h,) = resolver.canonicalHook(_name("bait"));
        assertEq(h, hook, "oversized, correct first word");
        root.setWord(uint256(uint160(makeAddr("x"))), 64 * 1024);
        (h,) = resolver.canonicalHook(_name("bait"));
        assertEq(h, address(0), "oversized, wrong first word");
    }

    // ------------------------------------------------------------------
    // Item 1: isOnlyAssignee semantics (EnhancedAccessControl L212-219, L481-485), modelled exactly
    // ------------------------------------------------------------------

    function _mask(uint256 b) internal pure returns (uint256 m) {
        m = b | (b << 1);
        m |= m << 2;
    }

    /// counts: per-nybble assignee counts. registryRoles: the registry's role bitmap on the token resource.
    function _isOnly(uint256 counts, uint256 registryRoles, uint256 bitmap) internal pure returns (bool) {
        uint256 c = counts & _mask(bitmap);
        return c != 0 && c == (registryRoles & bitmap);
    }

    function test_PF_isOnlyAssignee_model() public pure {
        // Registrar mint to the registry: every registration role has exactly one assignee, the registry.
        uint256 counts = REGISTRATION_ROLE_BITMAP; // count 1 in each nybble
        assertTrue(_isOnly(counts, REGISTRATION_ROLE_BITMAP, PARENT_ROUTING_ROLES), "legit parent passes");
        // A second account with ROLE_SET_RESOLVER: count 2 in that nybble.
        assertFalse(_isOnly(counts + ROLE_SET_RESOLVER, REGISTRATION_ROLE_BITMAP, PARENT_ROUTING_ROLES));
        // A second account with ROLE_SET_SUBREGISTRY.
        assertFalse(_isOnly(counts + ROLE_SET_SUBREGISTRY, REGISTRATION_ROLE_BITMAP, PARENT_ROUTING_ROLES));
        // A role outside the bitmap held by someone else (nybble 7, meaningless) does not affect the result.
        assertTrue(_isOnly(counts + (1 << 28), REGISTRATION_ROLE_BITMAP, PARENT_ROUTING_ROLES));
        // Registry lacking one routing role while another account holds it: fails.
        uint256 regRoles = REGISTRATION_ROLE_BITMAP & ~ROLE_SET_RESOLVER;
        assertFalse(_isOnly(counts, regRoles, PARENT_ROUTING_ROLES));
        // Expired parent: resource moves to eacVersionId+1, which has no counts: fails (as routing already does).
        assertFalse(_isOnly(0, 0, PARENT_ROUTING_ROLES));
    }

    // ------------------------------------------------------------------
    // Item 3: review gating when the review resolver has no getRecordId
    // ------------------------------------------------------------------

    function test_PF_reviewResolverWithoutGetRecordId_failsEmpty() public view {
        bytes memory n = _name("bait");
        bytes memory data = abi.encodeWithSelector(TEXT, _node(n), "assay.review.r1");
        assertEq(abi.decode(resolver.resolve(n, data), (string)), "");
    }

    // ------------------------------------------------------------------
    // Item 4: gas of the 300k cap
    // ------------------------------------------------------------------

    /// Worst case per non-assay key with a gas-burning records resolver, and the caller budget below which that
    /// hook's forwarded keys revert instead of returning empty. Protocol keys are unaffected.
    function test_PF_gas_hostileRecordsResolver_worstCase() public {
        address burner = address(new GasBurnerRecordsResolver());
        vm.prank(operator);
        registry.setRecordsResolver(hook, burner);
        bytes memory n = _name("bait");
        bytes memory fwd = abi.encodeCall(
            AssayResolver.resolve, (n, abi.encodeWithSelector(TEXT, _node(n), "agent-context"))
        );
        bytes memory prot = abi.encodeCall(
            AssayResolver.resolve, (n, abi.encodeWithSelector(TEXT, _node(n), "assay.status"))
        );

        uint256 g = gasleft();
        (bool ok,) = address(resolver).staticcall{gas: 2_000_000}(fwd);
        uint256 used = g - gasleft();
        assertTrue(ok);
        emit log_named_uint("gas per hostile non-assay lookup", used);
        assertLt(used, 2 * resolver.FORWARD_GAS() + 60_000);

        (ok,) = address(resolver).staticcall{gas: 400_000}(fwd);
        assertFalse(ok, "a 400k-gas on-chain caller gets a revert for this hook's forwarded keys");
        (ok,) = address(resolver).staticcall{gas: 100_000}(prot);
        assertTrue(ok, "protocol keys need no forwarding gas");
    }
}
