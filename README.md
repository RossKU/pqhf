# Kaspa post-quantum migration: an outline of the discussion

This document pulls together the Kaspa R&D discussion on post-quantum (PQ) migration and [prior work](#prior-work) into one outline, and adds a sketch of the part the author could not find worked out: what happens to coins that never move.

**Status: draft for discussion. Not a KIP.**

**Main line of the outline**

- **Stage 0, now, no fork:** node hardening, opt-in hash-based vaults, a census of exposed coins.
- **Stage 1, the first fork:** native hash-based signatures, QuHash in place of MuHash, STARK verification in covenants, and hybrid addresses. Nothing is disabled at activation.
- **A fixed freeze date D**, not chosen yet, after which outputs that show their public key can no longer be spent with an ECC signature. ECC behind a hash keeps working. [Freezing at all is a choice](#the-freeze-is-a-choice); freezing every ECC signature is a branch.
- **Stage 2, a later fork:** frozen coins are recovered with a proof of knowledge of the wallet seed.

The native signatures, QuHash and STARK verification come from the contributors' roadmap. The hybrid address, the freeze as worked out here and the recovery design are this outline's own.

## Where things stand

As of 22 December 2026. Dates are in 2026 unless given.

| Item | Who | State | Link |
| --- | --- | --- | --- |
| Hard fork | several contributors | targeted for the end of January 2027, subject to community discussion and adoption | [roadmap](https://someone235.medium.com/kaspas-roadmap-to-the-pqai-era-f8a2560c194e) |
| Testnet-14 | Ori Newman | own genesis, PQ opcodes active from the start; Ori Newman thinks a launch by the end of Thursday (24 December) can be aimed for | [`pq` branch](https://github.com/kaspanet/rusty-kaspa/tree/pq), [chat](https://t.me/kasparnd/17147) |
| Native SPHINCS+: `OpSphincs`, all twelve FIPS 205 sets by tag; `OpSigHash` | Ori Newman | merged into `pq` on 17 December; a more thorough review is [planned](https://t.me/kasparnd/17088) before `master` | [#1199](https://github.com/kaspanet/rusty-kaspa/pull/1199) |
| Price of `OpSphincs` by parameter set | Ori Newman | open | [#1202](https://github.com/kaspanet/rusty-kaspa/pull/1202) |
| Native WOTS+C: `OpWotsC` | Ori Newman | open | [#1201](https://github.com/kaspanet/rusty-kaspa/pull/1201) |
| QuHash in place of MuHash | Michael Sutton | paper, benchmarks and migration spec published; "can probably get quhash ready" by the testnet-14 date | [note D](analysis-notes.md#d-utxo-commitment-quhash), [chat](https://t.me/kasparnd/17149) |
| Hash and field opcodes for STARK verifiers | saefstroem | open, against `master`; Ori Newman [asks](https://github.com/kaspanet/rusty-kaspa/pull/1195#issuecomment-7849571815) for a rebase onto `pq` | [#1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) |
| Vector opcodes for Stwo in one transaction | the author | open, proposed on top of #1195 | [PR 5](https://github.com/saefstroem/rusty-kaspa/pull/5) |
| STARK verification as a covenant service | Michael Sutton | proof of concept, with experimental Argent features | [1.5](#stage-1--fork-1-pq-ready-with-a-backstop) |
| Account abstraction (KAA) | we_are_legion | experimental, not audited; [ported](https://t.me/kasparnd/17150) to the `pq` branch | [note C](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain) |
| Hashed-key addresses | Ori Newman, gaurav | open | [kccs #37](https://github.com/kaspanet/kccs/pull/37) |
| Groth16 and RISC Zero proofs (`OpZkPrecompile`) | Ori Newman | deprecated; the SDK was removed on 11 December | [#1196](https://github.com/kaspanet/rusty-kaspa/pull/1196) |
| Phase-out of Schnorr and ECDSA, recovery of coins that did not move | community | undecided | [the freeze](#the-freeze-is-a-choice) |

## Why this exists

The [roadmap](https://someone235.medium.com/kaspas-roadmap-to-the-pqai-era-f8a2560c194e) that Ori Newman [published](https://x.com/OriNewman/status/2132093865574137877) on 13 December aims to move Kaspa entirely to hash-based cryptography. It cites reports of 5 December by OpenAI and Anthropic of weaknesses found in widely used cryptography. They are not a break of Schnorr or ECDSA, but leave less confidence that either stays secure against classical attacks for decades. It prefers hashes to ML-DSA, because the structure that makes lattice schemes efficient can also help attacks.

Existing Schnorr and ECDSA addresses keep working after the January fork. The roadmap estimates 1 to 2 kB for an optimized WOTS+C transaction, against about 300 bytes for Schnorr, and 800 to 1,800 transactions per second. Earlier steps were Ori Newman's [short-term plan](https://t.me/kasparnd/16777), Michael Sutton's [three areas](https://x.com/michaelsuttonil/status/2129611924136694084) and saefstroem's [proposal](https://t.me/kasparnd/16794) for a minimal fork. Proofs changed first: the Ethereum Foundation [warned](https://blog.ethereum.org/2026/12/06/bn254-security-warning) on 6 December that BN254, the curve under Kaspa's Groth16 tag, should be treated as insecure even against classical attackers.

Open, or outside the roadmap:

- **Coins that never move.** A standard Kaspa address contains the public key itself, so its coins are exposed at rest. gaurav's [phased outline](https://t.me/kasparnd/3786) (June 2025) names their recovery as a third phase. The roadmap leaves whether, when and how to phase out ECC to community discussion, considers signature lifting for recovery, and does not describe a freeze. The author found no description of what one would look like in Kaspa; 1.4 and stage 2 sketch it. Exposed supply is not measured here (0.3).
- **The wallet side of one-time keys.** Restoring from a seed, finding one's own covenants, and never signing twice with one key ([note C](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain), [open questions](#open-questions)).
- **Hashed-key addresses for ordinary users.** FreshAir08 [sees](https://t.me/kasparnd/16666) P2PKH support as probably more urgent for the common actor than one-time vaults. The roadmap's route for hardware wallets that cannot sign hash-based schemes is close to it: KAA with Schnorr or ECDSA keys, each behind a hash until it is spent and rotated with every payment.
- **Applications** that store an owner's ECC key in clear or rely on Groth16 (0.4).

## Facts the outline depends on

Read from rusty-kaspa `master` with post-Toccata parameters. The code these rows rest on was compared up to commit `2607c46` of 16 December. Locations are file or function names.

| Fact | Where |
| --- | --- |
| Address version 0 is P2PK Schnorr, 1 is P2PK ECDSA, 8 is P2SH (blake2b-256). The key is visible at rest in versions 0 and 1. | `crypto/addresses` |
| Finality is 12 h and pruning is about 30 h. Automatic reorgs stop at finality, and pruned nodes drop older data. | `consensus/core/src/config/constants.rs` |
| Block limits: compute 500,000, transient 1,000,000, 4 mass units per byte. So a block, and a transaction, holds at most about 250 kB. | `consensus/core/src/config/params.rs` |
| `OpZkPrecompile` has two tags: Groth16 over BN254 and RISC Zero succinct STARK. The STARK tag was deprecated on 23 November after RISC Zero's advisory of 11 November, the whole opcode on 11 December. The opcode still runs. The STARK test seal is 222,668 bytes, close to a block. | `crypto/txscript/src/zk_precompiles`, [#1176](https://github.com/kaspanet/rusty-kaspa/pull/1176), [#1196](https://github.com/kaspanet/rusty-kaspa/pull/1196) |
| `OpCheckSig` pushes FALSE on an empty signature and on a well-formed invalid one. A malformed signature is an error. Only multisig enforces NullFail. | `crypto/txscript/src/opcodes`, `lib.rs` |
| Scripts can also check a signature over data (`OpCheckSigFromStack` and its ECDSA variant). | `crypto/txscript/src/opcodes` |
| A script public key with an unknown version is accepted without execution. | `crypto/txscript/src/lib.rs` |
| A signature script may only push data, and exactly one item must remain on the stack when the scripts finish. | `crypto/txscript/src/lib.rs` |
| The transaction id excludes signature scripts and the compute budget. The mempool rejects a second transaction with an id it already holds. | `consensus/core/src/hashing/tx.rs`, `mining/src/mempool` |
| The pruning-point UTXO import writes each chunk with a plain overwrite and adds every received entry to the MuHash accumulator. The only check on the set as a whole is the final hash against the header; nothing rejects duplicates or checks order. Later, kaspad rehashes the stored set each time the pruning point moves and exits on a mismatch. That sanity check is currently always on. | `append_imported_pruning_point_utxos`, `sync_pruning_point_utxoset`, `assert_utxo_commitment`, `kaspad/src/args.rs` |
| Honest peers send that set in database key order. | `consensus/src/model/stores/utxo_set.rs` |
| Wallet derivation is not uniform: BIP32 `m/44'/111111'/a'/c/i`, a legacy scheme under `m/44'/972`, xprv and raw-key imports without a seed, P2SH multisig. | `wallet/keys`, `wallet/core` |

## The outline

Terms used below:

- **Hashed-key address**: commits to an ECC key by hash, so the key stays hidden until the first spend. kccs #37 builds one with P2SH.
- **Hybrid address**: commits to an ECC key and a PQ key. Either can spend (1.1).
- **D** and **the freeze**: the date from which an output whose own script checks an ECC signature, in practice a P2PK output, can no longer be spent with that signature (1.4). **The wider freeze** is a branch in which every ECC signature stops.
- **Lift**: recovery of a frozen output with a proof of knowledge of the wallet seed (stage 2).

### Stage 0 — now, no fork

- **0.1 Node hardening.** When importing the pruning-point UTXO set, reject any entry whose outpoint is not strictly greater than the previous one, across the whole stream and not only inside a chunk.
  - The order is that of the stored database keys: the 32 transaction-id bytes, then the index as four little-endian bytes. Honest peers already send in it, so this is a peer-to-peer rule and needs no fork. Comparing the index as a number differs from index 256 on and would reject honest peers.
  - Each entry then counts once, which removes the duplicate-based forgery of [note A](analysis-notes.md#a-muhash-once-discrete-log-is-easy). An order-free variant compares the number of entries received with the number of keys stored.
  - Related: TheTrunk's [issue 1100](https://github.com/kaspanet/rusty-kaspa/issues/1100) reports no bypass, and proposes a test with a tampered snapshot and a ban for peers whose snapshot fails the check.
- **0.2 An opt-in PQ vault convention.** Hash-based signatures verified in script, with wallet reference implementations and a KCC. The roadmap names a WOTS+C variant on today's covenant rules, with KAA ([note C](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain)), as the way to move before the fork.
  - Michael Sutton's [kaspa-ots-chain](https://github.com/michaelsutton/kaspa-ots-chain) (KOC) is a one-time-signature vault: a 2,080-byte signature, 9,530 bytes per payment, 26 payments per block, measured offline in the rusty-kaspa VM. It describes itself as a research prototype, not for real funds, that still needs independent audit. Max143672 [rewrote](https://t.me/kasparnd/16905) its vault in raw opcodes.
  - Aglovale's [kaspa-pqv](https://github.com/aglov413/kaspa-pqv) has spent many-time schemes on testnet-10 and is not audited. SLH-DSA-128s takes 97,473 bytes per spend. SLH-DSA-128-24, from the SP 800-230 draft, takes 25,926 bytes and about 23 s to sign on a desktop CPU without SHA extensions, most of it building a tree that a wallet can keep (about 130 MB).
  - A one-time key signs one message only ([note C](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain)), and the covenant cannot see a second signature made off-chain. gaurav's [preference](https://t.me/kasparnd/16612) is stateless signatures, with address reuse accommodated. In script a one-time vault is roughly three to ten times smaller.
  - This outline builds on two ideas from KOC. The signature covers a payment intent tied to the vault's covenant id and current guard, not to an outpoint, so it survives outpoint changes, and the guard rotates with every payment, which prevents replay; a many-time key would need a counter. And ordinary wallets pay a stable deposit address, swept into the vault later. Under the freeze in 1.4 the sweep's fee would come from a hashed-key address; under the wider freeze, from a PQ-authorized input or a capped part of the deposit. Michael Sutton [names](https://x.com/michaelsuttonil/status/2128804705539154309) this stable identity over rotating one-time keys the biggest win of native covenants.
- **0.3 Census and policy.** Measure supply by exposure class and dormancy. List which wallets derive keys from a seed and which do not. If a freeze is chosen, publish its policy as a KIP so that the notice period starts.
- **0.4 Applications.** In this outline, covenant apps and token standards accept covenant-id or PQ owners, and publish what happens to each position once ECC signatures can be forged. Covenants that rely on ECC-signed oracle data plan their move to PQ attestations (1.2). Rollups and bridges whose zkVM guests verify ECC or Groth16 internally set their own upgrade deadline, because L1 cannot see inside a guest.

### Stage 1 — fork 1, "PQ-ready with a backstop"

Nothing is disabled at activation. The January fork covers 1.2, 1.3 and 1.5; items 1.1, 1.4 and 1.6 are this outline's own.

- **1.1 Hybrid address.** A hash commitment to both an ECC key and a hash-based PQ key; either can open it, and the owner chooses the path at each spend. Which hash-based scheme sits in the PQ entry is left open (1.2).
  - Why this shape: a hashed-key address is as light, but its coins have to be moved once ECC becomes unsafe, and that move reveals the key. A PQ-only vault needs no second move, but pays the PQ size from the first spend. This tries to combine the light spend of the first with the single move of the second.
  - Related shapes: gaurav's second phase, an address type in the style of BIP-360 with the scheme left to the owner; Ori Newman's [idea](https://t.me/kasparnd/3793) of scripts in which an oracle tells when the quantum era has started; and the Bitcoin design in [note E](analysis-notes.md#e-signature-candidates-raised-in-the-rd-chat), where a later soft fork may disable the ECC path.
  - The ECC path costs what it costs today, for as long as the owner trusts ECC. The PQ path is valid from activation. The freeze in 1.4 does not touch a hybrid address; under the wider freeze only the PQ path would remain.
  - A hybrid address is never lifted (stage 2). Once ECC is unsafe the PQ key is its only safe way out, so the owner must keep it.
  - The ECC key stays hidden until the first ECC-path spend. Hybrid ECC keys use their own derivation purpose, following the kccs drafts #37 and #38, so that the extended public key of a P2PK wallet does not reveal them.
  - The PQ key may be shared per account, so one PQ signature can authorize all inputs of that key. This is allowed only under `SIGHASH_ALL` and only for stateless schemes. The signature commits to each covered input's outpoint, amount and script.
  - The PQ key and a salt key are derived from the wallet seed by a fixed path, so a restore from the mnemonic rebuilds every address. A per-address salt from the salt key keeps addresses unlinkable until the first PQ-path spend reveals the shared key.
  - Against a swapped PQ key or salt: the signer checks every input it signs and every output it pays to itself against its own PQ entry, ECC path included. Funded addresses that have never been spent are audited offline at intervals. A watch-only export carries the xpub, the PQ key and the salt key, with a fingerprint shown on the device. Custodians run periodic test spends through the PQ path.
  - Wallets must not show the new address type before activation, because unknown script versions are spendable by anyone.
- **1.2 Native hash-based signature verification.** Prices and formats are those of the pull requests in [the table above](#where-things-stand).
  - **`OpSphincs`** (`OpSphincsPlus` in the pull request's title) takes a signature, a 32-byte message hash, a public key and a tag for one of the twelve FIPS 205 sets, SHA2 and SHAKE. On the `pq` branch every set costs 200,000 script units. #1202 keeps that for SHA2-128s and scales the others by measured verification time, for example 492,072 for SHA2-256s and 746,002 for SHAKE-128s. Ori Newman [suggests](https://x.com/OriNewman/status/2132724358670110919) SHA2-128s as the default in Silverscript. Tags, sizes and prices of all twelve, when a higher category matters, and what holders can do if a set is broken: [parameter sets](native-slh-dsa-parameter-sets.md).
  - **`OpSigHash`** pushes the input's signature digest. `OpSphincs` takes its message hash from the stack, so it can also check a signature over data, and oracles can migrate. In this outline data is hashed under its own tag, so that a transaction digest can never be presented as data.
  - **`OpWotsC`** checks a one-time signature of 1,728 bytes (52 chains of 32 positions, over BLAKE3) for 112,000 script units. Ori Newman [chose](https://t.me/kasparnd/17098) the parameters to balance compute and transient mass. Michael Sutton [raises](https://t.me/kasparnd/17102) 42 chains of 64 for spends whose covenant adds bytes but little compute, and [would like](https://t.me/kasparnd/17031) one WOTS+C primitive used inside SPHINCS+ too.
  - **Outside FIPS 205.** Parameters as in SHRINCS give 5.7 kB instead of 7.8 kB, for a limit of 2^40 signatures per key instead of 2^64; Ori Newman [raised](https://t.me/kasparnd/17022) them and is [not sure](https://x.com/OriNewman/status/2132495161615650944) they are worth it. IzioDev [favors](https://t.me/kasparnd/17108) a BLAKE2b variant for hardware wallets; Ori Newman [notes](https://t.me/kasparnd/17109) that it can be added but is not part of the standard. This outline asks for standard sets, so that custodians' HSMs can sign. Other candidates are in [note E](analysis-notes.md#e-signature-candidates-raised-in-the-rd-chat).
- **1.3 QuHash in place of MuHash** as the per-block UTXO commitment ([note D](analysis-notes.md#d-utxo-commitment-quhash)). Michael Sutton's [migration spec](https://github.com/michaelsutton/quhash-bench/blob/master/quhash-migration.md) moves over gradually: each block takes a batch of UTXOs into QuHash while its header commits to both, and QuHash replaces MuHash when the scan ends.
  - A new commitment protects only from the block where it takes over. Shai Wyborski's post notes that an attacker would split from an earlier block that still relies on MuHash, and sketches a rule that, after a period, reorgs below the first protected block are invalid ([note A](analysis-notes.md#a-muhash-once-discrete-log-is-easy), [open questions](#open-questions)).
  - Optional, this outline's own: a hash-only root of the pruning-point UTXO set in a new header field, for example for membership proofs, which QuHash does not give. A node would not serve an imported set until it has checked that root. The simplest form hashes the set once per pruning point and is checked with a fixed lag; a snapshot taken during the roughly 30 h before a block becomes the pruning point, or an incremental Merkle tree per block, would avoid the lag.
- **1.4 A fixed freeze date D for outputs that show their key, hard-coded in fork 1.** It does not wait for stage 2. This is one of several options: see [The freeze is a choice](#the-freeze-is-a-choice).
  - From D, a valid ECC signature is a script error when the script public key itself checks it. That freezes P2PK outputs (address versions 0 and 1) and any other bare script that checks an ECC signature, whether or not it shows the key. An empty or invalid signature behaves as today. The one exception is a lifted input of the lift transaction (2.2).
  - ECC signatures checked by a script that the output commits to only by hash stay valid, for transactions and for data: P2SH scripts, which include hashed-key addresses, and the ECC entry of a hybrid address. This leaves in place the Schnorr path behind hashed keys that Michael Sutton's outline keeps for small holdings and fee funds.
  - The Groth16 tag is a separate decision, not tied to D.
  - D is the latest date. Moving it earlier is an ordinary fork with notice, and changes one constant.
- **1.5 STARK verification** in covenants, a prerequisite for stage 2 and for ZK apps that leave Groth16. #1195 puts hash and field opcodes in consensus and leaves verifiers to covenants, so that a broken verifier can be replaced without another hard fork ([summary](https://t.me/kasparnd/16981)).
  - Michael Sutton's [proof of concept](https://github.com/michaelsutton/kaspa-stwo-covenant-poc) splits a Stwo proof larger than three blocks over parallel transactions (local ledger, not a live node), and turns this into a [service](https://t.me/kasparnd/17125) that an application calls by covenant id, with a verifier that can be upgraded behind it and an upgrade policy that callers trust. It uses dynamic dispatch and other [experimental Argent features](https://t.me/kasparnd/17182) ([guide](https://gistpreview.github.io/?2217417836750b297431a765492368f3), [forum](https://kas-smiths.org/t/inter-covenant-communication-with-dynamic-dispatch/171), [branch](https://github.com/michaelsutton/kaspa-stwo-covenant-poc/tree/experiments/zk-dispatch)).
  - The author proposes vector opcodes on top of #1195. With `OpFieldDot`, `OpGather` and `OpFieldBitProduct` alone, verifying a Stwo proof and issuing the receipt [fits one transaction](stwo-verify-and-receipt.md) at 96 conjectured bits, and at 96.3 proven bits with faster 31-bit arithmetic, without native inversion. Details: [up to 128.1 proven bits](stwo-one-transaction.md), [the opcode border line](stwo-opcode-tradeoffs.md), [five proof systems](opcode-generality-benchmark.md) and [what they need besides](opcode-additions.md).
  - Open: which opcodes belong in consensus (Michael Sutton [asks](https://t.me/kasparnd/17133) for views and [suggests](https://t.me/kasparnd/17134) benchmarks on other proof systems, [finds](https://t.me/kasparnd/16921) a loop in the script engine hard to accept, and [asks](https://t.me/kasparnd/17006) whether native inversion can go); whether field arithmetic comes from a library (Ori Newman names [fiat-crypto](https://t.me/kasparnd/17146), [crypto-bigint](https://t.me/kasparnd/17165) and [FLINT](https://t.me/kasparnd/17191)) or is written anew (saefstroem [finds](https://t.me/kasparnd/17160) that fiat-crypto does not allow custom fields, and [suggests](https://t.me/kasparnd/17196) FLINT as a test oracle), [compared here](field-arithmetic-options.md); and big-integer support, which saefstroem [would keep](https://t.me/kasparnd/17074) while a BN254 proof of concept [costs](https://t.me/kasparnd/17069) about 43 times the Groth16 tag's price.
- **1.6 Defaults.** In this outline, wallets, exchanges and pools default to hybrid addresses.
  - After the Ledger incident of December, hashdag [proposes](https://x.com/hashdag/status/2132552172608872651) smart vaults with non-bypassable spending constraints (spend limits, whitelists, social recovery) as the default, and [asks](https://x.com/hashdag/status/2132741557703036988) whether the vault address or covenant type should be agreed before users migrate. Ori Newman [will make](https://x.com/OriNewman/status/2132723770443911231) secure long-term storage a personal top priority after the January fork.
  - Relay policy discourages new plain P2PK outputs in the last year before D and rejects them from D, because such an output is frozen at birth. This is best effort, not consensus, because covenants hard-code P2PK payouts.

### The freeze is a choice

Whether to freeze, and how, is the main policy decision in this document. The roadmap leaves it open, and the worked-out measures the author found in the Kaspa discussion are voluntary.

- **Ori Newman's** [view](https://x.com/OriNewman/status/2132143622233399605) is closest to the wider freeze below: freeze the four ECC signature opcodes (`OpCheckSig`, `OpCheckSigECDSA` and their `FromStack` variants) ahead of time and recover in the spirit of signature lifting; other covenant rules are unaffected. Regular spends from old addresses [might be disabled](https://x.com/OriNewman/status/2132104414542303698) in the future, announced well ahead of a due date.
- **Michael Sutton** [expects](https://x.com/michaelsuttonil/status/2132115543700164829) most holders to upgrade proactively, which would make the question easier as the DAGKnight hard fork approaches, and wants a better understanding of the lift's coverage and cost.
- **This outline** works out a fixed date that freezes, in practice, only outputs that show their key, with later recovery. It leaves the Schnorr path behind hashed keys in place and covers the coins at standard addresses that never move. It does not cover positions that store an owner's key in clear, such as the `p2pk-schnorr/v1` authority of KCC-2, which also defines hashed-key, script-hash and covenant-id authorities; these are left to the applications (0.4).

| Option | What it keeps | What it gives up |
| --- | --- | --- |
| No freeze. Those who move use hashed-key addresses or vaults. | Property rights, and no confiscation precedent. No lift verifier to trust. Nothing is lost unless a quantum computer appears. | Coins left at exposed addresses go to whoever has a quantum computer first. |
| Per-owner opt-in: scripts with a trigger of the owner's choice, such as an oracle or a prize challenge. | Fully voluntary. Different approaches can compete. | Coins whose owners did not opt in stay exposed. |
| Rate-limit spends from exposed outputs ("Hourglass"). | No freeze. Taken coins reach the market slowly. | It slows theft and does not stop it. Honest owners are rate-limited too. |
| An emergency fork once theft is visible. | No action until there is evidence. | It stops only later thefts. A rollback, which the [Ethereum proposal](https://ethresear.ch/t/how-to-hard-fork-to-save-most-users-funds-in-a-quantum-emergency/18901) assumes, would need a coordinated fork within hours: automatic reorgs stop at 12 h and pruned nodes drop data after about 30 h. |
| A freeze triggered by a quantum canary, with no date. | The freeze happens only once a quantum computer has been shown. | A sole attacker can decline to claim the canary, and whoever claims it chooses the time. Sattath and Wyborski answer with a bounty on a puzzle weaker than a real key and competition between quantum-capable parties, which rests on incentives. In their design the claim starts a countdown of about two months, after which pre-quantum outputs can be spent only through commit-and-reveal, so restriction and recovery start together. |
| Burn at a fixed date, with no recovery. | Simple. No lift verifier. | Every coin that did not move is destroyed. |
| **A fixed date for outputs that show their key, with later recovery** (this document, 1.4). | A known date. Seed-derived coins that did not move become recoverable if fork 2 ships. ECC behind a hashed key keeps working, so spends stay light and nothing changes for owners who moved. | Everyone who did not move is frozen until fork 2 ships, and those who cannot use the lift for good, whether or not a quantum computer ever appears. The lift verifier becomes a single barrier. Pressure to unfreeze and a chain split are possible. Theft before D is not stopped, and three exposures remain after D ([Residual risks](#residual-risks)). Sattath and Wyborski note that an agreed date could be a source of great contention and might come too early, with unnecessary loss of coins, or too late; they propose a canary, though their spending methods do not depend on it. |
| A fixed date for every ECC signature, with later recovery (the wider branch). | As above, and it closes those three exposures. | As above, except the three exposures. The light ECC path ends for everyone, so every spend pays the PQ size whether or not a quantum computer exists. Owners of hashed-key addresses must move again before that date. P2SH multisig and covenant signature branches stop, with no lift. |

BIP-361 is a fixed-date design of the wider kind: a ban on sends to legacy addresses about three years after its activation, then, two years later, a restriction of every ECDSA and Schnorr spend, hashed addresses included, coupled to a rescue protocol. This document uses relay policy in place of the first step (1.6). A freeze can also be limited by the age of outputs.

The wider branch in detail: from its date, a valid ECC signature is a script error in every script, for transactions and for data, again except on a lifted input. It can share the date D or have a later one. A hybrid address then keeps only its PQ path, and the lift scope (2.1) would also have to take P2SH-wrapped single keys.

What changes with the choice:

- With no freeze, or with the freeze in 1.4, a hybrid address protects like any hashed-key address: until its ECC key is first revealed. Its owner can still leave through the PQ path without ever revealing that key. An ECC-path spend is exposed while it waits for confirmation, which is short at 10 blocks per second except under congestion, and funds received again at a revealed address are exposed. Under the wider freeze none of this applies.
- Every option that freezes and recovers uses the lift here. Without a freeze it has nothing to recover. Sattath and Wyborski also describe a recovery with no lifted signature, restrictive FawkesCoin: the owner commits, waits, then reveals a parent extended secret key, and pays the fee from a post-quantum output.
- The freeze notice in 0.3, 1.4, 1.6 and all of stage 2 depend on the choice. The rest of the outline stays whichever option is chosen.

### Stage 2 — fork 2, "lift", whenever it is ready

A lift recovers frozen funds by proving knowledge of the wallet seed. A quantum attacker can compute a private key from a visible public key, but not the seed behind it, so the proof works for keys that were derived from a seed.

The idea is seed lifting, a variant of signature lifting (Sattath and Wyborski), the technique the roadmap considers. The paper's seed-lifted signature is built from Picnic and exposes the wallet's master secret key, and the paper does not recommend posting lifted signatures on chain directly, because of their size. Its own protocol, Lifted FawkesCoin, is commit, wait and reveal, and the lifted signature reaches the chain only if the spender fails to reveal in time. The lift below is a different construction and is this author's own: a zero-knowledge STARK proof in every lift, with no commit and reveal.

Similar recoveries elsewhere: the Ethereum quantum-emergency proposal uses a STARK proof of the seed, and BIP-361 sketches a proof of a parent extended private key. Sui holds a proof of the Ed25519 seed in reserve, as a kill switch and not a launch feature, and Anza has prototyped the same idea for Solana at about 400 kB per proof. Zcash's ZIP 2005 prepares a related recovery ([note E](analysis-notes.md#e-signature-candidates-raised-in-the-rd-chat)).

- **2.1 Scope.** Frozen P2PK outputs only (address versions 0 and 1), one seed per transaction. A lift has no other inputs (no hybrid address, covenant, custom script or multisig), so its fee comes out of the lifted value.
- **2.2 Witness.** A lift is its own transaction type with a witness field, because a proof pushed into a P2PK signature script would fail the one-item stack rule. The STARK proof shows knowledge of a seed `S` such that the master HMAC of `S` followed by a whitelisted derivation template yields every key the transaction uses.
  - It is bound to the transaction id, the network id and the compute budget, and the witness has one canonical encoding.
  - The ordinary ECC signatures are still required on the lifted inputs, so that a verifier bug alone cannot lift coins without their key. This is the only exception to 1.4.
  - Outputs must be hybrid addresses, ideally of a wallet with a new seed, so that lifted coins have a PQ path.
  - The proof also outputs a tag `H(domain, S, key)`.
  - The proof is made with one reproducible offline tool. There are no hosted provers.
- **2.3 Maturation and challenge.** Lifted outputs mature after a delay, like coinbase outputs, and record the tag and a commitment to their source keys.
  - A challenge transaction with a valid seed proof for the same key and a different tag spends them into a locked state until a fork resolves the fault. It may take a capped fee from them, because the challenger may hold nothing else that is spendable.
  - With a sound verifier nobody can find a second seed for a key, so a challenge succeeds only against a forged lift. An owner whose key has no seed cannot challenge.
- **2.4 Verifier honeypot.** Consensus creates, at activation, an output locked to a key that has no seed. Only a proof can spend it, with no ECC signature, in a transaction with no other input. If it is spent, new lifts stop and lifted outputs that have not matured are locked, until a fork repairs the verifier. The finder keeps the bounty. It shows a broken verifier only if someone chooses to spend it, and a thief has no reason to.
- **2.5 Mempool.** The transaction id excludes the witness and the compute budget, and the mempool keeps the first transaction it sees for an id, so a copy of a lift with an inflated compute budget could hold that slot at a worse fee rate. This is why the proof is bound to the compute budget. The risk is inferred from the code and not tested.

### Stage 3 — what is left

Funds frozen by 1.4 that were neither moved before D nor liftable stay frozen: card-generated keys, raw or xprv imports, threshold-ECDSA custody, bare scripts, and keys whose seed is lost. They are not burned and not salvageable, and there is no identity-based unfreeze. In Sattath and Wyborski's terms an output that nobody can spend is burnt, which is what these are unless a later fork decides otherwise. The paper describes a route for keys with no seed that this outline does not take, unrestrictive FawkesCoin: the spender leaves a deposit as valuable as the output, and during a challenge period, for which the paper proposes one year, a holder of the seed can post a fraud proof. The paper notes that an output known to have no seed would then be taken by a quantum adversary.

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
| A freeze that waits for recovery, or a gate that waits for readiness, may never come. An early trigger, such as a canary, can be timed by an attacker. | D is a constant and does not wait for the lift. The cost is that funds can sit frozen until fork 2 ships. |
| Ending every ECC signature would remove the light Schnorr path. | 1.4 covers, in practice, only outputs that show their key. |
| An ECC spend from a hashed key shows the key while it waits, and a node that receives it first can hold it back. | A hybrid address has a PQ path (1.1). For hashed-key addresses it is a residual risk. |
| Some scripts pass a well-formed invalid signature on purpose. | Only a valid ECC signature becomes an error (1.4). |
| ECC signatures over data (oracle attestations) become forgeable, and stopping them needs a replacement first. | 1.2 and 0.4. The freeze in 1.4 leaves ECC data checks valid; the wider freeze would end them. |
| A signature over data could be presented as a transaction signature. | Data is hashed under its own tag (1.2). |
| A lift needs valid ECC signatures after D, and a proof cannot ride in a signature script. | A transaction type with a witness field (2.2). |
| A lift on custom scripts or covenants would turn a freeze into a transfer to the counterparty. A liftable hybrid address would expose users who migrated correctly to a verifier bug. | Only frozen P2PK outputs can be lifted (2.1). |
| A rule where a second lift freezes the first would hit honest users and enable extortion with a leaked seed. | A seed-derived tag; only an explicit challenge with a different tag locks an output (2.3). |
| A honeypot output that exists before activation could be spent with a plain signature. | Created at activation (2.4). |
| A lift needs the seed on a computer. | One reproducible offline tool, no hosted provers (2.2). |
| Whoever derives hybrid addresses can swap the PQ entry unnoticed. | The checks in 1.1. |
| A second signature under a one-time key lowers the forging cost sharply. An intent that names no changing state can be replayed by the payee. | [Note C](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain); KOC's rotating guard, or a counter for a many-time key (0.2). |
| A new plain P2PK output after D is frozen at birth. | Relay policy rejects such outputs from D (1.6). |

## Residual risks

- **A stealth quantum attacker.** Before D, exposed P2PK funds can be stolen. Before and after D, so can funds behind a script hash whose ECC keys are already public: hashed-key and hybrid funds after an earlier spend from the same address or a shared xpub, a multisig address that has been spent from, and covenant positions that store an owner's key in clear. Covenants that trust ECC-signed oracle data can be drained even if their owners migrated. Early migration, non-reuse and the PQ path help.
- **ECC spends after D.** The freeze in 1.4 leaves ECC signatures behind hashed keys valid. Such a spend shows its key while it waits for confirmation, and a node that receives it first can hold it back to gain time. A hybrid owner can use the PQ path instead. An owner of a hashed-key address has no such path in this outline. The paper's answers for this case are commit and reveal, or key lifting, a lifted signature for a key committed by hash. The wider freeze would close this exposure.
- **The lift verifier is a single barrier.** If it breaks, frozen funds can be taken when the owner is absent or the key has no seed, and lifts in progress can be locked. With a verifier bug an attacker can also copy a published tag. A proof with conservative parameters may not fit the 250 kB limit.
- **Non-liftable holders are frozen.** Pressure to unfreeze and a chain split are possible. A split also replays signed vault intents on both sides, because both sides share the same live vault state. For a one-time key, signing a different intent on each side is a second signature.
- **Covenants.** A covenant script that sits behind a script hash is not touched by the freeze in 1.4: its signature branches keep running and can be forged once the script's keys are public, and ECC-signed oracle data stays accepted and becomes forgeable unless the oracle has moved to PQ attestations. Branches that verify Groth16 rest on a deprecated tag over a curve treated as insecure. A covenant that hard-codes a P2PK payout creates a frozen output after D. Under the wider freeze, signature and oracle-fed branches would stop while permissionless branches keep running, and multi-party scripts with timeouts would change who wins. Exits pre-signed with ECC would also stop, and the other party could refuse to sign again. Each party needs a PQ path to the same transaction that it can complete alone, as [this note](https://github.com/anthropics/crypto-notes/blob/main/notes/000011-bitcoin-upgrade/02-disabling.md) describes for Bitcoin. ECC inside zkVM guests is invisible to L1.
- **Address derivation servers.** A watch-only server that derives hybrid addresses can swap the PQ entry. The checks in 1.1 notice it when the signer next spends from that address or audits it, not before.
- **MuHash until QuHash.** Until QuHash has taken over (1.3) the commitment rests on MuHash; with 0.1 in place, on an unproven knapsack assumption ([note A](analysis-notes.md#a-muhash-once-discrete-log-is-easy)).
- **Throughput.** At the smallest FIPS 205 signature (7,856 bytes) about 30 spends fit a block, 300 per second; one-time signatures are lighter ([note E](analysis-notes.md#e-signature-candidates-raised-in-the-rd-chat)). A lift takes most of a block and pays its fee from the lifted value, so small balances may not be worth lifting. Next to a proof of the RISC Zero test seal's size, as a stand-in, the byte limit leaves room for roughly 150 to 230 inputs. At today's compute prices (1 per byte, 250,000 for the STARK tag, 1,000 per signature check) only about 20 fit, unless fork 2 prices a lift differently. A large holder needs several lifts either way.
- **Hardware wallets.** The roadmap expects some devices to support SPHINCS+ or WOTS+C directly. Others would use KAA with rotated Schnorr or ECDSA keys behind a hash, which leaves an attacker typically a few seconds before confirmation. Hybrid addresses would need PQ key generation on the device. By a rough count, the part of an SLH-DSA-128-24 signature repeated every time takes an hour or more on a hardware wallet, even with the tree kept on a host. Devices that cannot be updated would need to move their funds off P2PK addresses before D.

## Analysis notes

The author's estimates behind the outline are in [analysis-notes.md](analysis-notes.md):

- [A. MuHash once discrete log is easy](analysis-notes.md#a-muhash-once-discrete-log-is-easy)
- [B. Lift soundness](analysis-notes.md#b-lift-soundness)
- [C. One-time signatures in a UTXO chain](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain)
- [D. UTXO commitment: QuHash](analysis-notes.md#d-utxo-commitment-quhash)
- [E. Signature candidates raised in the R&D chat](analysis-notes.md#e-signature-candidates-raised-in-the-rd-chat)

## Open questions

- Should there be a freeze, and of which kind? See [The freeze is a choice](#the-freeze-is-a-choice).
- Should the freeze later widen to every ECC signature, and what would decide when?
- What should D be?
- Which smart vault address or covenant type should be standard before users migrate after the January fork, so that they move once (1.6)?
- Is "frozen, never burned" stable for a fair-launch coin?
- Is the challenge in 2.3 worth the phishing template it creates?
- Should a vault intent carry an expiry and a cancel path?
- How should a one-time vault behave across a chain split, and when a signed transaction never confirms ([note C](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain))?
- Can a one-time vault be restored from a seed phrase alone, or must the wallet remember more? coderofstuff [asks](https://x.com/coderofstuff_/status/2128863897193246946) this. KOC's signer keeps a file with a random master secret and a record of what each key has signed, and warns that restoring an older copy can reuse a key; Shorless offers a BIP-39 recovery phrase or a seedless mode.
- Can a wallet find the covenants that belong to its seed by reading the UTXO set or calling a node API? coderofstuff asks this in the same post. Since [version 2.3.0](https://github.com/kaspanet/rusty-kaspa/releases/tag/v2.3.0) a node can optionally index UTXOs by covenant id (`getUtxosByCovenantIds`); how a wallet gets from its seed to those ids is part of the KAA discussion ([note C](analysis-notes.md#c-one-time-signatures-in-a-utxo-chain)). KOC leaves discovery to the integrating wallet.
- How large should the honeypot bounty be, and where does it come from?
- Should a challenge also need the key's ECC signature, and should a successful challenge stop new lifts?
- How long is the maturation delay? A challenger must first produce a full proof.
- What does the fork that resolves a challenge or a spent honeypot do with the locked outputs?
- After D, what about new P2PK outputs that relay policy cannot reject, such as coinbase payouts and covenant payouts?
- Can proofs from several owners be combined into one lift, so that each lift does not take a block?
- Should reorgs below the first block with a post-quantum commitment become invalid after a period, as Shai Wyborski's post sketches?

## Prior work

- Sattath and Wyborski, [Protecting Quantum Procrastinators with Signature Lifting](https://eprint.iacr.org/2023/362), read here in its [arXiv version](https://arxiv.org/abs/2303.06754): signature lifting, seed lifting and key lifting, the FawkesCoin protocols, and quantum canaries, which the paper credits to Justin Drake and expands on.
- [BIP-361](https://bips.dev/361/) (draft): a ban on sends to legacy addresses, then a restriction of legacy spends coupled to a rescue protocol. BIP-360 (Pay-to-Merkle-Root) removes the exposed key path and adds no PQ signature.
- Babbush et al., [Securing Elliptic Curve Cryptocurrencies against Quantum Vulnerabilities: Resource Estimates and Mitigations](https://arxiv.org/abs/2603.28846): resource estimates, and the policy options "do nothing", "burn" and "hourglass".
- Vitalik Buterin, [How to hard-fork to save most users' funds in a quantum emergency](https://ethresear.ch/t/how-to-hard-fork-to-save-most-users-funds-in-a-quantum-emergency/18901): a rollback, then recovery with a STARK proof of a seed.
- Kaspa R&D discussion, in the public Telegram group Kaspa Core R&D, read to 21 December; the links are at the points where it is used. Also:
  - gaurav's phase I proposals: [first draft](https://github.com/bitcoinsSG/Kaspa-Post-Quantum-Improvement-Proposal/tree/phase-one), [phase I](https://github.com/bitcoinsSG/Kaspas-Phase-I-Towards-Quantum-Resiliency).
  - kaspanet/kccs: [#37](https://github.com/kaspanet/kccs/pull/37) (Pay-to-Public-Key-Hash via P2SH, by Ori Newman with gaurav), [#38](https://github.com/kaspanet/kccs/pull/38) (a hierarchy for HD wallets, by Ori Newman and Romain Billot), and KCC-2 (Authority Schemes, by Romain Billot and Michael Sutton).
  - Michael Sutton's [outline of next steps](https://x.com/michaelsuttonil/status/2128482976803512686) of 3 December and posts on [BN254 and the zk opcodes](https://x.com/michaelsuttonil/status/2129608388724048226) and [QuHash](https://x.com/michaelsuttonil/status/2129573066078605752); the QuHash [announcement](https://x.com/OriNewman/status/2131366223472439509).
  - KaspaKii's [kaspa-pq-wallet](https://github.com/KaspaKii/kaspa-pq-wallet) and [post](https://x.com/KaspaKii/status/2129196678703956134) of 5 December (a zkVM route, not sound today).
  - The draft KIP in [kaspanet/kips #50](https://github.com/kaspanet/kips/pull/50) on a count-bound, epoch-bound LtHash.
- Ding, Gong, Jiang and Tang, [Two-Bit Lifting for Ternary SIS: Polynomial-Time Collision Attacks on LtHash](https://eprint.iacr.org/2026/2083) (preprint).
- RISC Zero's advisory [GHSA-g6qg-9j8p-7j87](https://github.com/risc0/risc0/security/advisories/GHSA-g6qg-9j8p-7j87).
- Pages of other chains are linked in [note E](analysis-notes.md#e-signature-candidates-raised-in-the-rd-chat).

## License

The text of this outline is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). It may be quoted, translated and adapted with attribution to RossKU and a link to this repository. Material quoted from other people remains theirs.
