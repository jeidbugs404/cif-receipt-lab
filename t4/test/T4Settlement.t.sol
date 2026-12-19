// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

// r72 roadmap: control-flow test of T4Settlement. Every falsifier of R72-ROADMAP §3.2 is
// observable here. A mock verifier proves the contract *enforces* T4-1..T4-9; it does not prove
// a real proof settles (R72-ROADMAP §3.1). The real r71 seal's journal binds its prove-time
// chain/settlement/request, so a freshly deployed contract cannot settle it; that needs the
// matching-parameter re-prove. The journal here is crafted to bind this test's own request.

import {Test} from "forge-std/Test.sol";
import {T4Settlement} from "../src/T4Settlement.sol";

contract MockERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }
    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }
    function transfer(address to, uint256 value) external returns (bool) {
        require(balanceOf[msg.sender] >= value, "mock: balance");
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        return true;
    }
    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        require(balanceOf[from] >= value, "mock: balance");
        require(allowance[from][msg.sender] >= value, "mock: allowance");
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        return true;
    }
}

/// A risc0-verifier double. `verify(bytes,bytes32,bytes32)` has the same selector as the vendored
/// risc0 verifier whether or not it declares a return, so the same staticcall reaches all three
/// modes: 0 = accept with no return data (the real verifier's success shape), 1 = revert,
/// 2 = return 32 bytes (the "returns data / answers false" BadProof shape).
contract MockVerifier {
    uint8 public mode;
    function setMode(uint8 m) external {
        mode = m;
    }
    function verify(bytes calldata, bytes32, bytes32) external view {
        if (mode == 1) revert("mock: revert");
        if (mode == 2) {
            assembly {
                mstore(0, 0x1234)
                return(0, 32)
            }
        }
        // mode 0: accept, no return data
    }
}

