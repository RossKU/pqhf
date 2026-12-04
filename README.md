# pqhf — a draft post-quantum migration plan for Kaspa

This document pulls together ideas from the Kaspa R&D discussion and from prior work (see [Prior work](#prior-work)) into one outline, and adds proposals for the parts that are still open.

**Status: draft for discussion. Not a KIP.**

- The plan went through four rounds of automated (LLM) adversarial review, about 95 findings in total. The changes made after the fourth round have not been re-reviewed. They are: the lift as its own transaction type, the removal of the quantum canary from the plan, hybrid addresses made non-liftable, the conditions attached to the two ideas taken from KOC, and the rewritten text on the freeze options and on LtHash.
- No human cryptographer has reviewed it. The figures in "Analysis notes" were recomputed only by those automated reviews.
- Code facts were read from a rusty-kaspa tree with post-Toccata parameters. The function that appends imported pruning-point UTXOs was also checked against upstream `master`. Line numbers are omitted on purpose.

## Why this exists

Opt-in post-quantum vaults protect the people who move into them. They do not address three things:

1. **Coins that never move.** A standard Kaspa address contains the public key itself, so supply held at such addresses is exposed at rest. How much that is has not been measured here (item 0.3).
2. **The UTXO commitment.** MuHash's security proof needs discrete log hardness, and nodes that sync from a pruning point trust it.
3. **Groth16 verification.** Pairing-based proofs become forgeable.

This document proposes a path for all three.

## Facts the plan depends on

| Fact | Where |
| --- | --- |
| Address version 0 is P2PK Schnorr, 1 is P2PK ECDSA, 8 is P2SH (blake2b-256). The key is visible at rest in versions 0 and 1. | `crypto/addresses` |
| Finality is 12 h and pruning is about 30 h. Automatic reorgs stop at finality, and pruned nodes drop older data. | `consensus/core/src/config/constants.rs` |
| Post-Toccata block limits: compute 500,000, transient 1,000,000, 4 mass units per byte. So a block, and a transaction, holds at most about 250 kB. | `consensus/core/src/config/params.rs` |
| `OpZkPrecompile` has two tags: Groth16 and RISC Zero succinct STARK. The STARK verifier accepts only Poseidon2. The test seal is 222,668 bytes, so one proof nearly fills a block. | `crypto/txscript/src/zk_precompiles` |
| `OpCheckSig` pushes FALSE on an empty signature and on a well-formed invalid one. A malformed signature is an error. Only multisig enforces NullFail. | `crypto/txscript/src/opcodes`, `lib.rs` |
| Scripts can also check a signature over data (`OpCheckSigFromStack` and its ECDSA variant). | `crypto/txscript/src/opcodes` |
| A script public key with an unknown version is accepted without execution. | `crypto/txscript/src/lib.rs` |
| A signature script may only push data, and exactly one item must remain on the stack when the scripts finish. | `crypto/txscript/src/lib.rs` |
| The transaction id excludes signature scripts and the compute budget. The mempool rejects a second transaction with an id it already holds. | `consensus/core/src/hashing/tx.rs`, `mining/src/mempool` |
| The pruning-point UTXO import writes each chunk with a plain overwrite and adds every received entry to the MuHash accumulator. The only check on the set as a whole is the final hash against the header. Nothing rejects duplicates or checks order. | `append_imported_pruning_point_utxos`, `sync_pruning_point_utxoset` |
| Honest peers send that set in database key order. | `consensus/src/model/stores/utxo_set.rs` |
| Wallet derivation is not uniform: BIP32 `m/44'/111111'/a'/c/i`, a legacy scheme under `m/44'/972`, xprv and raw-key imports without a seed, P2SH multisig. | `wallet/keys`, `wallet/core` |

## The plan

### Stage 0 — now, no fork

- **0.1 Node hardening.** When importing the pruning-point UTXO set, require strictly increasing byte order of the stored database keys. Honest peers already send in that order, so this makes it a peer-to-peer rule without touching consensus. The comparison must use the key bytes as stored, not numeric (transaction id, index) order, or honest peers are rejected. It removes the cheap MuHash forgery described in note A.
- **0.2 One audited opt-in PQ vault standard.** Hash-based signatures verified in script. Two prototypes show that this needs no fork. Both are unaudited.
  - Michael Sutton's [kaspa-ots-chain](https://github.com/michaelsutton/kaspa-ots-chain) (KOC) is a one-time-signature vault, measured offline in the rusty-kaspa VM: a 2,080-byte signature, 9,530 bytes per payment, 26 payments per block.
  - Aglovale's [kaspa-pqv](https://github.com/aglov413/kaspa-pqv) implements many-time schemes and has spent on testnet-10: SLH-DSA-128s (FIPS 205) takes 97,473 bytes per spend, 2 per block; its 2^24-signature set takes 25,926 bytes, 9 per block.
  - So before native verification (1.2) a one-time vault is roughly three to ten times cheaper, and the standard should cover both kinds. A one-time key must never sign two different messages (note C). The covenant enforces the on-chain sequence of keys; it cannot see a second signature made off-chain. Many-time stateless schemes remove that failure and become the natural default once 1.2 makes them cheap.
  - Two ideas from KOC are worth adopting, each with conditions.
    - *The signature covers a payment intent tied to the vault's covenant id and current guard, not to an outpoint.* The same signature stays usable when the outpoint changes, so the owner does not sign again. Conditions: every owner-authorized spend must change the state the intent names, or the payee can replay the intent (KOC's guard rotates; a many-time key needs a counter). The intent should also name the network, so that a chain split does not replay it; KOC's documentation notes that it has no network field.
    - *A stable deposit address.* Ordinary wallets pay an address that does not change when the vault's key rotates, and a later sweep moves the funds into the vault. Conditions: in KOC the sweep's fee comes from an ordinary ECC-signed input, so after the freeze it must come from the deposit or from a PQ-authorized input; and the owner needs a way to retire or forward the address.
- **0.3 Census and policy.** Measure supply by exposure class and dormancy. List which wallets derive keys from a seed and which do not. Publish the policy below as a KIP so the notice period starts.
- **0.4 Applications.** Covenant apps and token standards accept covenant-id or PQ owners, and publish what happens to each position when ECC signatures stop. Covenants that rely on ECC-signed oracle data plan their move to PQ attestations (1.2). Rollups and bridges whose zkVM guests verify ECC or Groth16 internally set their own upgrade deadline, because L1 cannot see inside a guest.

### Stage 1 — fork 1, "PQ-ready with a backstop"

Nothing is disabled at activation.

- **1.1 Hybrid address.** A hash commitment to both an ECC key and a hash-based PQ key.
  - Until the freeze it is spent with the ECC signature at today's cost. The PQ path is valid from activation. After the freeze only the PQ path is accepted.
  - One migration, cheap. A hybrid address is never lifted (stage 2), so the owner must keep the PQ key.
  - The ECC key stays hidden until the first ECC-path spend, as with any hashed-key address.
  - The PQ key may be shared per account, so one PQ signature can authorize all inputs of that key. This is allowed only under `SIGHASH_ALL` and only for stateless schemes. The signature commits to each covered input's outpoint, amount and script.
  - A per-address salt in the PQ leaf, derived from the account secret, keeps addresses unlinkable until the first PQ-path spend reveals the shared key.
  - Against a swapped PQ key or salt: the signer checks, on every input it signs, ECC path included, that the script opens to its own PQ leaf. The xpub and the PQ key are exported together, with a fingerprint shown on the device. Custodians run periodic test spends through the PQ path.
  - Wallets must not show the new address type before activation, because unknown script versions are spendable by anyone.
- **1.2 Native hash-based signature verification** with standard parameter sets, including FIPS 205, so that custodians' HSMs can sign. It includes a check of a signature over data, so that oracles can migrate.
- **1.3 Hash-only commitment to the pruning-point UTXO set** in a new header field. A node does not serve an imported set to others until it has checked that root. MuHash stays for per-block checks.
  - The simplest form computes a flat hash once per pruning point and checks it in chain-block validation with a fixed lag. A node that syncs inside the lag keeps the set provisional.
  - Two ways to avoid the lag, neither built: compute the root from a snapshot while the block is still on its way to becoming the pruning point, which takes about 30 h; or keep an incremental Merkle tree per block (the tree already contains a sparse Merkle tree crate).
  - The R&D discussion suggests another route, a header that requires both MuHash and LtHash: note D compares the two.
- **1.4 A fixed freeze date D, hard-coded in fork 1.** It does not wait for stage 2. A fixed date is one of several options: see [The freeze is a choice](#the-freeze-is-a-choice).
  - From D, a valid ECC signature is a script error in any script, for transaction signatures and for signatures over data. An empty or invalid signature behaves as today. The one exception is the lift transaction that fork 2 defines.
  - From D, the Groth16 tag is a script error.
  - D is the latest date. Moving it earlier is an ordinary fork with notice, and changes one constant.
- **1.5 STARK verification over a conventional hash** (SHA-256, BLAKE3 or blake2b) with proven-bound parameters. This is a prerequisite for stage 2 and for ZK apps that leave Groth16.
- **1.6 Defaults.** Wallets, exchanges and pools default to hybrid addresses. Relay policy discourages new plain P2PK outputs in the last year before D. This is best effort, not consensus, because covenants hard-code P2PK payouts.

### The freeze is a choice

Whether to freeze, and how, is the main policy decision in this document. The Kaspa discussion has not settled it. This document picks a fixed date with later recovery. The options:

| Option | What it keeps | What it gives up |
| --- | --- | --- |
| No freeze. Those who move use hashed-key addresses ([kccs #37](https://github.com/kaspanet/kccs/pull/37)) or vaults. | Property rights, and no confiscation precedent. Nobody is frozen, including holders who could never use a lift. No lift verifier to trust. Nothing is lost unless a quantum computer appears. | Coins left at exposed addresses go to whoever has a quantum computer first. Groth16-secured funds stay forgeable unless that tag is disabled separately. |
| Rate-limit spends from exposed outputs ("Hourglass"). | No freeze. Taken coins reach the market slowly. | It slows theft and does not stop it. Honest owners are rate-limited too. |
| An emergency fork once theft is visible. | No action until there is evidence. | It stops only later thefts. Automatic reorgs stop at 12 h and pruned nodes drop data after about 30 h, so a rollback would need a coordinated fork inside that window. The [Ethereum proposal](https://ethresear.ch/t/how-to-hard-fork-to-save-most-users-funds-in-a-quantum-emergency/18901) of this kind assumes a rollback. |
| A freeze triggered by a quantum canary, with no date. | The freeze happens only once a quantum computer has been shown. | A sole attacker can decline to claim the canary. The published design answers with a bounty on a puzzle weaker than a real key and with competition between quantum-capable parties: an incentive argument, not a guarantee. Whoever claims it chooses the time. |
| Burn at a fixed date, with no recovery. | Simple. No lift verifier. | Every coin that did not move is destroyed. |
| A fixed date with later recovery (this document). | A known date. Seed-derived coins that did not move stay recoverable. | Holders who did not move and cannot use the lift are frozen for certain, whether or not a quantum computer ever appears. Everyone who did not move is frozen until fork 2 ships. The lift verifier becomes a single barrier. Pressure to unfreeze and a chain split are possible. Theft before D is not stopped. |

BIP-361 is a fixed-date design with one more step: a consensus ban on sends to legacy addresses about three years after its activation, then a restriction of legacy spends two years later, coupled to a rescue protocol. This document uses relay policy for the first step (1.6). A freeze can also be limited to a class or an age of outputs.

What changes with the choice:

- With no freeze, a hybrid address (1.1) protects like any hashed-key address: until its ECC key is first revealed. A spend through the ECC path is exposed while it waits for confirmation, which is short at 10 blocks per second. Funds received again at a revealed address are exposed.
- The lift (stage 2) is needed by every option that freezes and recovers. Without a freeze it has nothing to recover.
- These do not depend on the choice: node hardening (0.1), the vault standard (0.2), the census in 0.3, the zkVM guest deadline in 0.4, native hash-based signatures (1.2), the hash-only commitment (1.3), and STARK verification for ZK apps (1.5).
- These depend on it: the notice in 0.3, the wind-down in 0.4, 1.4, 1.6, and all of stage 2.
- The Groth16 sunset in 1.4 is a separate decision. It is needed under every option, because pairing-based proofs become forgeable when signatures do.

### Stage 2 — fork 2, "lift", whenever it is ready

A lift recovers frozen funds by proving knowledge of the wallet seed. The idea is signature lifting (Sattath and Wyborski). The Ethereum quantum-emergency proposal describes the same recovery with a STARK proof, and BIP-361 sketches a proof of a parent extended private key.

- **2.1 Scope.** Standard single-key outputs only: P2PK, a P2SH-wrapped single key, a single key with a timelock. No hybrid addresses, no covenant inputs, no custom scripts, no multisig. One seed per transaction.
- **2.2 Witness.** A lift is its own transaction type with a witness field for the proof. A proof pushed into a P2PK signature script would fail the one-item stack rule. The proof is a STARK proof of knowledge of a seed `S` such that the master HMAC of `S` followed by a whitelisted derivation template yields every key the transaction uses.
  - It is bound to the transaction id, the network id and the compute budget.
  - The ordinary ECC signatures are still required. This is the exception named in 1.4.
  - Outputs must be hybrid or PQ addresses, ideally of a wallet with a new seed.
  - The proof also outputs a tag `H(domain, S, key)`.
- **2.3 Maturation and challenge.** Lifted outputs mature after a delay, like coinbase outputs, and record the tag and a commitment to their source keys. A challenge transaction with a valid seed proof for the same key and a different tag freezes them. With a sound verifier nobody can find a second seed for a key, so a challenge succeeds only against a forged lift. An owner whose key has no seed cannot challenge.
- **2.4 Verifier honeypot.** Consensus creates, at activation, an output locked to a key that has no seed. A proof alone can spend it. If it is spent, new lifts stop and lifted outputs that have not matured are frozen, until a fork repairs the verifier. It shows a broken verifier only if someone chooses to spend it, and a thief has no reason to.
- **2.5 Mempool.** The transaction id excludes the witness and the compute budget, and the mempool keeps the first transaction it sees for an id. A copy of a lift with an inflated compute budget could hold that slot at a worse fee rate. This is why the proof in 2.2 is bound to the compute budget. The risk is inferred from the code and not tested.

### Stage 3 — what is left

Funds that were neither moved before D nor liftable stay frozen: hybrid addresses whose PQ key was lost, card-generated keys, raw or xprv imports, threshold-ECDSA custody, multisig, covenant positions, lost keys. They are not burned and not salvageable, and there is no identity-based unfreeze.

## What users can rely on

1. Before the freeze you never need your seed. You just send. A message that asks for a seed in order to migrate is always a scam.
2. Recovery has no scheduled deadline. A frozen output stays liftable for as long as lifts are enabled.

Limits of the second point:

- Lifts do not exist before fork 2, and they stop if the honeypot is spent (2.4).
- One action is time-limited and needs a seed: a challenge against a forged lift of your coins (2.3). It matters only if the verifier is broken. Scams will imitate it.

## Holes found in review and how each was handled

| Hole | Resolution |
| --- | --- |
| A freeze could fire before any recovery exists. Conversely, a freeze that waits for recovery may never come. | D is fixed and does not wait for the lift. The cost is accepted: funds can sit frozen until fork 2 ships. |
| A canary inside the plan is a trigger the attacker controls, and it contradicts a fixed date. | Removed from the plan. It remains an option in "The freeze is a choice". |
| Readiness gates become a veto. Thresholds that pull the date earlier are attacker-controlled. | D is a constant. |
| Key rotation certificates signed with ECC before the freeze can be registered by a stealth quantum attacker for other people's keys. | Dropped. |
| Commit–wait–reveal for hidden scripts lets anyone who knows a script preimage bypass the lift. | Dropped. |
| Making every non-empty signature an error after the freeze would change scripts that pass a well-formed invalid signature on purpose. | Only a valid ECC signature is an error. Everything else behaves as today. |
| ECC signatures over data (oracle attestations) would stay valid after D, or stop with no replacement. | 1.4 covers them, and 1.2 adds a PQ check over data. |
| A valid ECC signature is an error after D, but a lift needs ECC signatures. A proof pushed into a signature script also fails the stack rule. | The lift is its own transaction type with a witness field, and the only exception to 1.4. |
| A lift on custom scripts or covenants turns a freeze into a transfer to the counterparty. | The lift covers standard single-key outputs only. |
| A liftable hybrid address would expose users who migrated correctly to a verifier bug. | Hybrid addresses are not liftable. |
| "A second lift freezes the first" hits honest users and enables extortion with a leaked seed. | A seed-derived tag. Only an explicit challenge with a different tag freezes. |
| Whoever derives hybrid addresses can swap the PQ half, and nothing notices before the freeze. | The signer checks its own PQ leaf on every input it signs. The salt comes from the account secret. Keys are exported together with a fingerprint. Custodians run test spends. |
| A second signature under a one-time key lowers the forging cost sharply (note C). | The vault standard covers this case, and many-time schemes become the default once they are cheap (0.2). |
| A signed intent that names no changing state can be replayed by the payee. | The standard requires a state change on every spend and a network id (0.2). |
| A honeypot output that exists before activation could be spent with a plain signature. | Consensus creates it at activation, locked to a key with no seed. |
| A lift needs the seed on a computer. | One reproducible offline tool, and no hosted provers. |

## Residual risks

- **A stealth quantum attacker before D.** Exposed P2PK funds are stolen, as are hybrid funds whose ECC key was already revealed by reuse or a shared xpub. Covenants that trust ECC-signed oracle data or Groth16 proofs can be drained even if their owners migrated. Only early migration and non-reuse help.
- **The lift verifier is a single barrier.** If it breaks, frozen funds can be taken when the owner is absent or the key has no seed, and lifts in progress can be frozen. With a verifier bug an attacker can also copy a published tag. A proof with conservative parameters may not fit the 250 kB limit.
- **Non-liftable holders are frozen.** Pressure to unfreeze and a chain split are possible. A split also replays any signed message that names no network.
- **Covenants.** Permissionless branches keep running after signature branches stop. Multi-party scripts with timeouts change who wins at D. Oracle-fed branches stop at D unless the oracle has moved to PQ attestations. ECC inside zkVM guests is invisible to L1.
- **Address derivation servers.** A watch-only server that derives hybrid addresses can swap the PQ half. The checks in 1.1 notice it at the signer's next spend from that address, not before.
- **Seed phishing.** The challenge in 2.3 gives scams a template with a real deadline.
- **MuHash** rests on an unproven knapsack assumption between 0.1 and 1.3, and inside each lag window if 1.3 uses a lag.
- **Throughput.** With native verification, about 30 spends per block at the smallest FIPS 205 signature (7,856 bytes): 300 per second at 10 blocks per second. Michael Sutton reports early benchmarks of about 100 signatures per block, about 1,000 per second, with native hash-based primitives. In script today the measured figures are 2 per block for that parameter set and 26 per block for KOC. A lift takes a full block.
- **Hardware wallets** must support PQ key generation for hybrid addresses. Devices that cannot be updated must be emptied before D.

## Analysis notes

No human has reviewed these notes. The fourth automated review recomputed the figures in notes A and C and found them consistent.

### A. MuHash once discrete log is easy

- A 3072-bit discrete log costs roughly a hundred to a thousand times more gates than breaking secp256k1. This is a scaling estimate, not a published figure. Signatures fall first.
- With the current import path, an attacker serving a syncing node can add fake entries with integer multiplicities. Duplicates are hashed but stored once. The relation `sum c_i * dlog(h_i) = 0 mod (p-1)` with small non-negative `c_i` is found by lattice reduction: about 300–460 discrete logs and roughly 10^6–10^8 duplicate entries. It uses only fake entries, so it is computed once and works against every pruning point.
- If duplicates are rejected, coefficients are restricted to {-1, 0, 1}. The best known attack is then a generalized-birthday search of about 2^111 in time and memory.
- A forged set misleads newly syncing nodes. It does not by itself move coins on the honest network.

### B. Lift soundness

- A quantum attacker knows every exposed leaf private key. If an account xpub leaked, it also knows the account private key and chain code.
- The statement therefore starts at the seed, with the master HMAC step mandatory, and uses whitelisted path templates. Proving knowledge of a hardened ancestor key, as the BIP-361 sketch does, is not enough here, because nobody can check that an ancestor key was never exported.
- Reaching a given key from a chosen seed or chain code is a generic preimage search.
- The proof must be zero-knowledge, because the same seed often protects other chains.

### C. One-time signatures in a UTXO chain

- The figures below are this document's own estimate for KOC's parameters (64 chains of 16 positions, fixed digit sum 480). They are not from KOC.
- After two signatures under one key, forging typically costs about 2^72 classical hash trials. After three it costs about 2^44. The spread across keys and messages is several bits either way: roughly 2^65–2^80 and 2^39–2^50.
- KOC's intent binding removes the cases where only the outpoint changes, and a fee bump paid by a sponsor keeps the same signature.
- What remains, according to KOC's documentation: a change to the signed terms (destination, amount, self-paid allowance), a restored backup or a second signer, a guard reused across wallet files, and a chain split, because the intent names no network.

### D. MuHash plus LtHash, compared with a hash-only root

- The suggestion in the R&D chat is FreshAir08's, supported by Aglovale: keep MuHash, add LtHash, and make the header commit to both. A forged set must then match both. Ori Newman has said that he discussed the possibility with FreshAir08.
- Requiring both is at least as strong as the stronger of the two. Aglovale reports negligible time per block in his test and estimates about 2.2 GB more pruned storage.
- In its common parameter set, LtHash is currently the weaker half. Ding, Gong, Jiang and Tang ([ePrint 2026/2083](https://eprint.iacr.org/2026/2083)) describe a classical collision attack on LtHash16 that needs no duplicate entries. The abstract estimates about 2^81 hash queries and at most 2^101 bit operations, against a design claim of 200 bits. This author has read only the abstract. Compare about 2^111 for duplicate-free MuHash once discrete log is easy (note A). By the scaling the abstract states, wider elements raise the attack cost far more than a longer vector.
- Once discrete log is easy, the MuHash condition is one more linear equation, modulo `p-1`, on the same small unknowns as LtHash's equations. So the pair rests on one kind of assumption, that short solutions of linear equations are hard to find, and not on two independent ones. Whether the published attack extends to the joint system has not been established here.
- A hash-only root (1.3) rests on the collision resistance of a hash alone, apart from any lag window. A flat hash costs a pass over the whole set per pruning point. An incremental tree moves that cost to every block.
- The two routes combine: MuHash plus LtHash per block, and a hash-only root per pruning point.
- The import check (0.1) is needed in either route. LtHash adds vectors modulo a small `q` (2^16 in the common parameter set), so `q` copies of any entry add zero. While duplicates are accepted, the forgery of note A carries over with `q` times the entries: about 10^11 to 10^13, which is terabytes of data. The import path has no cap on the count.

## Open questions

- Should there be a freeze, and of which kind? See [The freeze is a choice](#the-freeze-is-a-choice).
- What should D be? BIP-361 runs about five years from its activation to the restriction of legacy spends.
- Can a seed-knowledge proof with conservative parameters fit in one transaction?
- Is "frozen, never burned" stable for a fair-launch coin?
- Is the challenge in 2.3 worth the phishing template it creates?
- Should a vault intent carry an expiry and a cancel path?
- If LtHash is used, with which parameters?

## Prior work

- Sattath and Wyborski, [Protecting Quantum Procrastinators with Signature Lifting](https://eprint.iacr.org/2023/362): signature lifting, and quantum canaries, which the paper credits to Justin Drake.
- [BIP-361](https://bips.dev/361/) (draft): a ban on sends to legacy addresses, then a restriction of legacy spends coupled to a rescue protocol. BIP-360 (Pay-to-Merkle-Root) removes the exposed key path and adds no PQ signature.
- Babbush et al., [Securing Elliptic Curve Cryptocurrencies against Quantum Vulnerabilities: Resource Estimates and Mitigations](https://arxiv.org/abs/2603.28846): resource estimates, and the policy options "do nothing", "burn" and "hourglass".
- Vitalik Buterin, [How to hard-fork to save most users' funds in a quantum emergency](https://ethresear.ch/t/how-to-hard-fork-to-save-most-users-funds-in-a-quantum-emergency/18901): a rollback, then recovery with a STARK proof of a seed.
- Kaspa R&D discussion: gaurav's phased proposal; the open pull requests [#37](https://github.com/kaspanet/kccs/pull/37) (Pay-to-Public-Key-Hash via P2SH) and [#38](https://github.com/kaspanet/kccs/pull/38) (a hierarchy for HD wallets) in kaspanet/kccs; Michael Sutton's [kaspa-ots-chain](https://github.com/michaelsutton/kaspa-ots-chain); Aglovale's [kaspa-pqv](https://github.com/aglov413/kaspa-pqv) and his [LtHash branch](https://github.com/aglov413/rusty-kaspa/tree/dk-lthash-shadow/crypto/lthash); FreshAir08's suggestion to require both MuHash and LtHash.
- Shai Wyborski's April 2026 thread on the UTXO commitment, known to this author only through secondary reports.
- Ding, Gong, Jiang and Tang, [Two-Bit Lifting for Ternary SIS: Polynomial-Time Collision Attacks on LtHash](https://eprint.iacr.org/2026/2083) (preprint).
