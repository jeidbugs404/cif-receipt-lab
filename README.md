# CIF receipt-lab (T4)

Tier-4 settlement and real-seal evidence for the CIF “Act Now, Void Later” release. This
repository carries the RISC Zero proof surface and the escrow/dispute settlement that consumes a
verified QVM receipt.

## Security notice (written 2026-12-24)

Tier 4 (T4) of this release is pinned to RISC Zero 3.1.0: risc0-zkvm 3.1.0, risc0-groth16 3.0.6 and the
`RiscZeroGroth16Verifier` 3.1.0 (seal selector `0xe71e6620`) that `cif-receipt-lab` vendors under `t4/src/groth16/`.

On 2026-12-15 RISC Zero published three critical advisories on the same defects,
[GHSA-2hwm-f3w3-mqh4](https://github.com/risc0/risc0/security/advisories/GHSA-2hwm-f3w3-mqh4),
[GHSA-ch2h-hq7p-7w22](https://github.com/risc0/zirgen/security/advisories/GHSA-ch2h-hq7p-7w22) and
[GHSA-q269-jqj2-29mg](https://github.com/risc0/risc0-ethereum/security/advisories/GHSA-q269-jqj2-29mg): a prover can
forge a receipt for an arbitrary image id and journal, and every verifier of version 3.1.0 or earlier accepts it.
The advisories were public a week before we published this release on 2026-12-22. We missed them.

What follows:

- Do not deploy `T4Settlement` with the verifier vendored in `cif-receipt-lab`. It would pay for a forged seal.
- A seal that verifies under 3.1.0, ours included, does not show that the machine ran. The seal recorded under
  `t4/records/` is of a run we made ourselves. The tests show that the contract and the verifier work together, and
  nothing more.
- The fix is RISC Zero 3.2.0: new circuits, a new trusted setup, verifier selector `0x2f34b762`. Receipts must be made
  again. The next cut moves T4 to 3.2.0.
- Separately, the seal is checked on the BN254 curve, in 3.2.0 as in 3.1.0. On 2026-12-06 the Ethereum Foundation
  [warned](https://blog.ethereum.org/2026/12/06/bn254-security-warning) that BN254 "should now be treated as insecure,
  including against classical, non-quantum attackers". Until T4 has a verifier that does not rest on that curve, we
  treat its check on a chain as a demonstration: it must not secure anything of value.

The machines, the vectors, tiers 1 to 3 and the contracts outside `t4/` do not use the proof system. No contract of
this release is deployed on a public chain. The release `cif-r73` is immutable and stays as it is; this notice is a
later commit.

## What this proves — and does not

The real seal proves a **QVM run on a local EVM** against the pinned image id. It is not a
transformer proof, not an attestation appraisal, and not a production deployment. No verifier is
deployed on a public chain. Execution ≠ truth; the escrow/dispute design bounds the consequences
of a valid or invalid execution.

The 36 control-flow tests use a mock verifier and are a separate, explicitly mocked control. The
2 verifier tests check a seal with the canonical and reversed image IDs. The 3 settlement-suite
tests log deployment parameters, accept the matching seal and reject a one-bit mutation.

## Verify

```
cd t4
forge test --offline
```

Release-assembly result: **3 suites, 41 tests passed, 0 failed, 0 skipped** — 36 control-flow,
2 verifier, 3 settlement-suite (deployment-parameter log, matching-seal accept, one-bit reject).
`t4/foundry.toml` pins forge
1.5.1-stable, solc 0.8.26, `via_ir`, cancun, optimizer 200 runs, `offline = true`, `ffi = false`,
`bytecode_hash = none`.

`t4/README.md` documents every source, test and evidence file. `t4/MANIFEST.sha256` verifies the
released bytes; `t4/MANIFEST.r73-original.sha256` is the unchanged internal manifest and
`t4/SANITIZATION.json` records and verifies each release-copy transformation.

## Canonical T4 values

| Item | Value |
|---|---|
| image id | `0x93d80d3a668dd83bf36fcb7beced2e8e8186705940a5c53589746bf34fbdc055` |
| verifier selector | `e71e6620` |
| steps | 89 |
| chainId | 31337 |
| settlement | `0xF62849F9A0B5Bf2913b396098F7c7019b51A820a` |
| seal / journal | 260 B / 320 B |
| positive settle gas | 359,358 |
| one-bit-corrupted seal | reverts `BadProof`, gas 1,008,172,731 |
| on-chain verify gas | 230,427 / 233,515 |
| re-prove | 22,020,096 cycles in 6,671.428493738 s |
| execute | 20,273,991 cycles in 0.410536072 s, 21 segments |
| wrap | 303.504380102 s |

RISC Zero pins (3.1.0-era stack): risc0-zkvm 3.1.0, risc0-groth16 3.0.6,
risc0-ethereum-contracts 3.1.0, circuit-recursion 4.1.0. The PQ-0523 adoption concluded that no
re-prove is needed to ship.

Errata carried in `t4/README.md`: `journalDigest = sha256(journal)` (SHA-256, not Keccak-256);
the canonical image id above is the value to pass to the verifier, not the per-4-byte-reversed
`digest_hex` form.

## Claims and evidence

`CLAIMS.json` carries the two T4 claims: **C-T4-02 and C-T4-03**, both TESTED.
`EVIDENCE-MANIFEST.json` verifies **8 rows, 0 unresolved** against the released bytes, including
the settlement log sha256 `11f7adf7b8244f881813cc9179ba85e62a4ab2701dc992cb253b676ea3790295`.

`SPEC.md` is included because C-T4-02's documentation row references it. The 157 non-T4 claims
live in `cif-exact-inference`.

Evidence directories:

- `t4/evidence/` — re-prove, wrap, settlement, on-chain and full-suite logs.
- `t4/records/` — the C-T4-03 real-seal close and the T4 settlement record.
- `t4/src/`, `t4/test/` — settlement source, verifier surface and tests.

## Licence boundary

The T4/RISC Zero surface is Apache-2.0 (`LICENSE`). The two vendored verifier files
`t4/src/groth16/RiscZeroGroth16Verifier.sol` and `t4/src/groth16/Groth16Verifier.sol` are a
**clearly separated GPL-3.0 component** with its own `LICENSE-GPL3` and `README-GPL3.md` in that
directory. They are not part of the Apache-2.0 surface or of the MIT-licensed companion
repository. `THIRD-PARTY-NOTICES.md` covers forge-std and OpenZeppelin.

## Independent countersign

The count above is from the release-assembly run on 2026-12-13. An independent Rust/Forge
countersign covers the T4 demo count (3 suites, 41 tests passed, 0 failed, 0 skipped) for the
exact successor staging. It covers the demo count only. It is not a new proving run, execution,
scan or security clearance, legal ruling, or authority for repository creation, publication or
push.
