// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

// r72 matching-parameter re-prove — the settle arm the re-proved seal must satisfy.
// Phase 1 (this run): testReproveParams prints (chainId, address(t4), requestId) so the
// re-prove head.bin binds exactly this deployment's context words. Phase 5 adds the settle()
// test once the re-proved seal + journal exist. New file only: T4Settlement.t.sol (f035007b…)
// and T4OnChainVerify.t.sol (8901d97e…) are pinned and untouched.

import {Test} from "forge-std/Test.sol";
import {T4Settlement} from "../src/T4Settlement.sol";
import {ControlID, RiscZeroGroth16Verifier} from "../src/groth16/RiscZeroGroth16Verifier.sol";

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

contract T4RealSealSettleTest is Test {
    MockERC20 internal token;
    RiscZeroGroth16Verifier internal verifier;
    T4Settlement internal t4;

    address internal prover = address(0xB0B);
    // Real r71 values (journal words 5/6/7). The re-prove keeps model.bin/query.bin fixed, so
    // these stay; only the head's context words (chainId/settlement/requestId) change.
    bytes32 internal constant MODEL_ROOT = 0x4589ce973d695cd6b46df9df6d14a4cfe8e04207dd4f1a3e4314e44222c7597e;
    bytes32 internal constant QUERY      = 0x925889e3768fe5b8224dbcacc48ed073370549e1f047a861510936db312f3d38;
    bytes32 internal constant PARAMS     = 0x5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a;
    bytes32 internal constant IMAGE_ID   = 0x93d80d3a668dd83bf36fcb7beced2e8e8186705940a5c53589746bf34fbdc055;
    uint32  internal constant MAX_UNITS  = 10;
    uint128 internal constant UNIT_PRICE = 100;
    uint256 internal constant STEPS_PER_UNIT = 1000;

    bytes32 internal id;
    uint64  internal deadline;

    function setUp() external {
        token = new MockERC20();
        verifier = new RiscZeroGroth16Verifier(ControlID.CONTROL_ROOT, ControlID.BN254_CONTROL_ID);
        deadline = uint64(block.timestamp + 1 hours);
        uint64 validUntil = uint64(block.timestamp + 1 days);
        t4 = new T4Settlement(
            address(token), address(verifier), codehashOf(address(verifier)), IMAGE_ID, validUntil, STEPS_PER_UNIT
        );
        token.mint(address(this), 1_000_000);
        token.approve(address(t4), type(uint256).max);
        id = t4.request(MODEL_ROOT, QUERY, PARAMS, MAX_UNITS, UNIT_PRICE, deadline, prover);
    }

    function codehashOf(address a) internal returns (bytes32 h) {
        assembly {
            h := extcodehash(a)
        }
    }

    // Phase 1: the three context words head.bin must bind. Deterministic across runs.
    function testReproveParams() external {
        emit log_named_uint("chainId", block.chainid);
        emit log_named_address("settlement(address_t4)", address(t4));
        emit log_named_bytes32("requestId", id);
    }

    // Mirror of T4Settlement.Tier4Settled (byte-identical signature) so vm.expectEmit can compare
    // the event t4.settle emits. Solidity cannot emit another contract's event, so we declare it
    // here; expectEmit matches on topic0 (event signature), topics and data.
    event Tier4Settled(
        bytes32 indexed id,
        bytes32 outputDigest,
        bytes32 outputCommitment,
        uint256 steps,
        uint256 units,
        uint256 charged,
        uint256 refunded
    );

    // Phase 5: the genuine settle arm. The re-proved seal + journal (Phase 4 wrap; WRAP-RECEIPT-12)
    // settle against the REAL vendored risc0 Groth16 verifier, so a passing settle is a
    // cryptographic Groth16 verification (T4-4), not a mock control-flow check. Closes C-T4-03.
    function testSettleWithReprovedSeal() external {
        bytes memory output  = hex"56e612d613f907d4fd08";
        bytes memory seal    = hex"e71e662007f1126be9b99a16de4a069479afedada0cb207b3e50f6938b764e2090ed40a6162f916f9da81d654ef1ab942842af310d07ecb862a4f7a0430c2ff376603f74301e35dd6619a5e573e3392e53678b8be84a5f15e0110884ab7c303757ee29bd0534654561b40587d4a1c4e3053c5af8080deb96546a49d14b5fe721d5dc40750070ca04ad7d00b9a357fc6000e0c4eebc499fade6415a60b85e30df83b3c7f209e56660bc7238fbe56f796ca4f2a9c66c3af5cd9e3428391cb9121408cca96609f7d09ae36ac03f79c0126f60895854971be3c27e0ac691b4d89f8aeae4fae82b71f09d66e60512429b4ed510838c433050d1369cad4ad1917a723461aeea85";
        bytes memory journal = hex"4c5f251c9cf6d12ab3db2e3a407d3e1834296dbd5cf993496dc9d5fbdd20b69c0000000000000000000000000000000000000000000000000000000000007a69000000000000000000000000f62849f9a0b5bf2913b396098f7c7019b51a820ab95cb36f98c9918fac3fa775f14d9b909d289203f4ccae6849763fc17bf44095538f87c1059b06f4d482e54c5c986cb2301e336bb92042013a7209a6ff8fb8314589ce973d695cd6b46df9df6d14a4cfe8e04207dd4f1a3e4314e44222c7597e925889e3768fe5b8224dbcacc48ed073370549e1f047a861510936db312f3d385a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a61d57e195d6aeb2302c0d59affaa1fbfa0f465b25832c4dea8c7d8100402c5f20000000000000000000000000000000000000000000000000000000000000059";

        // Decode the 320-byte journal into its 10 words, exactly as the settlement contract does.
        (bytes32 tagW, bytes32 chainIdW, bytes32 settleW, bytes32 reqIdW, bytes32 specIdW,
         bytes32 modelRootW, bytes32 queryW, bytes32 paramsW, bytes32 outDigestW, bytes32 stepsW)
            = abi.decode(journal, (bytes32, bytes32, bytes32, bytes32, bytes32, bytes32,
                                 bytes32, bytes32, bytes32, bytes32));

        // Structural: the output digest is journal word 8; words 1/2/3 bind this exact deployment.
        assertEq(keccak256(output), outDigestW, "keccak256(output) must equal journal outputDigest (word 8)");
        assertEq(uint256(chainIdW), uint256(31337), "journal chainId must be 31337 (anvil)");
        assertEq(settleW, bytes32(uint256(uint160(address(t4)))), "journal settlement word must bind address(t4)");
        assertEq(reqIdW, id, "journal requestId must bind this request");

        // Hub commitment formula (T4Settlement D_OUTPUT) + expected event payload.
        bytes32 dOutput = keccak256("cif15/output");
        bytes32 expectedCommitment = keccak256(abi.encode(dOutput, id, keccak256(output)));

        uint256 proverBefore = token.balanceOf(prover);
        uint256 reqBefore = token.balanceOf(address(this));

        // steps=89 -> units=ceil(89/1000)=1 -> charged=1*100=100, refund=escrow(10*100)-100=900.
        vm.expectEmit(true, false, false, true);
        emit Tier4Settled(id, keccak256(output), expectedCommitment, 89, 1, 100, 900);

        // The genuine settle: the real verifier cryptographically verifies the re-proved seal.
        t4.settle(id, output, seal, journal);

        assertEq(uint8(t4.getRequest(id).status), uint8(2), "status must be Settled");
        assertEq(token.balanceOf(prover), proverBefore + 100, "prover charged units*unitPrice = 100");
        assertEq(token.balanceOf(address(this)), reqBefore + 900, "requester refunded 900");
    }

    // Negative control (mutation): one flipped bit in the Groth16 proof body must make the real
    // verifier reject, so this settle reverts. With the passing genuine settle above, this proves
    // C-T4-03's settlement is real cryptographic verification, not a no-op / always-accept verifier.
    function testSettleRejectsCorruptedSeal() external {
        bytes memory output  = hex"56e612d613f907d4fd08";
        bytes memory journal = hex"4c5f251c9cf6d12ab3db2e3a407d3e1834296dbd5cf993496dc9d5fbdd20b69c0000000000000000000000000000000000000000000000000000000000007a69000000000000000000000000f62849f9a0b5bf2913b396098f7c7019b51a820ab95cb36f98c9918fac3fa775f14d9b909d289203f4ccae6849763fc17bf44095538f87c1059b06f4d482e54c5c986cb2301e336bb92042013a7209a6ff8fb8314589ce973d695cd6b46df9df6d14a4cfe8e04207dd4f1a3e4314e44222c7597e925889e3768fe5b8224dbcacc48ed073370549e1f047a861510936db312f3d385a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a61d57e195d6aeb2302c0d59affaa1fbfa0f465b25832c4dea8c7d8100402c5f20000000000000000000000000000000000000000000000000000000000000059";
        bytes memory seal    = hex"e71e662007f1126be9b99a16de4a069479afedada0cb207b3e50f6938b764e2090ed40a6162f916f9da81d654ef1ab942842af310d07ecb862a4f7a0430c2ff376603f74301e35dd6619a5e573e3392e53678b8be84a5f15e0110884ab7c303757ee29bd0534654561b40587d4a1c4e3053c5af8080deb96546a49d14b5fe721d5dc40750070ca04ad7d00b9a357fc6000e0c4eebc499fade6415a60b85e30df83b3c7f209e56660bc7238fbe56f796ca4f2a9c66c3af5cd9e3428391cb9121408cca96609f7d09ae36ac03f79c0126f60895854971be3c27e0ac691b4d89f8aeae4fae82b71f09d66e60512429b4ed510838c433050d1369cad4ad1917a723461aeea85";
        seal[10] ^= 0x01; // flip one bit in the proof body (past the 4-byte selector e71e6620)
        vm.expectRevert(T4Settlement.BadProof.selector);
        t4.settle(id, output, seal, journal);
    }
}
