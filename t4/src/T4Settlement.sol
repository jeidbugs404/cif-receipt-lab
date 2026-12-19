// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

/// @title T4Settlement — CIF tier-4 escrow, proof settlement and refund.
/// @notice A separate, immutable contract. `InferenceHub` refuses any tier but 1/2/3 and has no
///   verifier call path, so tier 4 settles here, with its own request and escrow; the hub is
///   untouched. A requester escrows `unitPrice * maxUnits`, a prover answers with a risc0 proof
///   whose journal binds this request, and `settle` pays the prover for the metered units and
///   refunds the escrow remainder. Nobody answers → the escrow is refundable after the deadline.
///   There is no owner, no upgrade and no pause.
///
///   The rules enforced are T4-1..T4-9 of D1-T4-STATEMENT §4 / SPEC.md §8.5.5:
///   - T4-1  request escrows exactly `unitPrice * maxUnits`; the id is derived the hub's own way,
///           `keccak256(abi.encode(D_REQUEST, block.chainid, address(this), requester, nonce))`.
///   - T4-2  the journal binds this request: chain, settlement address, request id, spec, model,
///           query and params must all match; a journal from another chain, settlement or request
///           is refused.
///   - T4-3  the journal is the canonical `abi.encode` of the ten static words: 320 bytes, and
///           decode+re-encode must be byte-identical, so non-canonical padding cannot hide.
///   - T4-4  the verifier is pinned by code: `EXTCODEHASH(verifier) == verifierCodehash`, and a
///           `staticcall` of `verify(seal, imageId, sha256(journal))` must succeed with no return
///           data. No router, proxy or upgradeable verifier.
///   - T4-5  the output is non-empty and hashes to the journal's output digest; the stored
///           commitment is the hub's own `keccak256(abi.encode(D_OUTPUT, id, keccak256(output)))`.
///   - T4-6  metering: `steps >= 1`, `units = ceil(steps / stepsPerUnit)`, `units <= maxUnits`,
///           charge `units * unitPrice`, the escrow remainder returns to the requester.
///   - T4-7  the window: `Expired` past `validUntil`, `PastDeadline` past the request deadline.
///   - T4-8  one settlement; after the deadline anyone may refund the escrow and mark it Expired;
///           a refund cannot follow a settlement; the payee is the prover, exactly one address.
///   - T4-9  `1`-of-`1` is the default (one pinned verifier). A `k`-of-`m` deployment would carry
///           `k` of `m` `(verifier, codehash, imageId)` tuples; the journal carries no proof-system
///           identity, so every tuple sees the same bytes. This contract ships the 1-of-1 default.
///
///   Honest boundary (R72-ROADMAP §3.1): a control-flow test with a mock verifier proves this
///   contract *enforces* T4-1..T4-9; it does not prove a real proof settles, because a mock
///   accepts anything. The real r71 seal's journal binds its prove-time chain/settlement/request,
///   so a freshly deployed contract cannot settle it; that needs a matching-parameter re-prove.
///
///   Self-contained on purpose: the ERC20 surface and the risc0 `verify` selector are inlined so
///   the contract has no import beyond the compiler. The verifier is injected at construction and
///   pinned by codehash, so the same bytes verify against the vendored risc0 Groth16 verifier or a
///   test double.
interface IERC20 {
    function balanceOf(address who) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

contract T4Settlement {
    // ---- domain tags (identical to the hub's CifTypes and the QVM specification) ----
    bytes32 internal constant D_REQUEST = keccak256("cif15/request");
    bytes32 internal constant D_OUTPUT = keccak256("cif15/output");
    bytes32 internal constant T4_JOURNAL_TAG = keccak256("cif18/t4/journal/v1");
    bytes32 internal constant T4_SPEC_ID = keccak256("cif18/spec/qvm/v1");

    // ---- request bound codes (identical to CifErrorCodes) and horizon (identical to the hub) ----
    uint8 internal constant CIF_REQ_EMPTY_COMMITMENT = 6;
    uint8 internal constant CIF_REQ_PRICE = 7;
    uint8 internal constant CIF_REQ_DEADLINE = 8;
    uint64 internal constant MAX_HORIZON = 30 days;

    // ---- the risc0 verifier entry point, by selector (verify(bytes,bytes32,bytes32) view) ----
    bytes4 internal constant VERIFY_SELECTOR = bytes4(keccak256("verify(bytes,bytes32,bytes32)"));

    // ---- journal geometry: ten static 32-byte words ----
    uint256 internal constant JOURNAL_LEN = 320;

    enum Status {
        None,
        Open,
        Settled,
        Expired
    }

    struct Request {
        address requester;
        address prover; // the one payee (T4-8)
        bytes32 modelRoot;
        bytes32 queryCommitment;
        bytes32 paramsDigest;
        uint32 maxUnits; // billable-unit cap
        uint128 unitPrice; // token base units per unit
        uint64 deadline; // last second a settlement is accepted
        Status status;
        bytes32 outputCommitment; // set at settlement
        uint256 steps; // set at settlement
    }

    // ---- immutable deployment parameters (T4-4 pins the verifier; T4-9 is 1-of-1) ----
    IERC20 public immutable token;
    address public immutable verifier;
    bytes32 public immutable verifierCodehash;
    bytes32 public immutable imageId; // the one approved QVM program
    uint64 public immutable validUntil; // global settlement horizon (T4-7)
    uint256 public immutable stepsPerUnit; // specification's fixed count (1000)

    mapping(bytes32 => Request) private _requests;
    mapping(address => uint256) public nonces;

    event Tier4Requested(
        bytes32 indexed id,
        address indexed requester,
        address prover,
        uint32 maxUnits,
        uint128 unitPrice,
        uint64 deadline
    );
    event Tier4Settled(
        bytes32 indexed id,
        bytes32 outputDigest,
        bytes32 outputCommitment,
        uint256 steps,
        uint256 units,
        uint256 charged,
        uint256 refunded
    );
    event Tier4Refunded(bytes32 indexed id, address indexed requester, uint256 amount);

    error BadRequest(uint8 why);
    error TokenMisbehaved();
    error ZeroProver();
    error ZeroStepsPerUnit();
    error UnknownRequest(bytes32 id);
    error NotOpen(bytes32 id, Status status);
    error BadJournal();
    error BadSteps();
    error WrongChain();
    error WrongSettlement();
    error WrongSpec();
    error RequestMismatch();
    error WrongVerifier();
    error BadProof();
    error EmptyOutput();
    error OutputMismatch();
    error OverBudget();
    error Expired();
    error PastDeadline();
    error NotYetExpired();

    constructor(
        address token_,
        address verifier_,
        bytes32 verifierCodehash_,
        bytes32 imageId_,
        uint64 validUntil_,
        uint256 stepsPerUnit_
    ) {
        if (verifier_ == address(0)) revert ZeroProver();
        if (stepsPerUnit_ == 0) revert ZeroStepsPerUnit();
        token = IERC20(token_);
        verifier = verifier_;
        verifierCodehash = verifierCodehash_;
        imageId = imageId_;
        validUntil = validUntil_;
        stepsPerUnit = stepsPerUnit_;
    }

    /// @notice Escrow `unitPrice * maxUnits` and ask the named prover a question. The caller must
    ///   have approved this contract for the escrow. Returns the request id (T4-1).
    function request(
        bytes32 modelRoot,
        bytes32 queryCommitment,
        bytes32 paramsDigest,
        uint32 maxUnits,
        uint128 unitPrice,
        uint64 deadline,
        address prover
    ) external returns (bytes32 id) {
        if (prover == address(0)) revert ZeroProver();
        if (modelRoot == 0 || queryCommitment == 0 || paramsDigest == 0)
            revert BadRequest(CIF_REQ_EMPTY_COMMITMENT);
        if (maxUnits == 0 || unitPrice == 0) revert BadRequest(CIF_REQ_PRICE);
        if (deadline <= block.timestamp || deadline > block.timestamp + MAX_HORIZON)
            revert BadRequest(CIF_REQ_DEADLINE);

        uint256 nonce = nonces[msg.sender]++;
        // T4-1: the hub's own derivation (CifTypes.requestId), same shape under this address.
        id = keccak256(abi.encode(D_REQUEST, block.chainid, address(this), msg.sender, nonce));

        _requests[id] = Request({
            requester: msg.sender,
            prover: prover,
            modelRoot: modelRoot,
            queryCommitment: queryCommitment,
            paramsDigest: paramsDigest,
            maxUnits: maxUnits,
            unitPrice: unitPrice,
            deadline: deadline,
            status: Status.Open,
            outputCommitment: bytes32(0),
            steps: 0
        });

        uint256 escrow = uint256(unitPrice) * maxUnits;
        uint256 before = token.balanceOf(address(this));
        if (!token.transferFrom(msg.sender, address(this), escrow)) revert TokenMisbehaved();
        if (token.balanceOf(address(this)) - before != escrow) revert TokenMisbehaved();

        emit Tier4Requested(id, msg.sender, prover, maxUnits, unitPrice, deadline);
    }

    /// @notice Verify the proof against this request and settle it: pay the prover the metered
    ///   charge, refund the escrow remainder, store the commitment and step count (T4-2..T4-8).
    ///   Anyone may relay: the proof is self-authenticating, so a relayer adds liveness, not trust.
    function settle(bytes32 id, bytes calldata output, bytes calldata seal, bytes calldata journal)
        external
    {
        Request storage q = _requests[id];
        if (q.status == Status.None) revert UnknownRequest(id);
        if (q.status != Status.Open) revert NotOpen(id, q.status);

        // T4-7 window.
        if (block.timestamp > validUntil) revert Expired();
        if (block.timestamp > q.deadline) revert PastDeadline();

        // T4-3 canonical journal: exact length, and decode+re-encode byte-identical.
        if (journal.length != JOURNAL_LEN) revert BadJournal();
        (
            bytes32 tag,
            uint256 chainId,
            bytes32 settlementWord,
            bytes32 reqId,
            bytes32 specId,
            bytes32 modelRoot,
            bytes32 queryCommitment,
            bytes32 paramsDigest,
            bytes32 outputDigest,
            uint256 steps
        ) = abi.decode(
            journal,
            (bytes32, uint256, bytes32, bytes32, bytes32, bytes32, bytes32, bytes32, bytes32, uint256)
        );
        // T4-3 canonical settlement: an address word must carry zero upper 96 bits. Dirty
        // padding is non-canonical; refuse it here with BadJournal before any cast, so this
        // contract's own check, not the ABI decoder's bare revert, is the gate.
        if (uint256(settlementWord) >> 160 != 0) revert BadJournal();
        address settlementAddr = address(uint160(uint256(settlementWord)));
        bytes memory reencoded =
            abi.encode(tag, chainId, settlementAddr, reqId, specId, modelRoot, queryCommitment, paramsDigest, outputDigest, steps);
        if (keccak256(reencoded) != keccak256(journal)) revert BadJournal();

        // T4-2 the journal binds this request.
        if (tag != T4_JOURNAL_TAG) revert BadJournal();
        if (chainId != block.chainid) revert WrongChain();
        if (settlementAddr != address(this)) revert WrongSettlement();
        if (reqId != id) revert RequestMismatch();
        if (specId != T4_SPEC_ID) revert WrongSpec();
        if (modelRoot != q.modelRoot) revert RequestMismatch();
        if (queryCommitment != q.queryCommitment) revert RequestMismatch();
        if (paramsDigest != q.paramsDigest) revert RequestMismatch();

        // T4-5 output.
        if (output.length == 0) revert EmptyOutput();
        if (keccak256(output) != outputDigest) revert OutputMismatch();

        // T4-6 metering.
        if (steps < 1) revert BadSteps();
        uint256 units = (steps + stepsPerUnit - 1) / stepsPerUnit; // ceil(steps / stepsPerUnit)
        if (units > q.maxUnits) revert OverBudget();

        // T4-4 verifier pinned by code, then the proof itself.
        address v = verifier;
        bytes32 vh;
        assembly {
            vh := extcodehash(v)
        }
        if (vh != verifierCodehash) revert WrongVerifier();
        (bool ok, bytes memory ret) =
            v.staticcall(abi.encodeWithSelector(VERIFY_SELECTOR, seal, imageId, sha256(journal)));
        if (!ok || ret.length != 0) revert BadProof();

        // Effects before interactions (checks-effects-interactions; no lock needed).
        q.status = Status.Settled;
        uint256 escrow = uint256(q.unitPrice) * q.maxUnits;
        uint256 charged = units * uint256(q.unitPrice);
        uint256 refundAmount = escrow - charged; // units <= maxUnits, so charged <= escrow
        bytes32 commitment = keccak256(abi.encode(D_OUTPUT, id, keccak256(output)));
        q.outputCommitment = commitment;
        q.steps = steps;

        // Interactions: the one payee is the prover; the remainder returns to the requester.
        if (charged != 0 && !token.transfer(q.prover, charged)) revert TokenMisbehaved();
        if (refundAmount != 0 && !token.transfer(q.requester, refundAmount)) revert TokenMisbehaved();

        emit Tier4Settled(id, outputDigest, commitment, steps, units, charged, refundAmount);
    }

    /// @notice After the deadline, anyone may return the whole escrow to the requester and mark
    ///   the request Expired. A refund cannot follow a settlement (T4-8).
    function refund(bytes32 id) external {
        Request storage q = _requests[id];
        if (q.status == Status.None) revert UnknownRequest(id);
        if (q.status != Status.Open) revert NotOpen(id, q.status);
        if (block.timestamp <= q.deadline) revert NotYetExpired();

        q.status = Status.Expired;
        uint256 escrow = uint256(q.unitPrice) * q.maxUnits;
        if (!token.transfer(q.requester, escrow)) revert TokenMisbehaved();

        emit Tier4Refunded(id, q.requester, escrow);
    }

    /// @notice Read a request (tests and off-chain clients).
    function getRequest(bytes32 id) external view returns (Request memory) {
        return _requests[id];
    }
}