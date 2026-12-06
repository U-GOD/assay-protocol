// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script} from "forge-std/Script.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {AssayRegistry} from "../src/registry/AssayRegistry.sol";
import {AssayResolver} from "../src/registry/AssayResolver.sol";
import {AssayRouter} from "../src/router/AssayRouter.sol";
import {BondVault} from "../src/vault/BondVault.sol";
import {IAssayRegistry} from "../src/interfaces/IAssayRegistry.sol";
import {IENSv2Registry} from "../src/interfaces/IENSv2Registry.sol";
import {ReviewResolverSetup, IPermissionedResolverSetup} from "./SetupReviewResolver.s.sol";

/// @dev Live ETHRegistrar (contracts-v2 0f10caf), the subset used here.
interface IETHRegistrarDeploy {
    function commit(bytes32 commitment) external;
    function register(
        string calldata label,
        address owner,
        bytes32 secret,
        address subregistry,
        address resolver,
        uint64 duration,
        address paymentToken,
        bytes32 referrer
    ) external returns (uint256 tokenId);
    function makeCommitment(
        string calldata label,
        address owner,
        bytes32 secret,
        address subregistry,
        address resolver,
        uint64 duration,
        bytes32 referrer
    ) external pure returns (bytes32);
    function isAvailable(string calldata label) external view returns (bool);
    function getRegisterPrice(string calldata label, uint64 duration, address paymentToken)
        external
        view
        returns (uint256 base, uint256 premium);
    function MIN_COMMITMENT_AGE() external view returns (uint64);
    function MAX_COMMITMENT_AGE() external view returns (uint64);
    function MIN_REGISTER_DURATION() external view returns (uint64);
    function commitmentAt(bytes32 commitment) external view returns (uint64);
}

/// @dev Live `.eth` PermissionedRegistry views used by the post-deployment checks.
interface IETHRegistryDeploy {
    function getTokenId(uint256 anyId) external view returns (uint256);
    function ownerOf(uint256 tokenId) external view returns (address);
    function getExpiry(uint256 anyId) external view returns (uint64);
    function isOnlyAssignee(uint256 anyId, uint256 roleBitmap, address account) external view returns (bool);
}

