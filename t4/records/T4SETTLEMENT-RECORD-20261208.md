# T4Settlement — build and control-flow test record

- **Recorded:** timestamp obtained 2026-12-08T20:25:49Z (`/usr/bin/date -u`, command-printed at preparation time).
- **Lane:** chainlink (this thread).
- **Project:** `$M` = forge project `r72-onchain-verify-20261208` under `$S/next-cut`.
- **Deliverable:** `T4Settlement.sol` (first-party contract) + `T4Settlement.t.sol` (hand-written
  control-flow test), built and tested to the specification in `R72-ROADMAP-20261208.md` §3.

## 1. Result

- **Compile:** solc 0.8.26, forge 1.5.1-stable — **0 errors** (lint notes only). Pins: `via_ir`,
  `evm_version=cancun`, optimizer 200 runs, `offline=true`, `ffi=false`, `bytecode_hash=none`.
- **Tests:** `T4Settlement.t.sol` **36/36 passed**; `T4OnChainVerify.t.sol` **2/2 passed**;
  **full project suite 38 passed, 0 failed, 0 skipped** (`full-suite-r1.log`).
- This moves **C-T4-02 → TESTED** (enforcement of T4-1..T4-8 is proven by control flow). It does
  **not** prove a real proof settles — see the honest boundary in §7, which this record does not skip.

## 2. Files (sha256 + size, command-printed)

| File | sha256 | bytes | role |
|---|---|---|---|
| `src/T4Settlement.sol` | `d1b3fcc060a31751256b58b22d9277a7457ed8dd902633f771b98a57e2ce689d` | 14,267 | first-party contract (current, post-fix) |
| `test/T4Settlement.t.sol` | `f035007b752c19b024ad879252556e8bcc13a7effae738957a9ee38ca646f25e` | 16,316 | hand-written control-flow test |
| `test/T4OnChainVerify.t.sol` | `8901d97ea8e9189c8b999f2089bb1ee42b8102e2607b9cf58668e172cbbede10` | 3,977 | generated; unchanged; `derive-test.py` is source of truth |
| `derive-test.py` | `29748ba5d486b8d5ac8fda4cf31e1d79670a4c4dcf1e7289a96723c0c67a1ef8` | 5,166 | generator for the on-chain verify test |

Iteration logs — each re-run wrote a NEW log; earlier logs are kept as evidence:

