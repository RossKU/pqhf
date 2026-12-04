# pqhf — a draft post-quantum migration plan for Kaspa

This document pulls together ideas from the Kaspa R&D discussion and from prior work (see [Prior work](#prior-work)) into one outline, and adds proposals for the parts that are still open.

**Status: draft for discussion. Not a KIP.**

- The plan went through three rounds of automated (LLM) adversarial review: about 60 findings in total. The fixes made after the third round have not been re-reviewed.
- No human cryptographer has reviewed it. The estimates in "Analysis notes" are unreviewed.
- Code facts were read from a rusty-kaspa tree with post-Toccata parameters. The pruning-point UTXO import path was also checked against upstream `master`. Line numbers are omitted on purpose.

## Why this exists

Opt-in post-quantum vaults protect the people who move into them. They do not address three things:

1. **Coins that never move.** A standard Kaspa address contains the public key itself, so almost all supply is exposed at rest.
2. **The UTXO commitment.** MuHash's security proof needs discrete log hardness, and nodes that sync from a pruning point trust it.
3. **Groth16 verification.** Pairing-based proofs become forgeable.

This document proposes a path for all three.

## Facts the plan depends on

| Fact | Where |
| --- | --- |
| Address version 0 is P2PK Schnorr, 1 is P2PK ECDSA, 8 is P2SH (blake2b-256). The key is visible at rest in versions 0 and 1. | `crypto/addresses` |
| Finality is 12 h and pruning is 30 h. A rollback to "before the theft" is not available. | `consensus/core/src/config/constants.rs` |
| Post-Toccata block limits: compute 500,000, transient 1,000,000, 4 mass units per byte. So a block, and a transaction, holds at most about 250 kB. | `consensus/core/src/config/params.rs` |
| `OpZkPrecompile` has two tags: Groth16 and RISC Zero succinct STARK. The STARK verifier accepts only Poseidon2. The test seal is 222,668 bytes, so one proof nearly fills a block. | `crypto/txscript/src/zk_precompiles` |
| `OpCheckSig` pushes FALSE on an invalid signature. Only multisig enforces NullFail. | `crypto/txscript/src/opcodes`, `lib.rs` |
| A script public key with an unknown version is accepted without execution. | `crypto/txscript/src/lib.rs` |
| The pruning-point UTXO import writes each chunk with a plain overwrite and adds every received entry to the MuHash accumulator. The only check is the final hash against the header. Nothing rejects duplicates or checks order. | `append_imported_pruning_point_utxos`, `sync_pruning_point_utxoset` |
| Honest peers send that set in database key order. | `consensus/src/model/stores/utxo_set.rs` |
| Wallet derivation is not uniform: BIP32 `m/44'/111111'/a'/c/i`, a legacy scheme under `m/44'/972`, xprv and raw-key imports without a seed, P2SH multisig. | `wallet/keys` |

## The plan

### Stage 0 — now, no fork

- **0.1 Node hardening.** When importing the pruning-point UTXO set, require strictly increasing database key order. This is local validation, not consensus. It removes the cheap MuHash forgery described in note A.
- **0.2 One audited opt-in PQ vault standard.** Hash-based signatures verified in script. The default should be a many-time stateless scheme. One-time-signature vaults stay an advanced option with explicit warnings (note C).
- **0.3 Census and policy.** Measure supply by exposure class and dormancy. List which wallets derive keys from a seed and which do not. Publish the policy below as a KIP so the notice period starts.
- **0.4 Applications.** Covenant apps and token standards accept covenant-id or PQ owners, and publish what happens to each position when ECC signatures stop. Rollups and bridges whose zkVM guests verify ECC or Groth16 internally set their own upgrade deadline, because L1 cannot see inside a guest.

### Stage 1 — fork 1, "PQ-ready with a backstop"

Nothing is disabled at activation.

- **1.1 Hybrid address.** A hash commitment to both an ECC key and a hash-based PQ key.
  - Until the freeze it is spent with the ECC signature at today's cost. The PQ path is valid from activation. After the freeze only the PQ path is accepted.
  - One migration, cheap, and no recovery proof is ever needed.
  - The PQ key may be shared per account, so one PQ signature can authorize all inputs of that key. This is allowed only under `SIGHASH_ALL` and commits to the covered inputs.
  - A per-address salt in the PQ leaf avoids linking addresses.
  - The signer recomputes the address from its own PQ secret before showing it. Custodians run periodic test spends through the PQ path.
  - Wallets must not show the new address type before activation, because unknown script versions are spendable by anyone.
- **1.2 Native hash-based signature verification** with standard parameter sets, including FIPS 205, so that custodians' HSMs can sign.
- **1.3 Hash-only commitment to the pruning-point UTXO set** in a new header field, checked in chain-block validation with a fixed lag. A node that syncs inside the lag keeps the set provisional until the root appears. MuHash stays for per-block checks.
- **1.4 A fixed freeze date D, hard-coded in fork 1.** It does not depend on the recovery mechanism of stage 2. A fixed date is one of several options: see [The freeze is a choice](#the-freeze-is-a-choice).
  - From D, a valid ECC signature is a script error anywhere: plain P2PK, the ECC path of a hybrid address, any script. An invalid or empty signature behaves as today.
  - From D, the Groth16 tag is a script error.
  - Moving D earlier is an ordinary fork with notice.
- **1.5 STARK verification over a conventional hash** (SHA-256, BLAKE3 or blake2b) with proven-bound parameters. This is a prerequisite for stage 2 and for ZK apps that leave Groth16.
- **1.6 Defaults.** Wallets, exchanges and pools default to hybrid addresses. Relay policy discourages new plain P2PK outputs in the last year before D. This is best effort, not consensus, because covenants hard-code P2PK payouts.

### The freeze is a choice

Whether to freeze, and how, is the main policy decision in this document. The Kaspa discussion has not settled it. This document picks a fixed date. The options:

| Option | What it gives up |
| --- | --- |
| No freeze. Migration is opt-in only. | Coins that do not move go to whoever has a quantum computer first. |
| An emergency fork once theft is visible. | It stops only later thefts. A rollback to before the theft is not practical in Kaspa: finality is 12 h and pruning is 30 h. The [Ethereum proposal](https://ethresear.ch/t/how-to-hard-fork-to-save-most-users-funds-in-a-quantum-emergency/18901) of this kind assumes a rollback. |
| A freeze triggered by a canary, with no date. | It never fires if the attacker avoids the canary. The attacker chooses the time. |
| A fixed date (this document). | Holders who did not move and cannot use the lift are frozen for certain. Pressure to unfreeze and a chain split are possible. |

This document uses a canary only to move the freeze earlier (2.5).

What changes with the choice:

- With no freeze at all, the hybrid address (1.1) protects nothing, because its ECC path stays valid. Users then need PQ-only addresses and pay the PQ signature size on every spend. The lift (stage 2) has nothing to recover.
- These parts do not depend on the choice: node hardening (0.1), the vault standard (0.2), native hash-based signatures (1.2), the hash-only commitment (1.3), and STARK verification over a conventional hash (1.5).

### Stage 2 — fork 2, "lift", whenever it is ready

A lift recovers frozen funds by proving knowledge of the wallet seed. The idea is signature lifting (Sattath and Wyborski).

- **2.1 Scope.** Standard single-key outputs only: P2PK, a P2SH-wrapped single key, a single key with a timelock, the ECC half of a hybrid address. No covenant inputs, no custom scripts, no multisig. One seed per transaction.
- **2.2 Witness.** A STARK proof of knowledge of a seed `S` such that the master HMAC of `S` followed by a whitelisted derivation template yields every key the transaction uses.
  - It sits in a signature script and is bound to the transaction id and the network id.
  - The ordinary ECC signatures are still required.
  - Outputs must be hybrid or PQ addresses, ideally of a wallet with a new seed.
  - The proof also outputs a tag `H(domain, S, key)`.
- **2.3 Maturation and challenge.** Lifted outputs mature after a delay, like coinbase outputs, and record the tag and a commitment to their source keys. An explicit challenge transaction with a valid seed proof for the same key and a different tag freezes them. An ordinary second lift never freezes anything.
- **2.4 Verifier honeypot.** Consensus creates, at activation, an output locked to a key that has no seed. A proof alone can spend it. If it is ever spent, lifts stop.
- **2.5 Quantum canary (optional).** Consensus creates an output locked to a secp256k1 key with no known private key. If it is spent before D, plain P2PK freezes after finality depth and other ECC uses after a published wind-down. It is public evidence, not an early warning. It is active only once the lift is live.
- **2.6 Mempool.** Eviction is keyed on the transaction hash, so a copy with the witness stripped cannot evict the real lift.

### Stage 3 — what is left

Funds that were neither moved before D nor liftable stay frozen: card-generated keys, raw or xprv imports, threshold-ECDSA custody, multisig, covenant positions, lost keys. They are not burned and not salvageable, and there is no identity-based unfreeze.

## Two guarantees to users

1. Before the freeze you never need your seed. You just send.
2. After the freeze, recovery has no deadline.

So a message that combines a deadline with a request for a seed is always a scam.

## Holes found in review and how each was closed

| Hole | Resolution |
| --- | --- |
| A freeze could fire before any recovery exists. Conversely, a freeze that waits for recovery may never come. | D is fixed and independent of the lift. The canary is active only once the lift is live. |
| Key rotation certificates signed with ECC before the freeze can be registered by a stealth quantum attacker for other people's keys. | Dropped. |
| Commit–wait–reveal for hidden scripts lets anyone who knows a script preimage bypass the lift. | Dropped. |
| If a post-freeze signature check returned FALSE, an attacker could take "signature failed" branches. If any non-empty signature were an error, k-of-n multisig would break. | Only a valid ECC signature is an error. |
| One-time signatures leak the key when the same key signs twice. | The default is a many-time scheme. |
| A lift on custom scripts or covenants turns a freeze into a transfer to the counterparty. | The lift covers standard single-key outputs only. |
| "A second lift freezes the first" hits honest users and enables extortion with a leaked seed. | A seed-derived tag; only an explicit challenge with a different tag freezes. |
| The PQ half of a hybrid address is never used before the freeze, so a swapped key goes unnoticed. | The PQ path is valid from activation; the signer checks it; custodians test it. |
| Readiness gates become a veto. Thresholds that pull the date earlier are attacker-controlled. | D is a constant. |
| A canary verified by a STARK lets one verifier bug freeze the chain. Outputs that exist before activation can be spent by a plain signature. | Plain signature check; outputs created by consensus at activation; firing writes a marker. |
| A lift needs the seed on a computer. | The two guarantees above; one reproducible offline tool; no hosted provers. |

## Residual risks

- **A stealth quantum attacker before D.** Exposed P2PK funds are stolen, as are hybrid funds whose ECC key was already revealed by reuse or a shared xpub. Only early migration and non-reuse help.
- **The lift verifier is a single barrier.** If it breaks, funds whose owners are absent can be taken, and lifts in progress can be frozen. With a verifier bug an attacker can also copy a published tag. A proof with conservative parameters may not fit the 250 kB limit.
- **Non-liftable holders are frozen.** Pressure to unfreeze and a chain split are possible.
- **Covenants.** Permissionless branches keep running after signature branches stop. Multi-party scripts with timeouts change who wins at D. ECC inside zkVM guests is invisible to L1.
- **MuHash** rests on an unproven knapsack assumption between 0.1 and 1.3, and inside each lag window.
- **Throughput.** About 30 spends per block at the smallest FIPS 205 signature (7,856 bytes), up to about 125 at 2 kB. A lift takes a full block.
- **Hardware wallets** must support PQ key generation for hybrid addresses. Devices that cannot be updated must be emptied before D.

## Analysis notes (unreviewed)

### A. MuHash once discrete log is easy

- A 3072-bit discrete log costs roughly three orders of magnitude more gates than breaking secp256k1. Signatures fall first.
- With the current import path, an attacker serving a syncing node can add fake entries with integer multiplicities. Duplicates are hashed but stored once. The relation `sum c_i * dlog(h_i) = 0 mod (p-1)` with small non-negative `c_i` is found by lattice reduction: about 300–460 discrete logs and 10^6–10^8 duplicate entries. It is homogeneous, so it is computed once and works against every pruning point.
- If duplicates are rejected, coefficients are restricted to {-1, 0, 1}. The best known attack is then a generalized-birthday search of about 2^111 in time and memory.
- A forged set misleads newly syncing nodes. It does not by itself move coins on the honest network.

### B. Lift soundness

- A quantum attacker knows every exposed leaf private key. If an account xpub leaked, it also knows the account private key and chain code.
- The statement therefore starts at the seed, with the master HMAC step mandatory, and uses whitelisted path templates. "Any hardened ancestor" is not enough, because nobody can check that an ancestor key was never exported.
- Reaching a given key from a chosen seed or chain code is a generic preimage search.
- The proof must be zero-knowledge, because the same seed often protects other chains.

### C. One-time signatures in a UTXO chain

- A key signs twice after a fee bump, a re-sign after a reorg, a restore from backup, a second device, or a node that hides a confirmation.
- For a Winternitz-style scheme with 64 chains of 16 positions and a fixed digit sum of 480, two rough estimates agree: forging costs about 2^72–2^75 hash trials after two signatures and about 2^43–2^44 after three.

## Open questions

- Should there be a freeze, and of which kind? See [The freeze is a choice](#the-freeze-is-a-choice).
- What should D be? BIP-361 spans about five years from activation to freeze.
- Can a seed-knowledge proof with conservative parameters fit in one transaction?
- Is "frozen, never burned" stable for a fair-launch coin?
- Should the canary exist at all?

## Prior work

- Sattath and Wyborski, [Protecting Quantum Procrastinators with Signature Lifting](https://eprint.iacr.org/2023/362): signature lifting, quantum canaries.
- [BIP-361](https://bips.dev/361/): phased sunset of legacy signatures. BIP-360 for PQ output types.
- Babbush et al., [Securing Elliptic Curve Cryptocurrencies against Quantum Vulnerabilities](https://arxiv.org/abs/2603.28846): resource estimates.
- Kaspa R&D discussion: gaurav's phased proposal, the "P2PKH via P2SH" and HD-path drafts in [kaspanet/kccs](https://github.com/kaspanet/kccs), Michael Sutton's [kaspa-ots-chain](https://github.com/michaelsutton/kaspa-ots-chain), Aglovale's [kaspa-pqv](https://github.com/aglov413/kaspa-pqv) and LtHash experiments.
- Shai Wyborski's April 2026 thread on the UTXO commitment, known to this author only through secondary reports.
- [IACR ePrint 2026/2083](https://eprint.iacr.org/2026/2083): attacks on LtHash.