contract T4SettlementTest is Test {
    MockERC20 internal token;
    MockVerifier internal mock;
    T4Settlement internal t4;

    address internal prover = address(0xB0B);
    bytes32 internal constant MODEL_ROOT = keccak256("model");
    bytes32 internal constant QUERY = keccak256("query");
    bytes32 internal constant PARAMS = keccak256("params");
    bytes32 internal constant IMAGE_ID = keccak256("image");
    uint32 internal constant MAX_UNITS = 10;
    uint128 internal constant UNIT_PRICE = 100;
    uint256 internal constant STEPS_PER_UNIT = 1000;
    bytes internal output = hex"56e612d613f907d4fd08";
    bytes internal seal = hex"e71e6620deadbeef";
    uint256 internal steps = 89;

    bytes32 internal id;
    uint64 internal deadline;

    function setUp() external {
        token = new MockERC20();
        mock = new MockVerifier();
        deadline = uint64(block.timestamp + 1 hours);
        uint64 validUntil = uint64(block.timestamp + 1 days);
        t4 = new T4Settlement(
            address(token), address(mock), codehashOf(address(mock)), IMAGE_ID, validUntil, STEPS_PER_UNIT
        );
        token.mint(address(this), 1_000_000);
        token.approve(address(t4), type(uint256).max);
        id = _freshRequest();
    }

    // ---- helpers ---------------------------------------------------------------------------

    function codehashOf(address a) internal returns (bytes32 h) {
        assembly {
            h := extcodehash(a)
        }
    }

    function _freshRequest() internal returns (bytes32 rid) {
        rid = t4.request(MODEL_ROOT, QUERY, PARAMS, MAX_UNITS, UNIT_PRICE, deadline, prover);
    }

    function _tag() internal pure returns (bytes32) {
        return keccak256("cif18/t4/journal/v1");
    }
    function _spec() internal pure returns (bytes32) {
        return keccak256("cif18/spec/qvm/v1");
    }

    /// The canonical journal for a given request id and step count, binding this test's request.
    function _journal(bytes32 rid, uint256 st) internal view returns (bytes memory) {
        return abi.encode(
            _tag(), block.chainid, address(t4), rid, _spec(), MODEL_ROOT, QUERY, PARAMS, keccak256(output), st
        );
    }
    function _canon() internal view returns (bytes memory) {
        return _journal(id, steps);
    }

    // ---- T4-1: escrow and id derivation ----------------------------------------------------

    function testT4_1_idMatchesHubDerivation() external view {
        bytes32 expected =
            keccak256(abi.encode(keccak256("cif15/request"), block.chainid, address(t4), address(this), uint256(0)));
        assertEq(expected, id, "id must equal CifTypes.requestId for the same inputs");
    }

    function testT4_1_escrowIsExactlyUnitPriceTimesMaxUnits() external view {
        assertEq(token.balanceOf(address(t4)), uint256(UNIT_PRICE) * MAX_UNITS, "escrow pulled");
    }

    function testT4_1_zeroPriceReverts() external {
        vm.expectRevert(abi.encodeWithSelector(T4Settlement.BadRequest.selector, uint8(7)));
        t4.request(MODEL_ROOT, QUERY, PARAMS, MAX_UNITS, 0, deadline, prover);
    }

    function testT4_1_zeroMaxUnitsReverts() external {
        vm.expectRevert(abi.encodeWithSelector(T4Settlement.BadRequest.selector, uint8(7)));
        t4.request(MODEL_ROOT, QUERY, PARAMS, 0, UNIT_PRICE, deadline, prover);
    }

    function testT4_1_deadlineInPastReverts() external {
        vm.expectRevert(abi.encodeWithSelector(T4Settlement.BadRequest.selector, uint8(8)));
        t4.request(MODEL_ROOT, QUERY, PARAMS, MAX_UNITS, UNIT_PRICE, uint64(block.timestamp), prover);
    }

    function testT4_1_zeroCommitmentReverts() external {
        vm.expectRevert(abi.encodeWithSelector(T4Settlement.BadRequest.selector, uint8(6)));
        t4.request(0, QUERY, PARAMS, MAX_UNITS, UNIT_PRICE, deadline, prover);
    }

    // ---- T4-2: the journal binds this request ----------------------------------------------

    function testT4_2_wrongChain() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid + 1, address(t4), id, _spec(), MODEL_ROOT, QUERY, PARAMS, keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.WrongChain.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_2_wrongSettlement() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(0x123), id, _spec(), MODEL_ROOT, QUERY, PARAMS, keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.WrongSettlement.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_2_wrongRequestId() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(t4), bytes32(uint256(id) + 1), _spec(), MODEL_ROOT, QUERY, PARAMS,
            keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.RequestMismatch.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_2_wrongSpec() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(t4), id, keccak256("other-spec"), MODEL_ROOT, QUERY, PARAMS,
            keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.WrongSpec.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_2_wrongModelRoot() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(t4), id, _spec(), keccak256("other-model"), QUERY, PARAMS,
            keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.RequestMismatch.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_2_wrongQuery() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(t4), id, _spec(), MODEL_ROOT, keccak256("other-query"), PARAMS,
            keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.RequestMismatch.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_2_wrongParams() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(t4), id, _spec(), MODEL_ROOT, QUERY, keccak256("other-params"),
            keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.RequestMismatch.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_2_unknownRequest() external {
        vm.expectRevert(abi.encodeWithSelector(T4Settlement.UnknownRequest.selector, bytes32(uint256(0xAB))));
        t4.settle(bytes32(uint256(0xAB)), output, seal, _canon());
    }

    // ---- T4-3: canonical journal -----------------------------------------------------------

    function testT4_3_journal319Reverts() external {
        bytes memory c = _canon();
        bytes memory j = new bytes(319);
        for (uint256 i; i < 319; i++) {
            j[i] = c[i];
        }
        vm.expectRevert(T4Settlement.BadJournal.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_3_journal321Reverts() external {
        bytes memory j = abi.encodePacked(_canon(), bytes1(0));
        vm.expectRevert(T4Settlement.BadJournal.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_3_nonCanonicalSettlementPadding() external {
        bytes memory j = _canon();
        // word 2 (settlement) sits at bytes 64..96; canonical addresses left-pad with 12 zero
        // bytes. Dirty the first upper byte so decode+re-encode is not byte-identical.
        j[64] = 0x01;
        vm.expectRevert(T4Settlement.BadJournal.selector);
        t4.settle(id, output, seal, j);
    }

    // ---- T4-4: verifier pinned by code, then the proof -------------------------------------

    function testT4_4_wrongVerifierCodehash() external {
        T4Settlement bad =
            new T4Settlement(address(token), address(mock), bytes32(0), IMAGE_ID, uint64(block.timestamp + 1 days), STEPS_PER_UNIT);
        token.mint(address(this), 1_000);
        token.approve(address(bad), type(uint256).max);
        bytes32 id2 = bad.request(MODEL_ROOT, QUERY, PARAMS, MAX_UNITS, UNIT_PRICE, deadline, prover);
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(bad), id2, _spec(), MODEL_ROOT, QUERY, PARAMS, keccak256(output), steps
        );
        vm.expectRevert(T4Settlement.WrongVerifier.selector);
        bad.settle(id2, output, seal, j);
    }

    function testT4_4_verifierReverts() external {
        mock.setMode(1);
        vm.expectRevert(T4Settlement.BadProof.selector);
        t4.settle(id, output, seal, _canon());
    }

    function testT4_4_verifierReturnsData() external {
        mock.setMode(2);
        vm.expectRevert(T4Settlement.BadProof.selector);
        t4.settle(id, output, seal, _canon());
    }

    // ---- T4-5: output ----------------------------------------------------------------------

    function testT4_5_emptyOutput() external {
        vm.expectRevert(T4Settlement.EmptyOutput.selector);
        t4.settle(id, "", seal, _canon());
    }

    function testT4_5_outputMismatch() external {
        bytes memory j = abi.encode(
            _tag(), block.chainid, address(t4), id, _spec(), MODEL_ROOT, QUERY, PARAMS, keccak256("wrong-output"),
            steps
        );
        vm.expectRevert(T4Settlement.OutputMismatch.selector);
        t4.settle(id, output, seal, j);
    }

    function testT4_5_storedCommitmentIsHubFormula() external {
        t4.settle(id, output, seal, _canon());
        bytes32 expected = keccak256(abi.encode(keccak256("cif15/output"), id, keccak256(output)));
        assertEq(t4.getRequest(id).outputCommitment, expected, "commitment must be the hub's own formula");
        assertEq(t4.getRequest(id).steps, steps, "steps stored");
    }

    // ---- T4-6: metering --------------------------------------------------------------------

    function testT4_6_zeroSteps() external {
        bytes32 id2 = _freshRequest();
        vm.expectRevert(T4Settlement.BadSteps.selector);
        t4.settle(id2, output, seal, _journal(id2, 0));
    }

    function testT4_6_unitsCeil89() external {
        uint256 proverBefore = token.balanceOf(prover);
        t4.settle(id, output, seal, _canon()); // steps=89 -> units=1 -> charged=100
        assertEq(token.balanceOf(prover), proverBefore + 100, "charged = units*unitPrice");
    }

    function testT4_6_unitsCeil1001() external {
        bytes32 id2 = _freshRequest();
        uint256 proverBefore = token.balanceOf(prover);
        t4.settle(id2, output, seal, _journal(id2, 1001)); // units=2 -> charged=200
        assertEq(token.balanceOf(prover), proverBefore + 200, "ceil(1001/1000)=2");
    }

    function testT4_6_overBudget() external {
        bytes32 id2 = _freshRequest();
        // steps=11000 -> units=11 > maxUnits=10
        vm.expectRevert(T4Settlement.OverBudget.selector);
        t4.settle(id2, output, seal, _journal(id2, 11000));
    }

    function testT4_6_chargeAndRefund() external {
        uint256 proverBefore = token.balanceOf(prover);
        uint256 reqBefore = token.balanceOf(address(this));
        t4.settle(id, output, seal, _canon()); // charged=100, refund=900
        assertEq(token.balanceOf(prover), proverBefore + 100, "prover paid");
        assertEq(token.balanceOf(address(this)), reqBefore + 900, "remainder refunded");
    }

    // ---- T4-7: window ----------------------------------------------------------------------

    function testT4_7_expired() external {
        vm.warp(uint256(t4.validUntil()) + 1);
        vm.expectRevert(T4Settlement.Expired.selector);
        t4.settle(id, output, seal, _canon());
    }

    function testT4_7_pastDeadline() external {
        vm.warp(uint256(deadline) + 1); // past deadline, still within validUntil
        vm.expectRevert(T4Settlement.PastDeadline.selector);
        t4.settle(id, output, seal, _canon());
    }

    // ---- T4-8: one settlement, refund path --------------------------------------------------

    function testT4_8_secondSettleNotOpen() external {
        t4.settle(id, output, seal, _canon());
        vm.expectRevert(abi.encodeWithSelector(T4Settlement.NotOpen.selector, id, T4Settlement.Status.Settled));
        t4.settle(id, output, seal, _canon());
    }

    function testT4_8_refundBeforeDeadline() external {
        vm.expectRevert(T4Settlement.NotYetExpired.selector);
        t4.refund(id);
    }

    function testT4_8_refundAfterDeadline() external {
        vm.warp(uint256(deadline) + 1);
        uint256 reqBefore = token.balanceOf(address(this));
        t4.refund(id);
        assertEq(token.balanceOf(address(this)), reqBefore + uint256(UNIT_PRICE) * MAX_UNITS, "escrow returned");
        assertEq(uint8(t4.getRequest(id).status), uint8(T4Settlement.Status.Expired), "marked Expired");
    }

    function testT4_8_refundCannotFollowSettlement() external {
        t4.settle(id, output, seal, _canon());
        vm.warp(uint256(deadline) + 1);
        vm.expectRevert(abi.encodeWithSelector(T4Settlement.NotOpen.selector, id, T4Settlement.Status.Settled));
        t4.refund(id);
    }

    function testT4_8_payeeIsProver() external {
        uint256 proverBefore = token.balanceOf(prover);
        t4.settle(id, output, seal, _canon());
        assertGt(token.balanceOf(prover), proverBefore, "the one payee is the prover");
    }

    // ---- happy path + T4-9 (1-of-1 default) -------------------------------------------------

    function testSettleHappyPath() external {
        t4.settle(id, output, seal, _canon());
        assertEq(uint8(t4.getRequest(id).status), uint8(T4Settlement.Status.Settled), "settled");
        assertEq(t4.getRequest(id).steps, steps, "steps stored");
        bytes32 expected = keccak256(abi.encode(keccak256("cif15/output"), id, keccak256(output)));
        assertEq(t4.getRequest(id).outputCommitment, expected, "commitment stored");
    }
}