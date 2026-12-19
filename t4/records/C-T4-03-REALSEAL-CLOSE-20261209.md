# C-T4-03 close — genuine RISC Zero seal settlement against `T4Settlement`

- **Thread:** Chainlink CIF lane (internal thread identifier omitted)
- **Record created:** 2026-12-09T22:42:43Z (UTC)
- **Status:** C-T4-03 technical core **CLOSED**. forge `3 passed; 0 failed; 0 skipped`, `FORGE_EXIT=0`, including a `BadProof` mutation negative control.
- **Mode:** 0444 (sealed). Every sha256 / size / mode / timestamp / hex value below is **command-derived** (`sha256sum` / `stat` / `wc` / `date` / a `wrap.json` parse on the pinned bytes) and pasted from command output. Nothing is typed from memory.

## 1. Purpose

C-T4-03: settle a **genuine** RISC Zero seal against a **real** `T4Settlement` request on a **real** deployment, replacing the mock-verifier control-flow test. The earlier mock-verifier test proved only `settle(...)` control flow. This close proves the vendored **real risc0 Groth16 verifier** (real BN254 pairing) does two things: (a) **accepts** the re-proved seal (positive), and (b) **rejects** a one-bit-corrupted seal with `BadProof` (negative control).

## 2. Re-prove (Phase 4) — fresh seal + journal

The T4 guest was re-proved, producing a fresh seal + journal bound to the deterministic deployment.

- **Receipt:** `$F/PROVE-RECEIPT-reprove1.txt`, sha256 `66383336773dfe1dcd9051897541bc4983e70e3ecf41aa285b2615863be3baa8`, 2,842 B, mode 0400.
- **Finished:** `2026-12-09T19:55:10Z` (receipt `finished:` line + file mtime).
- **succinct proof:** `cycles 22020096`, `seconds 6671.428493738`, `verified True`.
- **Full receipt:** `$F/runs/reprove1.y0XNye0g/succinct.bin`, 223,866 B, mode 0600, sha256 `31e9df3ba6e3beba18e05140128ab1186fd64cec3d5da33e8a801dec0d062e5a`.
- **image_id** (digest form): `3a0dd8933bd88d667bcb6ff38e2eedec5970868135c5a540f36b748955c0bd4f`.
- **guest_elf_sha256:** `174444f9bb98ccf94e43ccb6caf159ab3a158feee228692f40646d8dc35fe03b`.
- **journal PASS** (receipt): words 0–7 exact, word 8 = keccak256(`56e612d613f907d4fd08`), word 9 = 89.

Where `$F` is the r71-zk-20261205 build tree (an internal build directory).

## 3. Wrap (Phase 4→5 bridge) — on-chain seal + journal

The wrap converts the succinct receipt into the 260-byte Groth16 seal + 320-byte journal that `T4Settlement.settle` consumes.

- **Receipt:** `$F/WRAP-RECEIPT-12.txt`, sha256 `7009d7789ed2205deaf891fabfef3da6a97aa7197f2102284bbc924a07398efb`, 3,181 B, mode 0400.
- **Finished:** `2026-12-09T21:09:58Z` (receipt `finished:` line + file mtime).
- **wrap.json:** `$F/runs/W12.B2V9duwI/wrap.json`, sha256 `8ef95538382e8b9140cbbaf480e89b75372a8fd12d1af88a52c94be10c51f633`, 1,473 B, mode 0600, mtime `2026-12-09T21:09:58Z`. Keys: `guest_elf_sha256, image_id, journal_hex, mode, seal_bytes_len, seal_hex, verified, wrap_seconds`. `mode='wrap'`, `wrap_seconds=303.504380102`, `verified=True`, `seal_bytes_len=260`.

## 4. Wire seal + journal identification (re-extracted from the pinned `wrap.json`)

The seal + journal were re-extracted from the pinned `wrap.json` (`0x` stripped). All shas are command-derived.

- seal bytes length **260**; journal bytes length **320**.
- seal hex length (no `0x`) **520**; journal hex length (no `0x`) **640**.
- **seal sha256 (260 B):** `83ab6523dea2bc3795cc2516e73246288a4f3fdf1a35133e58e6f2ad613d738e`
- **journal sha256 (320 B):** `e847ef5e13cc61b9a605eb1d09b972684d00687125c5bd159a266d41ec5495c8`
- seal hex-string sha256 (**with** `0x` prefix): `4878cfe224fcd3f692e7233b9fb767e7877a9e7e488ed453ca3b24fa123fe654`
- seal structure (from `wrap.json` parse): 4-byte selector `e71e6620` (Groth16 seal) + 256-byte proof body = 260 B. Hex prefix/suffix `e71e662007f1126b` … `917a723461aeea85`.
- journal hex prefix/suffix: `4c5f251c9cf6d12a` … `0000000000000059`.

