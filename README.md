# Kaspa post-quantum migration: an outline of the discussion

This document pulls together ideas from the Kaspa R&D discussion and from prior work (see [Prior work](#prior-work)) into one outline, and adds a sketch of the parts the author could not find worked out.

**Status: draft for discussion. Not a KIP.**

- Code facts were read from a rusty-kaspa tree with post-Toccata parameters. The pruning-point UTXO import path and the sanity-check setting were also checked against upstream `master`. Locations are given by file or function name.

## Why this exists

The Kaspa discussion already holds most of the pieces: a phased proposal, hashed-key addresses, script-level vaults, native hash-based signatures, STARK opcodes, and ideas for the UTXO commitment. They are spread over chat threads, pull requests and posts. This document gathers them into one picture. It also sketches parts where the author could not see how far the discussion has gone, so that they can be discussed as well:

1. **Coins that never move.** A standard Kaspa address contains the public key itself, so supply held at such addresses is exposed at rest. gaurav's phased outline in the R&D chat (June 2025) names their recovery as a third phase, using Shai Wyborski's proposals or an attestation made before Q-day. His written proposals cover the first phase. The author could not find a description of what a freeze and a recovery would look like in Kaspa. How much supply is exposed has not been measured here (item 0.3).
2. **The UTXO commitment.** MuHash's security proof needs discrete log hardness, and nodes that sync from a pruning point trust it. Shai Wyborski raised this in a post of April 2026: an attacker who finds another UTXO set with the commitment of the latest pruning block can build a heavier competing chain on it, a 51% attack whose cost is proportional to the length of a pruning window in real time. The discussion has ideas for a replacement. Less visible is how a forged set would reach a node: the import path (item 0.1).
3. **Groth16 verification.** Pairing-based proofs become forgeable. Post-quantum STARK opcodes are in Michael Sutton's outline of next steps. Less visible is what happens to funds that Groth16 secures.

For these parts the document is the author's own thinking about how they might look.

## Facts the outline depends on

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
| The pruning-point UTXO import writes each chunk with a plain overwrite and adds every received entry to the MuHash accumulator. At import, the only check on the set as a whole is the final hash against the header, and nothing rejects duplicates or checks order. Later, kaspad rehashes the stored set each time the pruning point moves and exits on a mismatch. That sanity check is currently always on. | `append_imported_pruning_point_utxos`, `sync_pruning_point_utxoset`, `assert_utxo_commitment`, `kaspad/src/args.rs` |
| Honest peers send that set in database key order. | `consensus/src/model/stores/utxo_set.rs` |
| Wallet derivation is not uniform: BIP32 `m/44'/111111'/a'/c/i`, a legacy scheme under `m/44'/972`, xprv and raw-key imports without a seed, P2SH multisig. | `wallet/keys`, `wallet/core` |

## The outline

Terms used below:

- **Hashed-key address**: an address that commits to an ECC key by hash, so the key stays hidden until the first spend. kccs #37 builds one with P2SH.
- **Hybrid address**: an address that commits to an ECC key and a PQ key. Either can spend (1.1).
- **D** and **the freeze**: the date from which an output whose own script checks an ECC signature, in practice a P2PK output, can no longer be spent with that signature (1.4). **The wider freeze** is a branch in which every ECC signature stops ([The freeze is a choice](#the-freeze-is-a-choice)).
- **Lift**: recovery of a frozen output with a proof of knowledge of the wallet seed (stage 2).

### Stage 0 — now, no fork

- **0.1 Node hardening.** When importing the pruning-point UTXO set, reject any entry whose outpoint is not strictly greater than the previous one, across the whole stream and not only inside a chunk. Outpoints are ordered by the 32 transaction-id bytes and then the index as four little-endian bytes. This is the order of the stored database keys, in which honest peers already send, so it is a peer-to-peer rule that needs no fork. Comparing the index as a number differs from index 256 on and would reject honest peers. Each received entry then counts once, which removes the duplicate-based forgery estimated in note A at import time. Today kaspad notices such a set only afterwards, when it rehashes the stored set at the next pruning-point move and exits on a mismatch. An order-free variant compares the number of entries received with the number of keys stored.
- **0.2 An opt-in PQ vault convention.** Hash-based signatures verified in script, with wallet reference implementations and a KCC, as Michael Sutton's outline suggests. Two prototypes already show that no fork is needed. kaspa-ots-chain describes itself as experimental and still needing independent audit, and kaspa-pqv as working on testnet-10, not audited and not for mainnet funds.
  - Michael Sutton's [kaspa-ots-chain](https://github.com/michaelsutton/kaspa-ots-chain) (KOC) is a one-time-signature vault. Its measurements, made offline in the rusty-kaspa VM: a 2,080-byte signature, 9,530 bytes per payment, 26 payments per block.
  - Aglovale's [kaspa-pqv](https://github.com/aglov413/kaspa-pqv) implements many-time schemes and has spent on testnet-10. SLH-DSA-128s (FIPS 205) takes 97,473 bytes per spend, 2 per block. SLH-DSA-128-24, a 2^24-signature set from the SP 800-230 draft, takes 25,926 bytes, 9 per block, and about 23 s to sign in his measurements, on a six-core desktop CPU without SHA extensions, which he gives as an upper bound. Most of that signing work builds a tree that is the same for every signature, so a wallet that keeps the whole tree (about 130 MB) repeats only about a fifth of the work each time. In the author's own test of the same parameters on an eight-core phone with SHA-2 instructions, not checked against official test vectors, the first signature took 11.3 s and later ones 2.3 s.
  - The two kinds trade off differently, and a convention could cover both. In script a one-time vault is roughly three to ten times smaller. A one-time key signs one message only (note C). The covenant enforces the on-chain sequence of keys; what it cannot see is a second signature made off-chain, which is gaurav's argument for stateless schemes. Many-time stateless schemes avoid that case, at about three times the bytes at FIPS 205 sizes even with native verification (1.2).
  - KOC introduces two ideas that this outline builds on.
    - *The signature covers a payment intent tied to the vault's covenant id and current guard, not to an outpoint.* The same signature stays usable when the outpoint changes, so the owner does not sign again. In KOC the guard rotates with every payment, which is what prevents replay. Its documentation notes that the signer rejects guards from its current wallet file only, and that a guard reused from an older file would make an earlier payment valid again. A many-time key would need a counter for the same effect.
    - *A stable deposit address.* Ordinary wallets pay an address that does not change when the vault's key rotates, and a later sweep moves the funds into the vault. In KOC the sweep's fee comes from an ordinary ECC-signed input. Under the freeze in 1.4 that input would come from a hashed-key address, as with the fee management funds in Michael Sutton's outline. Under the wider freeze it would have to come from a PQ-authorized input or from a capped part of the deposit. KOC's documentation also notes that an address serves one vault for its lifetime, and that a payment sent to the vault's own address cannot be spent.
- **0.3 Census and policy.** Measure supply by exposure class and dormancy. List which wallets derive keys from a seed and which do not. If a freeze is chosen, publish its policy as a KIP so that the notice period starts.
- **0.4 Applications.** Covenant apps and token standards accept covenant-id or PQ owners, and publish what happens to each position once ECC signatures can be forged. Covenants that rely on ECC-signed oracle data plan their move to PQ attestations (1.2). Rollups and bridges whose zkVM guests verify ECC or Groth16 internally set their own upgrade deadline, because L1 cannot see inside a guest.

### Stage 1 — fork 1, "PQ-ready with a backstop"

Nothing is disabled at activation.

- **1.1 Hybrid address.** A hash commitment to both an ECC key and a hash-based PQ key. It follows the shape of gaurav's second phase as first outlined, an address type in the style of BIP-360 that lets the owner choose among PQ signature schemes. Here one entry is Schnorr and the other is hash-based, and either can open it. Ori Newman's idea of scripts in which an oracle tells when the quantum era has started is a related shape; here the owner chooses the path at each spend. Which hash-based scheme sits in the PQ entry is left open (1.2).
  - Why this shape: a hashed-key address is as light, but its coins have to be moved once ECC becomes unsafe, and that move reveals the key. A PQ-only vault needs no second move, but pays the PQ size from the first spend. This shape tries to combine the light spend of the first with the single move of the second.
  - It is spent with the ECC signature at today's cost for as long as the owner trusts ECC. The PQ path is valid from activation. The freeze in 1.4 does not touch a hybrid address. Under the wider freeze, only the PQ path would remain.
  - One migration, cheap. A hybrid address is never lifted (stage 2). Once ECC is unsafe the PQ key is its only safe way out, so the owner must keep it.
  - The ECC key stays hidden until the first ECC-path spend, as with any hashed-key address. Hybrid ECC keys use their own derivation purpose, following the kccs drafts #37 and #38, so that the extended public key of a P2PK wallet does not reveal them.
  - The PQ key may be shared per account, so one PQ signature can authorize all inputs of that key. This is allowed only under `SIGHASH_ALL` and only for stateless schemes. The signature commits to each covered input's outpoint, amount and script.
  - The PQ key and a salt key are derived from the wallet seed by a fixed path, so a restore from the mnemonic rebuilds every address. The per-address salt in the PQ entry comes from the salt key. It keeps addresses unlinkable until the first PQ-path spend reveals the shared key.
  - Against a swapped PQ key or salt: the signer checks every input it signs and every output it pays to itself against its own PQ entry, ECC path included. Funded addresses that have never been spent are audited offline at intervals. A watch-only export carries the xpub, the PQ key and the salt key, with a fingerprint shown on the device. Custodians run periodic test spends through the PQ path.
  - Wallets must not show the new address type before activation, because unknown script versions are spendable by anyone.
- **1.2 Native hash-based signature verification** with standard parameter sets, including FIPS 205, so that custodians' HSMs can sign. It includes a check of a signature over data, so that oracles can migrate. Data is hashed under its own tag, so that a transaction digest can never be presented as data.
- **1.3 Hash-only commitment to the pruning-point UTXO set** in a new header field. A node does not serve an imported set to others until it has checked that root. MuHash stays for per-block checks.
  - The simplest form computes a flat hash once per pruning point and checks it in chain-block validation with a fixed lag. A node that syncs inside the lag keeps the set provisional.
  - Two ways to avoid the lag, neither built: compute the root from a snapshot during the roughly 30 h before a block becomes the pruning point; or keep an incremental Merkle tree per block (rusty-kaspa already has a sparse Merkle tree crate).
  - The R&D discussion suggests another route, a header that requires both MuHash and LtHash: note D compares the two.
- **1.4 A fixed freeze date D for outputs that show their key, hard-coded in fork 1.** It does not wait for stage 2. This is one of several options: see [The freeze is a choice](#the-freeze-is-a-choice).
  - From D, a valid ECC signature is a script error when the script public key itself checks it. That freezes P2PK outputs (address versions 0 and 1), where the key is visible at rest, and any other bare script that checks an ECC signature, whether or not it shows the key. An empty or invalid signature behaves as today. The one exception is a lifted input of the lift transaction that fork 2 defines (2.2).
  - ECC signatures checked by a script that the output commits to only by hash stay valid, for transactions and for data: P2SH scripts, which include hashed-key addresses, and the ECC entry of a hybrid address. This leaves in place the Schnorr path behind hashed keys that Michael Sutton's outline keeps for small holdings and fee funds.
  - A wider freeze, which ends every ECC signature, is described as a branch in that section.
  - From D, the Groth16 tag is a script error. This is a separate decision that shares the date.
  - D is the latest date. Moving it earlier is an ordinary fork with notice, and changes one constant.
- **1.5 STARK verification over a conventional hash** (SHA-256, BLAKE3 or blake2b) with proven-bound parameters. This is a prerequisite for stage 2 and for ZK apps that leave Groth16.
- **1.6 Defaults.** Wallets, exchanges and pools default to hybrid addresses. Relay policy discourages new plain P2PK outputs in the last year before D and rejects them from D, because such an output is frozen at birth. This is best effort, not consensus, because covenants hard-code P2PK payouts.

### The freeze is a choice

Whether to freeze, and how, is the main policy decision in this document. The author did not find a freeze worked out in the Kaspa discussion. The measures the author found there are voluntary, and Michael Sutton's outline keeps Schnorr behind hashed keys for small holdings and fee funds. The option worked out here is a fixed date that freezes, in practice, only outputs that show their key, with later recovery. It leaves that Schnorr path in place. A standard Kaspa address contains the key itself, so this still covers the coins at standard addresses that never move. It does not cover covenant or token positions that store an owner's key in clear, such as the `p2pk-schnorr/v1` authority of KCC-2 (Authority Schemes). KCC-2 also defines hashed-key, script-hash and covenant-id authorities, which do not show a key. Positions that store a key in clear are left to the applications (0.4). A wider freeze, which ends every ECC signature, is a branch. The options:

| Option | What it keeps | What it gives up |
| --- | --- | --- |
| No freeze. Those who move use hashed-key addresses ([kccs #37](https://github.com/kaspanet/kccs/pull/37), by Ori Newman with gaurav) or vaults. | Property rights, and no confiscation precedent. Nobody is frozen, including holders who could never use a lift. No lift verifier to trust. Nothing is lost unless a quantum computer appears. | Coins left at exposed addresses go to whoever has a quantum computer first. Groth16-secured funds stay forgeable unless that tag is disabled separately. |
| Per-owner opt-in. Owners lock coins in scripts with a trigger of their choice, such as an oracle or a prize challenge that shows the quantum era has started (Ori Newman's idea). | Fully voluntary. Different approaches can compete. | Coins whose owners did not opt in stay exposed. |
| Rate-limit spends from exposed outputs ("Hourglass"). | No freeze. Taken coins reach the market slowly. | It slows theft and does not stop it. Honest owners are rate-limited too. |
| An emergency fork once theft is visible. | No action until there is evidence. | It stops only later thefts. Automatic reorgs stop at 12 h and pruned nodes drop data after about 30 h, so a rollback would need a coordinated fork inside that window. The [Ethereum proposal](https://ethresear.ch/t/how-to-hard-fork-to-save-most-users-funds-in-a-quantum-emergency/18901) of this kind assumes a rollback. |
| A freeze triggered by a quantum canary, with no date. | The freeze happens only once a quantum computer has been shown. | A sole attacker can decline to claim the canary. The design in Sattath and Wyborski, which expands on Justin Drake's proposal, answers with a bounty on a puzzle weaker than a real key and with competition between quantum-capable parties, which rests on incentives. Whoever claims it chooses the time. In that design the canary's death starts a countdown of about two months, after which pre-quantum outputs can be spent only through the paper's commit-and-reveal protocols, so restriction and recovery start together. |
| Burn at a fixed date, with no recovery. | Simple. No lift verifier. | Every coin that did not move is destroyed. |
| A fixed date for outputs that show their key, with later recovery (this document, 1.4). | A known date. Seed-derived coins that did not move become recoverable if fork 2 ships. ECC behind a hashed key keeps working, so spends stay light and nothing changes for owners who moved. | Holders who did not move and cannot use the lift are frozen for certain, whether or not a quantum computer ever appears. Everyone who did not move is frozen until fork 2 ships. The lift verifier becomes a single barrier. Pressure to unfreeze and a chain split are possible. Theft before D is not stopped. Three exposures remain after D: an ECC spend from a hashed key while it waits for confirmation; funds behind a script hash whose ECC keys are already public, through an earlier spend, a shared xpub, or a covenant state that stores the key; and ECC-signed oracle data. Sattath and Wyborski note that an agreed date could be a source of great contention and might come too early, with unnecessary loss of coins, or too late; they propose a canary, and their spending methods do not depend on how the time is chosen. |
| A fixed date for every ECC signature, with later recovery (the wider branch). | A known date and later recovery, as above. It closes those three exposures. | Everything in the row above except the three exposures. In addition the light ECC path ends for everyone, so every spend pays the PQ size whether or not a quantum computer exists. Owners of hashed-key addresses must move again before that date. P2SH multisig and covenant signature branches stop, with no lift. |

BIP-361 is a fixed-date design in two steps: a consensus ban on sends to legacy addresses about three years after its activation, then a restriction of legacy spends two years later, coupled to a rescue protocol. Its second step restricts every ECDSA and Schnorr spend, with no exception for hashed addresses, so it is of the wider kind. This document uses relay policy in place of the first step (1.6). The freeze in 1.4 is limited to one class of outputs. A freeze can also be limited by the age of outputs.

The wider branch in detail: from its date, a valid ECC signature is a script error in every script, for transaction signatures and for signatures over data, again except on a lifted input. It can share the date D or be a later step with a date of its own. A hybrid address then keeps only its PQ path, and the lift scope (2.1) would also have to take P2SH-wrapped single keys.

What changes with the choice:

- With no freeze, or with the freeze in 1.4, a hybrid address (1.1) protects like any hashed-key address: until its ECC key is first revealed. Its owner can still leave through the PQ path without ever revealing that key. A spend through the ECC path is exposed while it waits for confirmation. That is short at 10 blocks per second, except when the mempool is congested or when the node that first receives the transaction holds it back. Funds received again at a revealed address are exposed. Under the wider freeze none of this applies, because only the PQ path remains.
- In this outline, every option that freezes and recovers uses the lift (stage 2). Without a freeze it has nothing to recover. Sattath and Wyborski also describe a recovery with no lifted signature, restrictive FawkesCoin: the owner commits, waits, and then reveals a parent extended secret key, and pays the fee from a post-quantum output.
- These stay in the outline whichever option is chosen: node hardening (0.1), the vault convention (0.2), the census in 0.3, the position plans and the zkVM guest deadline in 0.4, native hash-based signatures (1.2), the hash-only commitment (1.3), and STARK verification for ZK apps (1.5).
- These depend on the choice: the notice in 0.3, 1.4, 1.6, and all of stage 2.
- The Groth16 sunset in 1.4 is a separate decision. Some answer is needed under every option, because pairing-based proofs become forgeable when signatures do. This outline disables the tag at D. The alternative is to leave it to applications.

### Stage 2 — fork 2, "lift", whenever it is ready

A lift recovers frozen funds by proving knowledge of the wallet seed. A quantum attacker can compute a private key from a visible public key, but not the seed behind it, so the proof works for keys that were derived from a wallet seed. The idea comes from signature lifting (Sattath and Wyborski), in the variant the paper calls seed lifting. The paper's seed-lifted signature is built from Picnic and exposes the wallet's master secret key, and the paper does not recommend posting lifted signatures on chain directly, because of their size. Its own protocol, Lifted FawkesCoin, is commit, wait and reveal, and the lifted signature reaches the chain only if the spender fails to reveal in time. The lift sketched below is a different construction and is this author's own: a zero-knowledge STARK proof in every lift, with no commit and reveal. The Ethereum quantum-emergency proposal describes the same recovery with a STARK proof, and BIP-361 sketches a proof of a parent extended private key. gaurav's chat outline names this recovery as its third phase.

- **2.1 Scope.** Frozen P2PK outputs only (address versions 0 and 1). Nothing else can be an input of a lift: no hybrid address, no covenant input, no custom script, no multisig. One seed per transaction. Every input of a lift transaction is such an output, with its key in the proof. A lift has no other inputs, so its fee comes out of the lifted value.
- **2.2 Witness.** A lift is its own transaction type with a witness field for the proof. A proof pushed into a P2PK signature script would fail the one-item stack rule. The proof is a STARK proof of knowledge of a seed `S` such that the master HMAC of `S` followed by a whitelisted derivation template yields every key the transaction uses.
  - It is bound to the transaction id, the network id and the compute budget, and the witness has one canonical encoding.
  - The ordinary ECC signatures are still required on the lifted inputs, so that a verifier bug alone cannot lift coins without their key. This is the exception named in 1.4, and it applies to no other input.
  - Outputs must be hybrid addresses, ideally of a wallet with a new seed, so that lifted coins have a PQ path.
  - The proof also outputs a tag `H(domain, S, key)`.
  - The proof is made with one reproducible offline tool. There are no hosted provers.
- **2.3 Maturation and challenge.** Lifted outputs mature after a delay, like coinbase outputs, and record the tag and a commitment to their source keys. A challenge transaction with a valid seed proof for the same key and a different tag locks them until a fork resolves the fault. With a sound verifier nobody can find a second seed for a key, so a challenge succeeds only against a forged lift. An owner whose key has no seed cannot challenge. A challenge spends the challenged outputs into that locked state and may take a capped fee from them, because the challenger may hold nothing else that is spendable.
- **2.4 Verifier honeypot.** Consensus creates, at activation, an output locked to a key that has no seed. Only a proof can spend it, with no ECC signature, in a transaction with no other input. If it is spent, new lifts stop and lifted outputs that have not matured are locked, until a fork repairs the verifier. The output of that spend is exempt, so the finder keeps the bounty. It shows a broken verifier only if someone chooses to spend it, and a thief has no reason to.
- **2.5 Mempool.** The transaction id excludes the witness and the compute budget, and the mempool keeps the first transaction it sees for an id. A copy of a lift with an inflated compute budget could hold that slot at a worse fee rate. This is why the proof in 2.2 is bound to the compute budget. The risk is inferred from the code and not tested.

### Stage 3 — what is left

Funds frozen by 1.4 that were neither moved before D nor liftable stay frozen: card-generated keys, raw or xprv imports, threshold-ECDSA custody, bare scripts, and keys whose seed is lost. They are not burned and not salvageable, and there is no identity-based unfreeze. In Sattath and Wyborski's terms an output that nobody can spend is burnt, which is what these are unless a later fork decides otherwise. The paper describes a route for keys with no seed that this outline does not take, unrestrictive FawkesCoin: the spender leaves a deposit as valuable as the output, and during a challenge period, for which the paper proposes one year, a holder of the seed can post a fraud proof. The paper notes that an output known to have no seed would then be taken by a quantum adversary. The freeze in 1.4 does not reach P2SH multisig, covenant positions or hybrid addresses. The wider freeze would stop P2SH multisig and covenant signature branches, which are not liftable. A hybrid address would keep its PQ path.

## What users could rely on

If this outline were adopted as written:

1. Before D you never need your seed. You just send. A message that asks for a seed in order to migrate is a scam.
2. Recovery has no scheduled deadline. A frozen P2PK output whose key comes from a seed stays liftable for as long as lifts are enabled.

Limits of the second point:

- Lifts do not exist before fork 2, and they stop if the honeypot is spent (2.4).
- One action is time-limited and needs a seed: a challenge against a forged lift of your coins (2.3). It matters only if the verifier is broken. Scams will imitate it.

## Points the outline takes into account

The author believes the outline takes the following points into account.

| Point | How the outline answers it |
| --- | --- |
| A freeze that waits for a recovery mechanism may never come. | D is fixed and does not wait for the lift. The cost is that funds can sit frozen until fork 2 ships. |
| A trigger that can pull the freeze earlier, such as a canary or a threshold, can be timed by an attacker. A gate that waits for readiness may never open. | D is a constant. A canary appears only as an option in "The freeze is a choice". |
| Ending every ECC signature would remove the light Schnorr path that Michael Sutton's outline keeps for small holdings and fee funds, and every spend would pay the PQ size whether or not a quantum computer exists. | The freeze in 1.4 covers, in practice, only outputs that show their key. The wider freeze is described as a branch. |
| An ECC spend from a hashed key shows the key while it waits, and a node that receives it first can hold it back. | A hybrid address has a PQ path for this case (1.1). For hashed-key addresses it is listed under residual risks. |
| Making every non-empty signature an error would change scripts that pass a well-formed invalid signature on purpose. | In 1.4 and in the wider freeze, only a valid ECC signature is an error. An empty or invalid one behaves as today. |
| ECC signatures over data (oracle attestations) become forgeable, and stopping them needs a replacement first. | 1.2 adds a PQ check over data, and 0.4 asks applications to plan the move. The freeze in 1.4 leaves ECC data checks valid. The wider freeze would end them. |
| A lift needs valid ECC signatures after D, and a proof cannot ride in a signature script. | The lift is its own transaction type with a witness field. Its lifted inputs are the only exception to 1.4, and it has no other inputs. |
| A lift on custom scripts or covenants would turn a freeze into a transfer to the counterparty. | The lift covers frozen P2PK outputs only. |
| A liftable hybrid address would expose users who migrated correctly to a verifier bug. | Hybrid addresses are not liftable. |
| A rule where a second lift freezes the first would hit honest users and enable extortion with a leaked seed. | A seed-derived tag. Only an explicit challenge with a different tag locks an output. |
| Whoever derives hybrid addresses can swap the PQ entry, and nothing notices until the PQ path is needed. | The signer checks its own PQ entry on every input it signs and every output it pays to itself. Funded addresses that were never spent are audited at intervals. The PQ key and the salt key come from the seed and are exported together with a fingerprint. Custodians run test spends. |
| A second signature under a one-time key lowers the forging cost sharply (note C). | 0.2 lists it as a point for the vault convention. Many-time schemes avoid it at about three times the bytes. |
| A signed intent that names no changing state can be replayed by the payee. | KOC's rotating guard prevents this. A many-time key would need a counter (0.2). |
| A honeypot output that exists before activation could be spent with a plain signature. | Consensus creates it at activation, locked to a key with no seed. |
| A signature over data could be presented as a transaction signature. | Data is hashed under its own tag (1.2). |
| A new plain P2PK output after D is frozen at birth. | Relay policy rejects such outputs from D (1.6). |
| A lift needs the seed on a computer. | One reproducible offline tool, and no hosted provers. |

## Residual risks

- **A stealth quantum attacker.** Before D, exposed P2PK funds can be stolen. Before and after D, so can funds behind a script hash whose ECC keys are already public: hashed-key and hybrid funds after an earlier spend from the same address or a shared xpub, a multisig address that has been spent from, and covenant positions that store an owner's key in clear. Covenants that trust ECC-signed oracle data, or Groth16 proofs before D, can be drained even if their owners migrated. Early migration, non-reuse and the PQ path help.
- **ECC spends after D.** The freeze in 1.4 leaves ECC signatures behind hashed keys valid. Such a spend shows its key while it waits for confirmation, and a node that receives it first can hold it back to gain time. A hybrid owner can use the PQ path instead. An owner of a hashed-key address has no such path in this outline. The paper's answers for this case are commit and reveal, or key lifting, a lifted signature for a key committed by hash. The wider freeze would close this exposure.
- **The lift verifier is a single barrier.** If it breaks, frozen funds can be taken when the owner is absent or the key has no seed, and lifts in progress can be locked. With a verifier bug an attacker can also copy a published tag. A proof with conservative parameters may not fit the 250 kB limit.
- **Non-liftable holders are frozen.** Pressure to unfreeze and a chain split are possible. A split also replays signed vault intents on both sides, because both sides share the same live vault state. For a one-time key, signing a different intent on each side is a second signature.
- **Covenants.** A covenant script that sits behind a script hash is not touched by the freeze in 1.4: its signature branches keep running and can be forged once the script's keys are public, and ECC-signed oracle data stays accepted and becomes forgeable unless the oracle has moved to PQ attestations. Branches that verify Groth16 stop at D. A covenant that hard-codes a P2PK payout creates a frozen output after D. Under the wider freeze, signature and oracle-fed branches would stop while permissionless branches keep running, and multi-party scripts with timeouts would change who wins. ECC inside zkVM guests is invisible to L1.
- **Address derivation servers.** A watch-only server that derives hybrid addresses can swap the PQ entry. The checks in 1.1 notice it when the signer next spends from that address or audits it, not before.
- **Seed phishing.** The challenge in 2.3 gives scams a template with a real deadline.
- **MuHash.** From the time 0.1 is in place until 1.3 is active, it rests on an unproven knapsack assumption. The same holds inside each lag window if 1.3 uses a lag.
- **Throughput.** Under the freeze in 1.4, spends through ECC behind a hashed key keep today's size. For PQ spends with native verification, about 30 spends per block at the smallest FIPS 205 signature (7,856 bytes): 300 per second at 10 blocks per second. Michael Sutton reports early benchmarks of about 100 signatures per block, about 1,000 per second, with native hash-based primitives. By this document's arithmetic that is at most about 2.5 kB per spend, about the size of a one-time signature. In script today the measured figures are 2 per block for that parameter set and 26 per block for KOC. A lift takes most of a block and pays its fee from the lifted value, so small balances may not be worth lifting. Next to a proof of the test seal's size, the byte limit leaves room for roughly 150 to 230 inputs. At today's compute prices (1 per byte, 250,000 for the STARK tag, 1,000 per signature check, against a block limit of 500,000) only about 20 fit, unless fork 2 prices a lift differently. A large holder needs several lifts either way.
- **Hardware wallets** must support PQ key generation for hybrid addresses. The author's signing times in 0.2 are for a phone. Even with the tree kept on a host, the part repeated for every signature is, by a rough count, an hour or more on a hardware wallet for SLH-DSA-128-24. Devices that cannot be updated must move their funds off P2PK addresses before D.

## Analysis notes

These are the author's estimates.

### A. MuHash once discrete log is easy

- A 3072-bit discrete log costs roughly a hundred to a thousand times more gates than breaking secp256k1. This is a scaling estimate, not a published figure. Signatures fall first. Michael Sutton's outline describes MuHash as something to keep looking at, but less related to the current calls for migration.
- With the current import path, an attacker serving a syncing node can add fake entries with integer multiplicities. Duplicates are hashed but stored once. The relation `sum c_i * dlog(h_i) = 0 mod (p-1)` with small non-negative `c_i` is found by lattice reduction: about 300–460 discrete logs and roughly 10^6–10^8 duplicate entries. It uses only fake entries, so it is computed once and works against every pruning point.
- If duplicates are rejected, coefficients are restricted to {-1, 0, 1}. The best known attack is then a generalized-birthday search of about 2^111 in time and memory, with a discrete log for every list element.
- Shai Wyborski's post describes the consequence as a 51% attack: locate the commitment of the latest pruning block, find another UTXO set with the same commitment, and build a heavier competing chain that assumes the manufactured set. The post stresses that this takes one application of Shor's algorithm, possibly with some mix-and-match to reach a set the attacker wants, that block rate and difficulty do not make it harder, and that its cost is proportional to the length of a pruning window in real time, so a shorter window is less secure. As a partial solution it discusses relying on archival nodes, which would then have to be trusted. The estimates in this note are for a narrower question: a set that the current import path would accept from a serving peer, and the number of discrete logs that takes.
- Without majority hashrate, a forged set misleads the node that imported it and whoever trusts that node. It does not move coins on the honest network, and the node cannot pass the set on, because it serves each key once and the hash then fails. kaspad detects such a set when the pruning point next moves, which happens roughly every 12 h: it rehashes the stored set and exits on a mismatch. That sanity check is currently always on, and a code comment plans to make it optional. Before that, the node follows the network only until a transaction touches an entry on which its set differs. When an honest spend uses an entry the node lacks, or a block carrying a spend of a forged entry is merged, the UTXO commitment the node computes no longer matches the block header, and it leaves the chain (`verify_expected_utxo_state`).

### B. Lift soundness

- A quantum attacker knows every exposed leaf private key. If an account xpub leaked, it also knows the account private key and chain code.
- The statement therefore starts at the seed, with the master HMAC step mandatory, and uses whitelisted path templates. The BIP-361 sketch proves knowledge of a parent extended private key. This outline starts at the seed instead, because nobody can check that an ancestor key was never exported.
- Reaching a given key from a chosen seed or chain code is a generic preimage search.
- The proof must be zero-knowledge, because the same seed often protects other chains.

### C. One-time signatures in a UTXO chain

- The figures below are this document's own estimate for KOC's parameters (64 chains of 16 positions, fixed digit sum 480). They are not from KOC.
- After two signatures under one key, forging typically costs about 2^72 classical hash trials. After three it costs about 2^44. The spread across keys and messages is several bits either way: roughly 2^65–2^80 and 2^39–2^50. A quantum search needs about the square root of these counts: roughly 2^36 and 2^22 iterations.
- KOC's intent binding removes the cases where only the outpoint changes, and a fee bump paid by a sponsor keeps the same signature.
- What remains, according to KOC's documentation: a change to the signed terms (destination, amount, self-paid allowance), a restored backup or a second signer, a guard reused across wallet files, and a chain split, where the same intent is valid on both sides.

### D. MuHash plus LtHash, compared with a hash-only root

- The suggestion in the R&D chat is FreshAir08's, supported by Aglovale: keep MuHash, add LtHash, and make the header commit to both. A forged set must then match both. Ori Newman wrote on X that he discussed the possibility with FreshAir08.
- Requiring both is at least as strong as the stronger of the two. Aglovale's branch keeps 2,048 bytes of state per block against MuHash's 384. By his branch's figures, running both costs about 9% more validation time per transaction, which he calls negligible, and about 2.2 GB more pruned storage.
- One recent result bears on the choice of parameters. Ding, Gong, Jiang and Tang ([ePrint 2026/2083](https://eprint.iacr.org/2026/2083)) give a collision attack on LtHash16 that uses its power-of-two modulus. The abstract estimates about 2^81 hash queries and at most 2^101 operations over F_2, against a design claim of 200 bits, and states that the technique extends to a fixed target with the same bound. This author has read only the abstract. The figures from the body given below are as cited in Solana's update to SIMD-0215 ([#669](https://github.com/solana-foundation/solana-improvement-documents/pull/669)) and in Commonware's documentation change ([#5590](https://github.com/commonwarexyz/monorepo/pull/5590)).
- The attack produces two sets, both built by the attacker: the solution has coefficient +1 on the elements of one and -1 on the elements of the other. The two sets hold at least 550^8 (about 2^72.8) elements combined. Solana's update notes that two valid account states together hold fewer than 2^65 accounts, and keeps its parameters.
- The pruning-point import is a different case. The committed set is fixed, and a forger can add entries or leave out entries the set holds. A -1 can therefore fall only on an entry of the committed set, which is far smaller than 2^72. A forgery that only adds entries needs a solution with coefficients 0 and 1. That is the older one-bit method ([Chen, Liu and Zhandry](https://arxiv.org/abs/2108.11015), appendix A), which the description of Commonware's change gives as about 2^160 queries, from the paper's table. A small reconstruction of both methods by this author, not the paper's code, behaves the same way. For comparison, the estimate for duplicate-free MuHash once discrete log is easy is about 2^111 (note A).
- Kaspafacts, commenting on this outline, named two changes: a finalized hash that also commits to the number of entries, and a prime modulus, large enough that the expansion stays unbiased, at the cost of more storage and some computation. The paper recommends a large prime modulus for new designs (section 6.5, as cited by Commonware). A committed count rejects every forgery that only adds entries, because the count changes. Kaspafacts also notes that count enforcement, and the requirements the known algorithms place on the adversary's set, keep a node from validating a colliding set: every algorithm Kaspafacts is aware of adds queried or earlier elements to get closer to the target, combines, and repeats. As Kaspafacts reads it, with the count committed a forgery comes down to a second preimage on the expansion, and no known reduction in security remains. In this author's reconstruction, a count alone did not prevent collisions between two attacker-built sets, since solutions can be paired until the sizes match; that case does not arise in the import. A forged set that passes the import puts its entries into the importing node's UTXO set, so that node treats them as spendable; note A describes the limits.
- A draft KIP in [kaspanet/kips #50](https://github.com/kaspanet/kips/pull/50) (RandomBacon1597, open) proposes two additions to LtHash for Kaspa. The first binds a 64-bit count of entries into the commitment, `Hash(LtHashState || count)`. At import the node derives the count from its own database, so an entry repeated `q` times is caught whatever the modulus, and the draft requires this to hold without relying on the sanity check. The second changes the mapping from entries to vectors at epoch boundaries tied to pruning points and recomputes the state for the whole set, so that a collision computed in advance stops working when the epoch changes. The value that selects the mapping is to come from sources that no single miner controls.
- On element width, Commonware cites the paper's table: at N = 1024 the attack's budget stays below 2^128 through 20-bit elements and below 2^192 through 32-bit elements, and it grows only polynomially with the number of elements.
- Once discrete log is easy, the MuHash condition is one more linear equation, modulo `p-1`, on the same small unknowns as LtHash's equations. As this author reads it, the pair then rests on one kind of assumption, that short solutions of linear equations are hard to find, and not on two independent ones. Whether the published attack extends to the joint system has not been established here.
- A hash-only root (1.3) rests on the collision resistance of a hash alone, apart from any lag window. A flat hash costs a pass over the whole set per pruning point. An incremental tree moves that cost to every block.
- The two routes combine: MuHash plus LtHash per block, and a hash-only root per pruning point.
- The import check (0.1) applies to either route. LtHash adds vectors modulo a small `q` (2^16 in the common parameter set), so `q` copies of any entry add zero. While duplicates are accepted, the forgery of note A carries over with `q` times the entries: about 10^11 to 10^13, which is terabytes of data. The import path has no cap on the count. A count bound into the commitment, as in the draft KIP, rejects this as well, because repeated entries change the count the node derives.

## Open questions

- Should there be a freeze, and of which kind? See [The freeze is a choice](#the-freeze-is-a-choice).
- Should the freeze later widen to every ECC signature, and what would decide when?
- What should D be? BIP-361 runs about five years from its activation to the restriction of legacy spends.
- Can a seed-knowledge proof with conservative parameters fit in one transaction?
- Is "frozen, never burned" stable for a fair-launch coin?
- Is the challenge in 2.3 worth the phishing template it creates?
- Should a vault intent carry an expiry and a cancel path?
- How should a one-time vault behave across a chain split?
- How large should the honeypot bounty be, and where does it come from?
- Should a challenge also need the key's ECC signature, and should a successful challenge stop new lifts?
- How long is the maturation delay? A challenger must first produce a full proof.
- What does the fork that resolves a challenge or a spent honeypot do with the locked outputs?
- After D, what about new P2PK outputs that relay policy cannot reject, such as coinbase payouts and covenant payouts?
- Can proofs from several owners be combined into one lift, so that each lift does not take a block?
- If LtHash is used, with which element width and modulus, and does the commitment include the number of entries?

## Prior work

- Sattath and Wyborski, [Protecting Quantum Procrastinators with Signature Lifting](https://eprint.iacr.org/2023/362), read here in its [arXiv version](https://arxiv.org/abs/2303.06754): signature lifting, seed lifting and key lifting, the FawkesCoin protocols, and quantum canaries, which the paper credits to Justin Drake and expands on.
- [BIP-361](https://bips.dev/361/) (draft): a ban on sends to legacy addresses, then a restriction of legacy spends coupled to a rescue protocol. BIP-360 (Pay-to-Merkle-Root) removes the exposed key path and adds no PQ signature.
- Babbush et al., [Securing Elliptic Curve Cryptocurrencies against Quantum Vulnerabilities: Resource Estimates and Mitigations](https://arxiv.org/abs/2603.28846): resource estimates, and the policy options "do nothing", "burn" and "hourglass".
- Vitalik Buterin, [How to hard-fork to save most users' funds in a quantum emergency](https://ethresear.ch/t/how-to-hard-fork-to-save-most-users-funds-in-a-quantum-emergency/18901): a rollback, then recovery with a STARK proof of a seed.
- Kaspa R&D discussion: gaurav's phased outline in the chat and his phase I proposals ([first draft](https://github.com/bitcoinsSG/Kaspa-Post-Quantum-Improvement-Proposal/tree/phase-one), [phase I](https://github.com/bitcoinsSG/Kaspas-Phase-I-Towards-Quantum-Resiliency)); Ori Newman's idea of opt-in scripts keyed to an oracle or a prize challenge; the open pull requests [#37](https://github.com/kaspanet/kccs/pull/37) (Pay-to-Public-Key-Hash via P2SH, by Ori Newman with gaurav) and [#38](https://github.com/kaspanet/kccs/pull/38) (a hierarchy for HD wallets, by Ori Newman and Romain Billot) in kaspanet/kccs; KCC-2 (Authority Schemes, by Romain Billot and Michael Sutton) in the same repository; Michael Sutton's [kaspa-ots-chain](https://github.com/michaelsutton/kaspa-ots-chain) and his outline of next steps; Aglovale's [kaspa-pqv](https://github.com/aglov413/kaspa-pqv) and [LtHash branch](https://github.com/aglov413/rusty-kaspa/tree/dk-lthash-shadow/crypto/lthash); FreshAir08's suggestion to require both MuHash and LtHash; Kaspafacts' comments on this outline about LtHash parameters; the draft KIP in [kaspanet/kips #50](https://github.com/kaspanet/kips/pull/50) on a count-bound, epoch-bound LtHash.
- Shai Wyborski's [post on X](https://x.com/DesheShai/status/2041477269533712528) of 7 April 2026 on UTXO set commitments. This author has read it up to the first of its partial solutions (archival nodes); the remainder is known through secondary reports.
- Ding, Gong, Jiang and Tang, [Two-Bit Lifting for Ternary SIS: Polynomial-Time Collision Attacks on LtHash](https://eprint.iacr.org/2026/2083) (preprint).
- Solana, [SIMD-0215: clarify LtHash security considerations](https://github.com/solana-foundation/solana-improvement-documents/pull/669); Commonware, [Update LtHash security docs for the two-bit lifting collision attack](https://github.com/commonwarexyz/monorepo/pull/5590).
- Chen, Liu and Zhandry, [Quantum Algorithms for Variants of Average-Case Lattice Problems via Filtering](https://arxiv.org/abs/2108.11015), appendix A, for the one-bit method.

## License

The text of this outline is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). It may be quoted, translated and adapted with attribution to RossKU and a link to this repository. Material quoted from other people remains theirs.
