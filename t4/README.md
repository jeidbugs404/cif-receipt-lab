# t4/ — tier-4 settlement source, tests and evidence

This directory carries the tier-4 settlement the r72 edition specified as a design (C-T4-02, C-T4-03). The
hub (`InferenceHub`) is untouched: it refuses every tier but 1/2/3 and has no verifier call path, so tier 4
settles here, with its own request and escrow.

## What ships

- `src/T4Settlement.sol` — the tier-4 contract. sha256 `d1b3fcc060a31751256b58b22d9277a7457ed8dd902633f771b98a57e2ce689d`
  (14,267 B). It enforces SPEC §8.5.5 rules T4-1 through T4-9 as a separate immutable contract.
- `src/groth16/RiscZeroGroth16Verifier.sol` — the vendored real risc0 Groth16 verifier. sha256
  `94396a7989abae664abab1c2f313b94a042f1b3ec52a843ddf5d4de3f9543fcd` (8,236 B). Alongside the public
  `groth16/Groth16Verifier.sol` interface and the ControlID/utility support files.
- `src/*.{rs,sol}`, `src/groth16/*.sol` — source files copied from the r71/r72 proof work; see the manifest
  below. The `.rs` files are the risc0 guest/host sources, inert to forge.
- `test/T4Settlement.t.sol` — 36 control-flow tests of T4-1 through T4-9 with a mock verifier. sha256
  `f035007b752c19b024ad879252556e8bcc13a7effae738957a9ee38ca646f25e` (16,316 B).
- `test/T4OnChainVerify.t.sol` — two real on-chain verifier tests. sha256
  `8901d97ea8e9189c8b999f2089bb1ee42b8102e2607b9cf58668e172cbbede10` (3,977 B).
- `test/T4RealSealSettle.t.sol` — three settlement-suite tests: one logs deployment parameters; one
  accepts the matching genuine re-proved seal on a deterministic local deployment; one rejects a
  one-bit mutation. sha256 `bbf17b317e9d9198773cf759e051b2654a7172377e0de344804da6f3e9a5e8c5` (9,754 B).
- `foundry.toml` — forge 1.5.1-stable, solc 0.8.26, via_ir, cancun, `libs = ["lib"]`. sha256
  `a39217a90f292e292730110442dd3f1549991ce40cd12d62b6796640b87eb30c`.
- `lib/` — copies of `contracts/lib/forge-std` and `contracts/lib/openzeppelin-5.4.0`, verified byte-identical
  with `diff -r`.
- `evidence/` — pinned outputs from the matching-parameter re-prove and the wrap, the settlement log, and the
  r73 full-suite log. See `MANIFEST.sha256` for the shas.
- `records/` — the technical closes: `C-T4-03-REALSEAL-CLOSE-20261209.md` and `T4SETTLEMENT-RECORD-20261208.md`.

## Build and test

```
cd t4
forge test -vv
```

Expected result: **41 tests passed, 0 failed, 0 skipped** — 36 control-flow; 2 verifier tests check
a seal with the canonical and reversed image IDs; 3 settlement-suite tests log deployment
parameters, accept the matching seal and reject a one-bit mutation. The recorded r73 run is
`evidence/r73-full-suite.log` (sha256
`6777ed3e028c832f12525c827940ad1dab0dc3cfde7cac77ce18ca5e0d9626f4`). The full-suite warnings are unused locals,
state mutability and an assembly helper; none changes the tested behaviour.

The genuine settlement log, `evidence/settle-forge-run3.log` (sha256
`11f7adf7b8244f881813cc9179ba85e62a4ab2701dc992cb253b676ea3790295`), records `3 passed; 0 failed; 0 skipped` with
`FORGE_EXIT=0`: positive settle gas 359,358 (escrow 1,000, charged 100, refunded 900), the one-bit-corrupted seal
reverts `BadProof` (gas 1,008,172,731), and `testReproveParams` matches the re-prove journal's chain/settlement/requestId.

## Evidence and boundary

- The re-prove (`evidence/PROVE-RECEIPT-reprove1.txt`, sha256
  `631867b8615dc34fc4e9e815c47672833dfe47e620056d164cf6de827db64581`): 22,020,096 cycles in 6,671.428493738 s,
  `verified true`, finished 2026-12-09T19:55:10Z.
- The wrap (`evidence/WRAP-RECEIPT-12.txt`, sha256
  `3136adb26c093b034c58f36820a1a98434347efa2c3b97292d059efac5625192`;
  `evidence/wrap.json`, sha256 `8ef95538382e8b9140cbbaf480e89b75372a8fd12d1af88a52c94be10c51f633`): 303.504380102 s,
  260-byte seal (sha256 `83ab6523dea2bc3795cc2516e73246288a4f3fdf1a35133e58e6f2ad613d738e`), 320-byte journal (sha256
  `e847ef5e13cc61b9a605eb1d09b972684d00687125c5bd159a266d41ec5495c8`), 89 steps.
- The chain/settlement/requestId binding (`evidence/reprove-params-r3.log`, sha256
  `6ff2f0875a08f1a0bd2e98b4f4b7d0e70c04d81862528cc11d59794ce81cc833`): chainId 31337, settlement
  `0xF62849F9A0B5Bf2913b396098F7c7019b51A820a`, requestId
  `0xb95cb36f98c9918fac3fa775f14d9b909d289203f4ccae6849763fc17bf44095`.
- The verified checkpoint: one-bit-corrupted seal → `BadProof`; the mock-verifier control-flow suite remains a
  separate, explicitly mocked control.

This is not a passing grade of the r71 suite: the r71 release still ships only the design record plus the pinned
proof and wrap. This directory is its successor. The proof is of the specified QVM's output on a local EVM — not a
transformer, not an attestation appraisal, not a production deployment.

## Errata carried

- **Erratum 36** — `journalDigest = sha256(journal)` (SHA-256), not Keccak-256. This is the form the contract and
  both verifier tests use; SPEC and rule T4-4 carry the same fix.
- **Erratum 37** — the canonical image id is `0x93d80d3a668dd83bf36fcb7beced2e8e8186705940a5c53589746bf34fbdc055`;
  `wrap.json`'s `image_id` `3a0dd893…` is the per-4-byte reversal `digest_hex` prints, not the value to pass to the
  verifier. The host `digest_hex` fix stays deferred (host next changes); no proof was re-run with it.

## `MANIFEST.sha256` and release sanitization

Every source, test and evidence file in this directory, listed by relative path with its sha256. Verify with
`sha256sum -c MANIFEST.sha256` from this directory.

The files listed in `MANIFEST.sha256` differ from the internal r73 bytes only by the transformations recorded in
`SANITIZATION.json`: SPDX headers on the Rust sources, `$F`/`$SEC` placeholders for host-specific build paths
in the two proof receipts and records, and `forge` for an absolute binary path. Each transformation was
verified byte-for-byte against the original. `MANIFEST.r73-original.sha256` is the unchanged internal manifest;
the two proof-receipt shas quoted above are the released (sanitized) shas, and `SANITIZATION.json` carries both
the original and released values.