interface IMockUSDC {
    function mint(address to, uint256 amount) external;
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IUniversalHelperDeploy {
    function findCanonicalName(address registry) external view returns (bytes memory);
}

/// @title Assay deployment (M4.1)
/// @notice Every external address and code hash comes from docs/DEPLOYMENTS.md. The deployment has two phases,
///         because ENS registration is commit, wait at least `MIN_COMMITMENT_AGE` (60 s) and at most
///         `MAX_COMMITMENT_AGE` (1 day), then register:
///
///         1. `commit`: one transaction, the ENS commitment. The registry and resolver addresses in it are predicted
///            from the deployer's nonce, so nothing is deployed until the label is secured.
///         2. `deployAndRegister`: refuses to start unless the deployer's nonce is the predicted one and the label
///            is still available; then deploys the review resolver, registry, vault, resolver and router, wires
///            them, registers the parent name (owner and subregistry `AssayRegistry`, resolver `AssayResolver`),
///            grants reviewer roles, and runs every post-deployment check.
///
///         The wiring is final: no contract has an administrator (I-14).
/// @dev Used by `Deploy` and by `test/fork/Deploy.fork.t.sol`. Library functions run in the caller's context: under
///      `vm.startBroadcast(deployer)` every call is sent by the deployer.
library AssayDeployment {
    // docs/DEPLOYMENTS.md, Ethereum Sepolia.
    uint256 internal constant CHAIN_ID = 11_155_111;
    address internal constant POOL_MANAGER = 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543;
    bytes32 internal constant POOL_MANAGER_CODEHASH = 0x09930125a49f5b95caf8052991cc14d1240dca8b43f42b899115b86867e4bce1;
    address internal constant ROOT_REGISTRY = 0xB458D6a3a77919449d03e7A6903C26827c1eC43f;
    bytes32 internal constant ROOT_REGISTRY_CODEHASH = 0xddb7698fc2857f7a9e726491025fead241791f113a19714149db8cbf87688e98;
    address internal constant ETH_REGISTRY = 0xD4eBcbBdF463C9c45784603Db0dDD499BC44A8B4;
    bytes32 internal constant ETH_REGISTRY_CODEHASH = 0xddb7698fc2857f7a9e726491025fead241791f113a19714149db8cbf87688e98;
    address internal constant ETH_REGISTRAR = 0xf633e7FC17e2bbE0D0965D18ec1821dcB754a3d3;
    bytes32 internal constant ETH_REGISTRAR_CODEHASH = 0xb025a7edb8e81862c2d28857211a7a91c1fb2b17c5bcf28b983987067f083c2a;
    address internal constant MOCK_USDC = 0x240b0316Df57887DBBE58b586508b19e633a14aa;
    bytes32 internal constant MOCK_USDC_CODEHASH = 0xa9a4749f886f5035336f6e16dce5ca6f339ae73f76e94ad4b8f46a447dc335f3;
    address internal constant UNIVERSAL_HELPER = 0xd453e5Bdb62CC3beA84341B1e306319C8Ffd7DFe;
    bytes32 internal constant UNIVERSAL_HELPER_CODEHASH =
        0xd17b5810abdbed29895e6f0b91e887e8ac132a2715ccc76e017eb3705dd392ca;

    /// D-018 final caps.
    uint32 internal constant MAX_STEPS = 256;
    uint32 internal constant MAX_CROSSINGS = 64;
    /// Phase 2 refuses to start with less than this left before `MAX_COMMITMENT_AGE` (DR-07): the broadcast lands
    /// after the simulation, and `register` would revert with `CommitmentTooOld` after every creation had landed.
    uint256 internal constant COMMITMENT_MARGIN = 1 hours;
    /// `AssayResolver.PARENT_ROUTING_ROLES`: ROLE_SET_SUBREGISTRY, ROLE_SET_RESOLVER and their admin roles.
    uint256 internal constant PARENT_ROUTING_ROLES = (1 << 20) | ((1 << 20) << 128) | (1 << 24) | ((1 << 24) << 128);
    /// ERC-1967 implementation slot.
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    /// Creations in phase 2, in order, as offsets from its first nonce.
    uint256 internal constant OFFSET_REVIEW = 0;
    uint256 internal constant OFFSET_REGISTRY = 1;
    uint256 internal constant OFFSET_VAULT = 2;
    uint256 internal constant OFFSET_RESOLVER = 3;
    uint256 internal constant OFFSET_ROUTER = 4;

    struct Config {
        address deployer;
        string parentLabel;
        uint64 parentDuration;
        bytes32 secret;
        uint256 minBond;
        address reviewAdmin; // final review resolver administrator; zero renounces (Q-006)
        address[] reviewers;
        string[] reviewerIds;
    }

    struct Plan {
        uint256 firstNonce; // deployer nonce at the start of phase 2
        address reviewResolver;
        address registry;
        address vault;
        address resolver;
        address router;
        bytes32 commitment;
    }

    struct Result {
        uint256 parentTokenId;
        uint64 parentExpiry;
    }

    error WrongChain(uint256 chainId);
    error UnexpectedCode(address target, bytes32 codeHash);
    error RootDoesNotRouteEth(address ethRegistry);
    error InvalidConfig(string reason);
    error LabelUnavailable(string label);
    error NonceMoved(uint256 expected, uint256 actual);
    error CommitmentMissing(bytes32 commitment);
    error CommitmentTooNew(uint256 usableAt);
    error CommitmentTooOld(uint256 expiredAt);
    error AddressMismatch(string what, address expected, address actual);
    error CheckFailed(string what);

    // ------------------------------------------------------------------
    // Planning and preflight
    // ------------------------------------------------------------------

    /// @notice The addresses phase 2 will create if it starts at `firstNonce`, and the matching commitment.
    function plan(VmSafe vm, Config memory c, uint256 firstNonce) internal pure returns (Plan memory p) {
        p.firstNonce = firstNonce;
        p.reviewResolver = vm.computeCreateAddress(c.deployer, firstNonce + OFFSET_REVIEW);
        p.registry = vm.computeCreateAddress(c.deployer, firstNonce + OFFSET_REGISTRY);
        p.vault = vm.computeCreateAddress(c.deployer, firstNonce + OFFSET_VAULT);
        p.resolver = vm.computeCreateAddress(c.deployer, firstNonce + OFFSET_RESOLVER);
        p.router = vm.computeCreateAddress(c.deployer, firstNonce + OFFSET_ROUTER);
        p.commitment = keccak256(
            abi.encode(c.parentLabel, p.registry, c.secret, p.registry, p.resolver, c.parentDuration, bytes32(0))
        );
    }

    /// @notice Checks the chain, every external dependency's code hash, ENS routing and the configuration.
    function preflight(Config memory c) internal view {
        if (block.chainid != CHAIN_ID) revert WrongChain(block.chainid);
        _code(POOL_MANAGER, POOL_MANAGER_CODEHASH);
        _code(ROOT_REGISTRY, ROOT_REGISTRY_CODEHASH);
        _code(ETH_REGISTRY, ETH_REGISTRY_CODEHASH);
        _code(ETH_REGISTRAR, ETH_REGISTRAR_CODEHASH);
        _code(MOCK_USDC, MOCK_USDC_CODEHASH);
        _code(UNIVERSAL_HELPER, UNIVERSAL_HELPER_CODEHASH);
        _code(ReviewResolverSetup.IMPLEMENTATION, ReviewResolverSetup.IMPLEMENTATION_CODEHASH);
        address eth = IENSv2Registry(ROOT_REGISTRY).getSubregistry("eth");
        if (eth != ETH_REGISTRY) revert RootDoesNotRouteEth(eth);

        if (c.deployer == address(0)) revert InvalidConfig("deployer");
        if (c.secret == bytes32(0)) revert InvalidConfig("secret");
        if (c.minBond == 0) revert InvalidConfig("minBond");
        if (!_validLabel(bytes(c.parentLabel))) revert InvalidConfig("parentLabel");
        if (c.parentDuration < IETHRegistrarDeploy(ETH_REGISTRAR).MIN_REGISTER_DURATION()) {
            revert InvalidConfig("parentDuration");
        }
        ReviewResolverSetup.validateReviewers(c.reviewers, c.reviewerIds);
        if (!IETHRegistrarDeploy(ETH_REGISTRAR).isAvailable(c.parentLabel)) revert LabelUnavailable(c.parentLabel);
    }

    // ------------------------------------------------------------------
    // Phase 1
    // ------------------------------------------------------------------

    /// @notice Sends the ENS commitment. Phase 2 must start at the deployer's next nonce.
    function commit(VmSafe vm, Config memory c) internal returns (Plan memory p) {
        preflight(c);
        uint256 nonce = vm.getNonce(c.deployer);
        p = plan(vm, c, nonce + 1); // the commit transaction itself uses `nonce`
        bytes32 expected = IETHRegistrarDeploy(ETH_REGISTRAR).makeCommitment(
            c.parentLabel, p.registry, c.secret, p.registry, p.resolver, c.parentDuration, bytes32(0)
        );
        if (expected != p.commitment) revert CheckFailed("commitment encoding");
        IETHRegistrarDeploy(ETH_REGISTRAR).commit(p.commitment);
    }

    // ------------------------------------------------------------------
    // Phase 2
    // ------------------------------------------------------------------

    /// @notice Refuses to start unless the deployer's nonce, the commitment age and the label all still match.
    function checkReady(VmSafe vm, Config memory c, Plan memory p) internal view {
        preflight(c);
        uint256 nonce = vm.getNonce(c.deployer);
        if (nonce != p.firstNonce) revert NonceMoved(p.firstNonce, nonce);
        Plan memory again = plan(vm, c, p.firstNonce);
        if (again.commitment != p.commitment) revert CheckFailed("commitment does not match the configuration");
        uint64 at = IETHRegistrarDeploy(ETH_REGISTRAR).commitmentAt(p.commitment);
        if (at == 0) revert CommitmentMissing(p.commitment);
        uint256 usableAt = uint256(at) + IETHRegistrarDeploy(ETH_REGISTRAR).MIN_COMMITMENT_AGE();
        uint256 expiredAt = uint256(at) + IETHRegistrarDeploy(ETH_REGISTRAR).MAX_COMMITMENT_AGE();
        if (block.timestamp < usableAt) revert CommitmentTooNew(usableAt);
        if (block.timestamp + COMMITMENT_MARGIN >= expiredAt) revert CommitmentTooOld(expiredAt);
    }

    /// @notice Deploys, wires, registers the parent name and grants reviewer roles. Every created address must equal
    ///         the planned one.
    function deployAndRegister(VmSafe vm, Config memory c, Plan memory p) internal returns (Result memory r) {
        checkReady(vm, c, p);

        IPermissionedResolverSetup review = ReviewResolverSetup.deployProxy(c.deployer);
        _same("review resolver", p.reviewResolver, address(review));
        AssayRegistry registry = new AssayRegistry(ETH_REGISTRY);
        _same("registry", p.registry, address(registry));
        BondVault vault = new BondVault(registry, c.minBond);
        _same("vault", p.vault, address(vault));
        AssayResolver resolver = new AssayResolver(registry, IENSv2Registry(ROOT_REGISTRY), address(review));
        _same("resolver", p.resolver, address(resolver));
        AssayRouter router = new AssayRouter(IPoolManager(POOL_MANAGER), registry, MAX_STEPS, MAX_CROSSINGS);
        _same("router", p.router, address(router));

        registry.initialize(c.parentLabel, address(resolver), address(router), address(vault));

        (uint256 base, uint256 premium) =
            IETHRegistrarDeploy(ETH_REGISTRAR).getRegisterPrice(c.parentLabel, c.parentDuration, MOCK_USDC);
        uint256 price = base + premium;
        // Sepolia only: the registrar is paid in MockUSDC, which anyone may mint.
        uint256 balance = IMockUSDC(MOCK_USDC).balanceOf(c.deployer);
        if (balance < price) IMockUSDC(MOCK_USDC).mint(c.deployer, price - balance);
        IMockUSDC(MOCK_USDC).approve(ETH_REGISTRAR, price);
        r.parentTokenId = IETHRegistrarDeploy(ETH_REGISTRAR).register(
            c.parentLabel,
            address(registry),
            c.secret,
            address(registry),
            address(resolver),
            c.parentDuration,
            MOCK_USDC,
            bytes32(0)
        );

        // Transactions that create nothing come after every creation, so the planned addresses hold.
        ReviewResolverSetup.grantReviewers(review, c.reviewers, c.reviewerIds);
        ReviewResolverSetup.handOffAdmin(review, c.deployer, c.reviewAdmin);
        r.parentExpiry = verify(vm, c, p);
    }

    // ------------------------------------------------------------------
    // Post-deployment checks
    // ------------------------------------------------------------------

    /// @notice Checks every piece of wiring the deployment is supposed to produce. Read-only; can be run at any
    ///         time against a finished deployment. Returns the parent expiry.
    function verify(VmSafe vm, Config memory c, Plan memory p) internal view returns (uint64 parentExpiry) {
        AssayRegistry registry = AssayRegistry(p.registry);
        AssayResolver resolver = AssayResolver(p.resolver);
        AssayRouter router = AssayRouter(p.router);
        BondVault vault = BondVault(payable(p.vault));

        // Registry wiring (I-14).
        _check(registry.initialized(), "registry initialized");
        _check(registry.ethRegistry() == ETH_REGISTRY, "registry .eth registry");
        _check(registry.deployer() == c.deployer, "registry deployer");
        _check(keccak256(bytes(registry.parentLabel())) == keccak256(bytes(c.parentLabel)), "registry parent label");
        _check(registry.resolver() == p.resolver, "registry resolver");
        _check(registry.router() == p.router, "registry router");
        _check(address(registry.vault()) == p.vault, "registry vault");
        // Vault, router, resolver.
        _check(address(vault.registry()) == p.registry, "vault registry");
        _check(vault.MIN_BOND() == c.minBond, "vault min bond");
        _check(address(router.manager()) == POOL_MANAGER, "router manager");
        _check(address(router.registry()) == p.registry, "router registry");
        _check(router.maxSteps() == MAX_STEPS && router.maxCrossings() == MAX_CROSSINGS, "router caps");
        _check(address(resolver.registry()) == p.registry, "resolver registry");
        _check(address(resolver.rootRegistry()) == ROOT_REGISTRY, "resolver root");
        _check(resolver.reviewResolver() == p.reviewResolver, "resolver review resolver");
        // Review resolver: a proxy of the pinned implementation.
        address impl = address(uint160(uint256(vm.load(p.reviewResolver, IMPLEMENTATION_SLOT))));
        _check(impl == ReviewResolverSetup.IMPLEMENTATION, "review resolver implementation");
        // Root roles: only the chosen administrator's text-admin role, or none if renounced (no upgrade role).
        IPermissionedResolverSetup review = IPermissionedResolverSetup(p.reviewResolver);
        uint256 adminRole = ReviewResolverSetup.ROLE_SET_TEXT_ADMIN;
        _check(review.roleCount(0) == (c.reviewAdmin == address(0) ? 0 : adminRole), "review resolver root roles");
        if (c.reviewAdmin != address(0)) _check(review.roles(0, c.reviewAdmin) == adminRole, "review admin");
        if (c.reviewAdmin != c.deployer) _check(review.roles(0, c.deployer) == 0, "deployer kept review admin");
        for (uint256 i; i < c.reviewers.length; i++) {
            _check(review.roles(0, c.reviewers[i]) == 0, "reviewer holds a root role");
        }
        // ENS: root routes eth, .eth routes the parent to Assay, the registry owns it.
        _check(IENSv2Registry(ROOT_REGISTRY).getSubregistry("eth") == ETH_REGISTRY, "root routes eth");
        _check(IENSv2Registry(ETH_REGISTRY).getSubregistry(c.parentLabel) == p.registry, "parent subregistry");
        _check(IENSv2Registry(ETH_REGISTRY).getResolver(c.parentLabel) == p.resolver, "parent resolver");
        uint256 labelId = uint256(keccak256(bytes(c.parentLabel)));
        uint256 tokenId = IETHRegistryDeploy(ETH_REGISTRY).getTokenId(labelId);
        _check(IETHRegistryDeploy(ETH_REGISTRY).ownerOf(tokenId) == p.registry, "parent owner");
        // AssayResolver answers canonically only while the registry is the sole holder of these roles (DR-05).
        _check(
            IETHRegistryDeploy(ETH_REGISTRY).isOnlyAssignee(tokenId, PARENT_ROUTING_ROLES, p.registry),
            "registry is not the sole holder of the parent routing roles"
        );
        bytes memory parentName = abi.encodePacked(uint8(bytes(c.parentLabel).length), c.parentLabel, uint8(3), "eth", uint8(0));
        _check(
            keccak256(IUniversalHelperDeploy(UNIVERSAL_HELPER).findCanonicalName(p.registry)) == keccak256(parentName),
            "canonical name of the registry"
        );
        parentExpiry = IETHRegistryDeploy(ETH_REGISTRY).getExpiry(labelId);
        _check(parentExpiry > block.timestamp, "parent not expired");
    }

    // ------------------------------------------------------------------
    // Internal
    // ------------------------------------------------------------------

    function _code(address target, bytes32 expected) private view {
        if (target.codehash != expected) revert UnexpectedCode(target, target.codehash);
    }

    function _same(string memory what, address expected, address actual) private pure {
        if (expected != actual) revert AddressMismatch(what, expected, actual);
    }

    function _check(bool ok, string memory what) private pure {
        if (!ok) revert CheckFailed(what);
    }

    /// Same rule as `AssayRegistry` labels: 1 to 63 bytes of [a-z0-9-], no leading or trailing '-'.
    function _validLabel(bytes memory b) private pure returns (bool) {
        if (b.length == 0 || b.length > 63 || b[0] == "-" || b[b.length - 1] == "-") return false;
        for (uint256 i; i < b.length; i++) {
            bytes1 ch = b[i];
            if (!((ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "-")) return false;
        }
        return true;
    }
}

/// @title Deploy
/// @notice Two-phase Sepolia deployment of Assay. Signing: pass `--account <keystore>` or `--ledger`; this script
///         never reads a private key. Without `--broadcast` every phase is a simulation. Broadcasting is the live
///         deployment (milestone M4.4) and needs the maintainer's approval.
///
///         Environment (template: `.env.example` at the repository root; see docs/DEPLOYMENTS.md). Every required
///         value has no default: a missing or malformed value stops the script before anything is signed.
///         - `DEPLOYER`: the signing address.
///         - `PARENT_LABEL`: the parent `.eth` label (Q-005).
///         - `PARENT_DURATION`: registration length in seconds (maintainer decision, D-025).
///         - `REVIEW_ADMIN`: who keeps the review resolver's administrator role after setup (Q-006): the deployer,
///           another account such as a multisig, or the zero address to renounce it. No default.
///         - `PARENT_SECRET`: 32 random bytes for the ENS commitment. Keep it private until registration; it is not
///           written to the manifest.
///         - `MIN_BOND` (optional, wei, default 0.05 ether).
///         - `REVIEWERS`, `REVIEWER_IDS` (optional, comma-separated, same length).
///         - `DEPLOYMENT_FILE` (optional, default `deployments/sepolia.json`).
///
///         0. any time, read-only, writes nothing: `forge script script/Deploy.s.sol --tc Deploy --sig "preflight()"
///            --rpc-url $SEPOLIA_RPC_URL`
///         1. `forge script script/Deploy.s.sol --tc Deploy --sig "commit()" --rpc-url $SEPOLIA_RPC_URL
///            --account <name> --sender $DEPLOYER`
///         2. after at least 60 s and within 1 day: the same with `--sig "deployAndRegister()"`
///         3. any time: `forge script script/Deploy.s.sol --tc Deploy --sig "check()" --rpc-url $SEPOLIA_RPC_URL`
///         Steps 1 and 2 are simulations unless `--broadcast` is added.
contract Deploy is Script {
    /// @notice Validates the environment and every external dependency without signing or writing anything.
    ///         Returns the addresses a commit sent now would plan, and the registration price in MockUSDC units.
    function preflight() external view returns (AssayDeployment.Plan memory p, uint256 price) {
        AssayDeployment.Config memory c = _config();
        AssayDeployment.preflight(c);
        p = AssayDeployment.plan(vm, c, vm.getNonce(c.deployer) + 1);
        (uint256 base, uint256 premium) = IETHRegistrarDeploy(AssayDeployment.ETH_REGISTRAR).getRegisterPrice(
            c.parentLabel, c.parentDuration, AssayDeployment.MOCK_USDC
        );
        price = base + premium;
    }

    function commit() external returns (AssayDeployment.Plan memory) {
        return commitWith(_config(), _file());
    }

    function deployAndRegister() external returns (AssayDeployment.Result memory) {
        return deployAndRegisterWith(_config(), _file());
    }

    function check() external view returns (uint64) {
        return checkWith(_config(), _file());
    }

    /// @notice Phase 1 with an explicit configuration and manifest path (also used by the fork tests).
    function commitWith(AssayDeployment.Config memory c, string memory file)
        public
        returns (AssayDeployment.Plan memory p)
    {
        AssayDeployment.preflight(c); // read-only: a bad configuration fails before anything is signed
        vm.startBroadcast(c.deployer);
        p = AssayDeployment.commit(vm, c);
        vm.stopBroadcast();
        _write(c, p, AssayDeployment.Result(0, 0), "committed", 0, file);
    }

    /// @notice Phase 2; the plan is read back from the manifest written by phase 1.
    function deployAndRegisterWith(AssayDeployment.Config memory c, string memory file)
        public
        returns (AssayDeployment.Result memory r)
    {
        AssayDeployment.Plan memory p = _read(file);
        AssayDeployment.checkReady(vm, c, p); // read-only, before anything is signed
        // Clients read events from this block (the SDK requires it). It is the block the simulation ran against, so
        // every phase-2 transaction lands after it: a safe lower bound for the first creation.
        uint256 deploymentBlock = block.number;
        vm.startBroadcast(c.deployer);
        r = AssayDeployment.deployAndRegister(vm, c, p);
        vm.stopBroadcast();
        _write(c, p, r, "registered", deploymentBlock, file);
    }

    function checkWith(AssayDeployment.Config memory c, string memory file) public view returns (uint64) {
        return AssayDeployment.verify(vm, c, _read(file));
    }

    /// @notice The configuration from the environment, for checking it: `secret` is replaced by
    ///         `keccak256(secret)`, so the printed return value never shows `PARENT_SECRET` (DR-04).
    function config() external view returns (AssayDeployment.Config memory c) {
        c = _config();
        c.secret = keccak256(abi.encode(c.secret));
    }

    /// @notice The configuration from the environment (see the contract notice).
    function _config() internal view returns (AssayDeployment.Config memory c) {
        c.deployer = vm.envAddress("DEPLOYER");
        c.parentLabel = vm.envString("PARENT_LABEL");
        uint256 duration = vm.envUint("PARENT_DURATION");
        if (duration > type(uint64).max) revert AssayDeployment.InvalidConfig("parentDuration");
        c.parentDuration = uint64(duration);
        c.secret = vm.envBytes32("PARENT_SECRET");
        c.minBond = vm.envOr("MIN_BOND", uint256(0.05 ether));
        c.reviewAdmin = vm.envAddress("REVIEW_ADMIN");
        c.reviewers = vm.envOr("REVIEWERS", ",", new address[](0));
        c.reviewerIds = vm.envOr("REVIEWER_IDS", ",", new string[](0));
    }

    function _file() internal view returns (string memory) {
        return vm.envOr("DEPLOYMENT_FILE", string("deployments/sepolia.json"));
    }

    function _read(string memory file) internal view returns (AssayDeployment.Plan memory p) {
        string memory j = vm.readFile(file);
        p.firstNonce = vm.parseJsonUint(j, ".firstNonce");
        p.reviewResolver = vm.parseJsonAddress(j, ".contracts.reviewResolver");
        p.registry = vm.parseJsonAddress(j, ".contracts.registry");
        p.vault = vm.parseJsonAddress(j, ".contracts.vault");
        p.resolver = vm.parseJsonAddress(j, ".contracts.resolver");
        p.router = vm.parseJsonAddress(j, ".contracts.router");
        p.commitment = vm.parseJsonBytes32(j, ".commitment");
    }

    /// Manifest: everything needed to reproduce the addresses (deployer and first nonce) and to check the deployment.
    function _write(
        AssayDeployment.Config memory c,
        AssayDeployment.Plan memory p,
        AssayDeployment.Result memory r,
        string memory stage,
        uint256 deploymentBlock,
        string memory file
    ) internal {
        string memory k = "contracts";
        vm.serializeAddress(k, "reviewResolver", p.reviewResolver);
        vm.serializeAddress(k, "registry", p.registry);
        vm.serializeAddress(k, "vault", p.vault);
        vm.serializeAddress(k, "resolver", p.resolver);
        string memory contracts = vm.serializeAddress(k, "router", p.router);

        string memory m = "manifest";
        vm.serializeString(m, "stage", stage);
        vm.serializeUint(m, "chainId", block.chainid);
        vm.serializeAddress(m, "deployer", c.deployer);
        vm.serializeUint(m, "firstNonce", p.firstNonce);
        vm.serializeString(m, "parentLabel", c.parentLabel);
        vm.serializeUint(m, "parentDuration", c.parentDuration);
        vm.serializeUint(m, "minBond", c.minBond);
        vm.serializeAddress(m, "reviewAdmin", c.reviewAdmin);
        vm.serializeBytes32(m, "commitment", p.commitment);
        vm.serializeUint(m, "parentTokenId", r.parentTokenId);
        vm.serializeUint(m, "parentExpiry", r.parentExpiry);
        if (deploymentBlock != 0) vm.serializeUint(m, "deploymentBlock", deploymentBlock);
        vm.serializeAddress(m, "poolManager", AssayDeployment.POOL_MANAGER);
        vm.serializeAddress(m, "rootRegistry", AssayDeployment.ROOT_REGISTRY);
        vm.serializeAddress(m, "ethRegistry", AssayDeployment.ETH_REGISTRY);
        vm.serializeAddress(m, "reviewResolverImplementation", ReviewResolverSetup.IMPLEMENTATION);
        vm.serializeUint(m, "maxSteps", AssayDeployment.MAX_STEPS);
        vm.serializeUint(m, "maxCrossings", AssayDeployment.MAX_CROSSINGS);
        string memory out = vm.serializeString(m, "contracts", contracts);
        vm.writeJson(out, file);
    }
}