| log | sha256 | bytes | outcome |
|---|---|---|---|
| `t4settlement-r1.log` | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` (empty) | 0 | heavy-lock timeout; no compile ran |
| `t4settlement-r2.log` | `6e8cc9c1698934f76111efbf3c142e2881c9fc75784c3d115c76399d43e70f30` | 870 | compile FAILED: 1 error (7407) + 1 warning (8760) |
| `t4settlement-r3.log` | `9a2b438203591d4f345124aece20ace314865e854ef87190b8e2020e36a5f736` | 23,052 | compile OK (0 errors); 35/36 — padding test failed |
| `t4settlement-r4.log` | `fd057b29347f72a84bb9f4a150e6a1eea2f293d9ce315167298b5aa1f6515b8d` | 22,687 | compile OK (0 errors); **36/36** |
| `full-suite-r1.log` | `e83c67c1be899293c9fc58334d5f1214f06c339c1e857c67fb283d26dc28425d` | 2,436 | **38/38** (2 on-chain + 36 T4Settlement) |
| `onchain-test-r2.log` | `fed376b5d48f66f7586fb92c0dd4ef57e0d07fd1d40031d8138fc5357675e4f6` | 18,669 | on-chain verify 2/2 (cross-reference, §8) |

## 3. Iteration history (what failed, and why)

- **r2 — compile failed.** solc reported exactly:
  - `Error (7407)` at `63:48` — `bytes4 internal constant VERIFY_SELECTOR = keccak256(...)`:
    `bytes32` is not implicitly convertible to `bytes4`. **Fix:** added the `bytes4(...)` cast.
  - `Warning (8760)` at `271:9` — local `uint256 refund` shadowed `function refund(bytes32)`.
    **Fix:** renamed the local to `refundAmount` (decl 271, uses 278/283). The event field
    `refunded` and `function refund` were left alone.
  - (The r2 log shows **one** error and **one** warning; the count here is read off the log, not recalled.)
- **r3 — compile succeeded (0 errors), but `testT4_3_nonCanonicalSettlementPadding` failed:**
  `[FAIL: call reverted as expected, but without data]` (gas 22773); `Suite result: FAILED. 35 passed; 1 failed`.
  Root cause: the first implementation decoded journal word 2 (settlement) as `address`. Under
  solc 0.8.26 `abi.decode(..., address)` enforces address cleanliness, so a dirty word (non-zero
  upper 96 bits) makes the **decoder itself** revert with empty data — before the contract's
  re-encode comparison (which would emit `BadJournal`) could run. The revert was observed but
  carried no data, so the test's `expectRevert(BadJournal.selector)` did not match.
- **r4 — 36/36.** Decode redesign (§4.3): word 2 is decoded as `bytes32`, and the contract's own
  cleanliness gate emits `BadJournal` before any cast. `uint256(bytes32)` compiles cleanly under 0.8.26.

## 4. Design decisions

### 4.1 Self-contained contract body
No OpenZeppelin or risc0 imports in the contract body: the ERC20 surface (`IERC20`) and the
`verify` selector are inlined; the verifier is injected at construction and pinned by
`EXTCODEHASH`. Rationale: `T4Settlement` is a separate immutable contract — `InferenceHub`
refuses any tier but 1/2/3 and has no verifier call path — so tier 4 settles through its own
request and escrow and the hub stays untouched.

### 4.2 Ships the 1-of-1 default only
`T4Settlement` pins exactly one `(verifier, codehash, imageId)` tuple. k-of-m (T4-9) is a
**deployment composition option** (an outer aggregator over several deployments), not quorum
logic inside this contract; no quorum logic was added. This is a scope statement, not an omission.

### 4.3 T4-3 canonicality is gated by the contract, not the ABI decoder
Journal word 2 (settlement address) is decoded as `bytes32 settlementWord`, then:

```solidity
// T4-3 canonical settlement: an address word must carry zero upper 96 bits. Dirty
// padding is non-canonical; refuse it here with BadJournal before any cast, so this
// contract's own check, not the ABI decoder's bare revert, is the gate.
if (uint256(settlementWord) >> 160 != 0) revert BadJournal();
address settlementAddr = address(uint160(uint256(settlementWord)));
```

Rationale: decoding as `address` lets solc's decoder revert **empty** on dirty padding
(uninformative, and the re-encode check never runs). Decoding as `bytes32` and re-encoding
*that* would round-trip and miss the dirty word entirely. The explicit gate makes `BadJournal`
the single source of truth. The re-encode comparison
(`keccak256(reencoded) != keccak256(journal)`, line 240) is kept as defence-in-depth —
effectively redundant for the address word but harmless, and it still catches any other
byte-level deviation. The cast `settlementAddr` is used in the re-encode and in the T4-2
`WrongSettlement` check.

### 4.4 Push payments, not the hub's pull `claimable` pattern
`settle` transfers to the prover, then the escrow remainder to the requester, with
checks-effects-interactions (state set before transfers; no reentrancy lock needed). `request`
uses `transferFrom` plus a balance-delta check (`TokenMisbehaved` on mismatch), so the escrow is
exactly `unitPrice * maxUnits`.

### 4.5 `validUntil` is an immutable constructor parameter (global horizon)
Distinct from the per-request `deadline`. `settle` checks `validUntil` → `Expired` (line 213)
before `deadline` → `PastDeadline` (line 214); `refund` is gated only on `deadline`
(`NotYetExpired` before it, line 294).

### 4.6 The verifier call passes `sha256(journal)` as the journalDigest
`settle` calls `verify(seal, imageId, sha256(journal))` (line 269), consistent with the proven
r71 on-chain verification and with **erratum 36** (journalDigest is sha256, not keccak256 as
`SPEC.md` L1282 / `SPEC-RULES.md` L711 state). The contract matches the proven primitive.

### 4.7 Three errors added beyond the §3.2 falsifier vocabulary
`ZeroProver`, `ZeroStepsPerUnit`, `BadSteps` are correctness/observability additions, **not rule
deviations** — none of T4-1..T4-9 changes:
- `ZeroProver` — guards `verifier_ == 0` (constructor) and `prover == 0` (`request`): a zero
  payee would silently send funds to `address(0)` / make the proof unverifiable.
- `ZeroStepsPerUnit` — guards `stepsPerUnit_ == 0` (constructor): a fail-fast named error instead
  of a division-by-zero panic in `ceil(steps / stepsPerUnit)`.
- `BadSteps` — gives T4-6's `steps < 1` falsifier a named, observable error instead of folding it
  into `BadJournal`.

The full contract error vocabulary is 20 custom errors (command-printed from the source):
`BadRequest(uint8)`, `TokenMisbehaved`, `ZeroProver`, `ZeroStepsPerUnit`, `UnknownRequest(bytes32)`,
`NotOpen(bytes32,Status)`, `BadJournal`, `BadSteps`, `WrongChain`, `WrongSettlement`, `WrongSpec`,
`RequestMismatch`, `WrongVerifier`, `BadProof`, `EmptyOutput`, `OutputMismatch`, `OverBudget`,
`Expired`, `PastDeadline`, `NotYetExpired`.

## 5. Falsifier → test mapping (R72-ROADMAP §3.2; gas from `full-suite-r1.log`)

The journal is 320 B, `abi.encode` of ten static words — tag, chainId, settlement, requestId,
specId, modelRoot, queryCommitment, paramsDigest, outputDigest, steps. Word 2 (settlement) spans
bytes 64..96; the padding test dirties `j[64]`, the most-significant byte of that word.

### T4-1 — request, escrow, id derivation
| falsifier | test | expected | gas |
|---|---|---|---|
| escrow == `unitPrice * maxUnits` | `testT4_1_escrowIsExactlyUnitPriceTimesMaxUnits` | `token.balanceOf(t4)` == `unitPrice * maxUnits` | 13899 |
| derived `id` == `CifTypes.requestId` | `testT4_1_idMatchesHubDerivation` | `keccak256(abi.encode(D_REQUEST, chainid, address(this), msg.sender, nonce))` | 8944 |
| zero price / zero maxUnits | `testT4_1_zeroPriceReverts`, `testT4_1_zeroMaxUnitsReverts` | `BadRequest(7)` (`CIF_REQ_PRICE`) | 14502 / 13712 |
| zero commitment | `testT4_1_zeroCommitmentReverts` | `BadRequest(6)` (`CIF_REQ_EMPTY_COMMITMENT`) | 13482 |
| deadline in the past | `testT4_1_deadlineInPastReverts` | `BadRequest(8)` (`CIF_REQ_DEADLINE`) | 12483 |

The contract computes `escrow = unitPrice * maxUnits` internally; a `transferFrom` /
balance-delta mismatch reverts `TokenMisbehaved`. The positive test is a `view` run after `setUp`
has executed `request`, and it asserts the contract's token balance equals `unitPrice * maxUnits`
exactly.

### T4-2 — the journal binds this request
| falsifier | test | expected | gas |
|---|---|---|---|
| wrong chain word | `testT4_2_wrongChain` | `WrongChain` | 23699 |
| wrong settlement word | `testT4_2_wrongSettlement` | `WrongSettlement` | 24084 |
| wrong requestId word | `testT4_2_wrongRequestId` | `RequestMismatch` | 23425 |
| wrong spec word | `testT4_2_wrongSpec` | `WrongSpec` | 23765 |
| wrong modelRoot word | `testT4_2_wrongModelRoot` | `RequestMismatch` | 26122 |
| wrong query word | `testT4_2_wrongQuery` | `RequestMismatch` | 28303 |
| wrong params word | `testT4_2_wrongParams` | `RequestMismatch` | 30264 |
| unknown request id | `testT4_2_unknownRequest` | `UnknownRequest(0xAB)` | 22574 |

Wrong model/query/params words all map to `RequestMismatch` (the journal word does not match the
request's stored field). The §3.2 named-error set (WrongChain, WrongSettlement, UnknownRequest,
WrongSpec, RequestMismatch) covers every wrong-word class. The non-Open / expired-window refusals
named in §3.2 are the same code paths tested under T4-7 and T4-8 (lines 210, 213, 214).

### T4-3 — canonical journal
| falsifier | test | expected | gas |
|---|---|---|---|
| 319-byte journal | `testT4_3_journal319Reverts` | `BadJournal` | 93816 |
| 321-byte journal | `testT4_3_journal321Reverts` | `BadJournal` | 23101 |
| non-canonical settlement padding | `testT4_3_nonCanonicalSettlementPadding` | `BadJournal` | 22867 |

The `steps`-padding sub-case is **vacuous** — see §6.

### T4-4 — verifier pinned by code
| falsifier | test | expected | gas |
|---|---|---|---|
| `EXTCODEHASH` != pinned codehash | `testT4_4_wrongVerifierCodehash` | `WrongVerifier` | 1248100 |
| verifier reverts | `testT4_4_verifierReverts` | `BadProof` | 59868 |
| verifier returns data | `testT4_4_verifierReturnsData` | `BadProof` | 59845 |

The real risc0 `verify` is `void` (reverts on failure, returns nothing on success), so "answers
false" is not a distinct return path: a verifier signalling false reverts (caught by `!ok`), and a
misbehaving verifier returning data is caught by `ret.length != 0`. `BadProof` covers both.

### T4-5 — output
| falsifier | test | expected | gas |
|---|---|---|---|
| empty output | `testT4_5_emptyOutput` | `EmptyOutput` | 30130 |
| `keccak256(output)` != journal digest | `testT4_5_outputMismatch` | `OutputMismatch` | 29486 |
| stored commitment == hub formula | `testT4_5_storedCommitmentIsHubFormula` | `keccak256(abi.encode(D_OUTPUT, id, keccak256(output)))` | 133467 |

### T4-6 — metering
| falsifier | test | expected | gas |
|---|---|---|---|
| `steps < 1` | `testT4_6_zeroSteps` | `BadSteps` | 191061 |
| `units = ceil(89/1000) = 1` | `testT4_6_unitsCeil89` | charge accounting | 131314 |
| `units = ceil(1001/1000) = 2` | `testT4_6_unitsCeil1001` | charge accounting | 269166 |
| `units > maxUnits` | `testT4_6_overBudget` | `OverBudget` | 190975 |
| charge `= units*unitPrice`, remainder refunded | `testT4_6_chargeAndRefund` | accounting | 133792 |

### T4-7 — window
| falsifier | test | expected | gas |
|---|---|---|---|
| `block.timestamp > validUntil` | `testT4_7_expired` | `Expired` | 23678 |
| `block.timestamp > deadline` | `testT4_7_pastDeadline` | `PastDeadline` | 24737 |

### T4-8 — one settlement, refund path
| falsifier | test | expected | gas |
|---|---|---|---|
| second `settle` of same id | `testT4_8_secondSettleNotOpen` | `NotOpen(id, Settled)` | 129570 |
| refund before deadline | `testT4_8_refundBeforeDeadline` | `NotYetExpired` | 13085 |
| refund after deadline pays requester | `testT4_8_refundAfterDeadline` | requester credited | 52884 |
| refund cannot follow a settlement | `testT4_8_refundCannotFollowSettlement` | `NotOpen(id, Settled)` | 128948 |
| payee is the prover, one address | `testT4_8_payeeIsProver` | prover credited | 131384 |

### T4-9 — k-of-m
Deployment option only; `1`-of-`1` is the default and the contract pins one verifier by codehash
(§4.2). No quorum logic exists in this contract, so there is no dedicated test — recorded as a
scope boundary, not a gap.

### Happy path
`testSettleHappyPath` (gas 138723) — end-to-end settle with the mock verifier.

## 6. The vacuous `steps`-padding sub-case (honest note)

§3.2's T4-3 falsifier lists "non-canonical padding in `settlement`/`steps`". Only the
`settlement` (address) sub-case is mechanically catchable: an address occupies 20 bytes inside a
32-byte word and the upper 12 bytes must be zero, so a dirty word is a detectable non-canonical
encoding (tested: `testT4_3_nonCanonicalSettlementPadding` dirties `j[64]`).

The `steps` sub-case is **vacuous**: `steps` is decoded as `uint256`, and `abi.encode` of a
`uint256` is always a canonical 32-byte big-endian word — every one of the 32 bytes carries the
value, and there is no padding inside it that could be non-canonical. A well-formed `abi.encode`
journal cannot carry a non-canonical `steps` word, so no test can falsify that sub-case. The
re-encode comparison (line 240) remains a catch-all for any byte-level deviation, but for `steps`
there is nothing for it to catch. This is recorded so the absence of a "steps padding" test is not
misread as a gap in coverage.

## 7. The honest boundary (R72-ROADMAP §3.1 — this is the part a careless record skips)

Two distinct claims; only one is carried by these tests:

1. **A control-flow test with a mock verifier proves `T4Settlement` *enforces* T4-1..T4-8** —
   escrow accounting, id derivation, canonical-journal rejection, codehash pinning, metering,
   window, one-settlement, refund. It does **not** prove a real proof settles, because the mock
   verifier accepts anything the test feeds it.
2. **The real r71 seal cannot be settled by a freshly deployed `T4Settlement`.** Its journal binds
   its prove-time parameters — chainId, settlement address, requestId — and T4-2 refuses "a journal
   from another chain, another settlement, another request." So the full real-proof settlement path
   requires **re-proving under parameters that match a deployment the test controls**. That re-prove
   is a prove-pipeline run, not a contract test, and it is the true closing condition for C-T4-03.

So: building and control-flow-testing `T4Settlement` moves **C-T4-02 → TESTED** and gives
**C-T4-03** a settlement contract, a tier-4 request, and on-chain enforcement of T4-1..T4-8 (and
1-of-1 T4-9). It does **not** by itself close C-T4-03's "no tier-4 request" clause with a real
proof; that needs the **matching-parameter re-prove** (R72-ROADMAP §5). The verification primitive
the re-prove would feed is already proven (`ONCHAIN-VERIFY-RECORD-20261208.md`,
`TIER4-VERIFICATION-RECORD-20261208.md`).

## 8. Provenance

- Every sha256, size, gas, count and timestamp in this record was printed by a command run on the
  bytes; none was hand-typed or recalled. The r2 error/warning count was read off `t4settlement-r2.log`
  (one error 7407, one warning 8760), not from a summary.
- Tools: forge 1.5.1-stable; solc 0.8.26
  (`~/.local/share/svm/0.8.26/solc-0.8.26`). `foundry.toml` pins solc 0.8.26, `evm_version=cancun`,
  `via_ir=true`, `optimizer_runs=200`, `offline=true`, `ffi=false`, `bytecode_hash=none`.
- Build/test ran in a capped `systemd-run --user --scope` (MemoryHigh 5G / MemoryMax 6G /
  MemorySwapMax 2G / CPUQuota 400% / RuntimeMaxSec 900, `nice -n 19`), **without** the shared heavy
  lock — a light job under the small-job containment rule.
- The vendored `src/` in `$M` is untouched; nothing under any r69/r70/r71 kit or tree was opened for
  write. `T4Settlement.sol` + `T4Settlement.t.sol` are first-party files added to `$M`.
- `T4OnChainVerify.t.sol` (2/2, gas 230427 / 233515) tests the **vendored** Groth16Verifier against
  the real r71 seal; it is generated by `derive-test.py` and was not modified by this work. Its
  green result in the full suite confirms the T4Settlement edits introduced no project-wide compile
  or pairing regression.
- Errata 36/37 are next-edition fixes (carried in the TIER4 and R72-ROADMAP records); they are not
  hotfixes to any frozen r69/r70/r71 byte.

## 9. Status

- **C-T4-02 → TESTED** (enforcement proven by control flow, mock verifier).
- **C-T4-03** → a settlement contract, a tier-4 request, and on-chain enforcement of T4-1..T4-8
  exist; the **closing condition remains the matching-parameter re-prove** (a real seal settling
  end-to-end against a test-controlled deployment).