### 4a. Journal words (10; parsed from `wrap.json` `journal_hex`; identical in `PROVE-RECEIPT-reprove1.txt` and `prove-reprove1.log`)

- w0 (T4_JOURNAL_TAG): `0x4c5f251c9cf6d12ab3db2e3a407d3e1834296dbd5cf993496dc9d5fbdd20b69c`
- w1 (chainId): `0x0000000000000000000000000000000000000000000000000000000000007a69` = 31337
- w2 (settlement address): `0x000000000000000000000000f62849f9a0b5bf2913b396098f7c7019b51a820a`
- w3 (requestId): `0xb95cb36f98c9918fac3fa775f14d9b909d289203f4ccae6849763fc17bf44095`
- w4 (specId): `0x538f87c1059b06f4d482e54c5c986cb2301e336bb92042013a7209a6ff8fb831`
- w5 (MODEL_ROOT): `0x4589ce973d695cd6b46df9df6d14a4cfe8e04207dd4f1a3e4314e44222c7597e`
- w6 (QUERY): `0x925889e3768fe5b8224dbcacc48ed073370549e1f047a861510936db312f3d38`
- w7 (PARAMS): `0x5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a`
- w8 (outputDigest): `0x61d57e195d6aeb2302c0d59affaa1fbfa0f465b25832c4dea8c7d8100402c5f2` = keccak256(output)
- w9 (steps): `0x0000000000000000000000000000000000000000000000000000000000000059` = 89

**Output bytes:** `0x56e612d613f907d4fd08` (10 B). w8 = keccak256(output) is confirmed both by the successful settle (`T4Settlement` checks `keccak256(output)==outputDigest`) and by the test's explicit assertion.

## 5. Deterministic deployment binding

The settle test deploys `T4Settlement` deterministically (forge/anvil, chainId 31337). The logged deployment matches the journal's bound words exactly:

| Field | Value | Journal word |
|---|---|---|
| chainId | `31337` | w1 = 31337 |
| `address(t4)` | `0xF62849F9A0B5Bf2913b396098F7c7019b51A820a` | w2 |
| requestId | `0xb95cb36f98c9918fac3fa775f14d9b909d289203f4ccae6849763fc17bf44095` | w3 |

Source: `testReproveParams()` log, `settle-forge-run3.log` lines 50–52.

## 6. Verifier reality (not a test double)

The settle uses the vendored **real** risc0 Groth16 verifier:

- `$M/src/groth16/RiscZeroGroth16Verifier.sol`, sha256 `94396a7989abae664abab1c2f313b94a042f1b3ec52a843ddf5d4de3f9543fcd`, 8,236 B, 184 lines. `contract RiscZeroGroth16Verifier is IRiscZeroVerifier, IRiscZeroSelectable, Groth16Verifier`. `verify(bytes seal, bytes32 imageId, bytes32 journalDigest)` → `_verifyIntegrity(seal, ReceiptClaimLib.ok(imageId, journalDigest).digest())` → `Groth16Verifier.verifyProof` (real BN254 pairing).
- `$M/src/groth16/ControlID.sol`, sha256 `d95af60e9cfa2b002b33eef957ba3676625ffdcef343eca68652fed2d5d45f93`, 1,076 B, 26 lines. Supplies `CONTROL_ROOT` + `BN254_CONTROL_ID`.

Where `$M` is the r72-onchain-verify-20261208 build tree (an internal build directory).

## 7. Settle test (Phase 5) — forge results

- **Test file:** `$M/test/T4RealSealSettle.t.sol`, sha256 `bbf17b317e9d9198773cf759e051b2654a7172377e0de344804da6f3e9a5e8c5`, 9,754 B, 148 lines.
- **Forge log:** `$M/settle-forge-run3.log`, sha256 `11f7adf7b8244f881813cc9179ba85e62a4ab2701dc992cb253b676ea3790295`, 2,462 B.
- **Toolchain:** forge `1.5.1-stable` (commit `b0a9dd9ceda36f63e2326ce530c10e6916f4b8a2`), solc `0.8.26`, `via_ir=true`, cancun. `FORGE_EXIT=0`.

Three tests, all PASS — `Suite result: ok. 3 passed; 0 failed; 0 skipped`:

1. **`testReproveParams()`** (gas 10224) — logs the deterministic deployment (chainId 31337, `address(t4)` `0xF62849…A820a`, requestId `0xb95cb36f…`); matches the journal's bound words (§5).
2. **`testSettleWithReprovedSeal()`** (gas 359358) — **genuine settle PASSES.** Decodes the 320-byte journal into 10 words; asserts `keccak256(output)==w8`, `chainId==31337`, `settleW==bytes32(uint256(uint160(address(t4))))`, `reqIdW==id`; computes `expectedCommitment=keccak256(abi.encode(keccak256("cif15/output"), id, keccak256(output)))`; `vm.expectEmit(true,false,false,true)` + mirror `emit Tier4Settled(id, keccak256(output), expectedCommitment, 89, 1, 100, 900)`; calls `t4.settle(id, output, seal, journal)`; asserts `getRequest(id).status` uint8==2 (Settled), prover balance +100, requester +900.
3. **`testSettleRejectsCorruptedSeal()`** (gas ~1,008,172,731) — **mutation negative control PASSES.** Same output/journal, `seal[10] ^= 0x01` (one-bit flip in the 256-byte Groth16 proof body, past the 4-byte selector `e71e6620`), `vm.expectRevert(T4Settlement.BadProof.selector)`. The settle reverts with `BadProof` — the verifier's own rejection (`T4Settlement.sol` line 270 `if (!ok || ret.length != 0) revert BadProof();`). This proves the verifier is not a no-op: it cryptographically rejects a corrupted seal.

## 8. Conclusion

**C-T4-03 is CLOSED.** The vendored real risc0 Groth16 verifier (real BN254 pairing) validates the re-proved seal against a real `T4Settlement` request on a real deterministic deployment (positive: settle succeeds, status=Settled, escrow transfers correct), and rejects a one-bit-corrupted seal with `BadProof` (negative control). The mock-verifier control-flow test is replaced by genuine seal settlement.

## 9. Artifact sha256 summary (all command-derived)

| Artifact | sha256 | Mode | Size (B) |
|---|---|---|---|
| wrap.json | `8ef95538382e8b9140cbbaf480e89b75372a8fd12d1af88a52c94be10c51f633` | 0600 | 1,473 |
| WRAP-RECEIPT-12.txt | `7009d7789ed2205deaf891fabfef3da6a97aa7197f2102284bbc924a07398efb` | 0400 | 3,181 |
| PROVE-RECEIPT-reprove1.txt | `66383336773dfe1dcd9051897541bc4983e70e3ecf41aa285b2615863be3baa8` | 0400 | 2,842 |
| succinct.bin (full receipt) | `31e9df3ba6e3beba18e05140128ab1186fd64cec3d5da33e8a801dec0d062e5a` | 0600 | 223,866 |
| settle-forge-run3.log | `11f7adf7b8244f881813cc9179ba85e62a4ab2701dc992cb253b676ea3790295` | 0600 | 2,462 |
| T4RealSealSettle.t.sol | `bbf17b317e9d9198773cf759e051b2654a7172377e0de344804da6f3e9a5e8c5` | 0600 | 9,754 |
| RiscZeroGroth16Verifier.sol | `94396a7989abae664abab1c2f313b94a042f1b3ec52a843ddf5d4de3f9543fcd` | 0600 | 8,236 |
| ControlID.sol | `d95af60e9cfa2b002b33eef957ba3676625ffdcef343eca68652fed2d5d45f93` | 0600 | 1,076 |
| seal (260 B) | `83ab6523dea2bc3795cc2516e73246288a4f3fdf1a35133e58e6f2ad613d738e` | — | 260 |
| journal (320 B) | `e847ef5e13cc61b9a605eb1d09b972684d00687125c5bd159a266d41ec5495c8` | — | 320 |

## 10. Reconciliation notes

- **prove log size.** `PROVE-RECEIPT-reprove1.txt` line 24 records `prove-reprove1.log bytes 1856` (state at seal time). The first 1856 B of the current log hash to `c8ffd84044a032dc90d8fd1a899b38cdeef7d1093133ed7702d7d99ea023925d` (matches the working note). The launcher then appended exactly 197 B (the `receipt: … sha256 …` + `done` lines), so the current log is 2,053 B / sha256 `b0dee358ca1c1eaa063b24ec73e44097c5a38821f85a773b7f8b83af3926b27f`. The log is append-only; the 1856 B snapshot the receipt recorded is intact.
- **`e4fa3acd…` excluded.** The working-memory seal sha `e4fa3acd…` does not reproduce from the pinned `wrap.json` in any standard form (bytes, hex-no-`0x`, hex-with-`0x` all computed). It is a stale working-memory value and is deliberately excluded from this record. The byte-level seal/journal shas above are authoritative. `4878cfe2…` does reproduce, as the sha256 of the seal hex string **with** the `0x` prefix.
- **image_id form (erratum 37).** `wrap.json`'s `image_id` `3a0dd893…` is the `digest_hex` form (4-byte groups reversed); the canonical `IMAGE_ID` used in the test is `0x93d80d3a668dd83bf36fcb7beced2e8e8186705940a5c53589746bf34fbdc055`.