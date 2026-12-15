# Native SLH-DSA in Kaspa: one opcode, a few parameter sets

**Status: a suggestion for discussion.** It builds on Ori Newman's [roadmap](https://someone235.medium.com/kaspas-roadmap-to-the-pqai-era-f8a2560c194e) of 13 December 2026 and his [reply](https://x.com/OriNewman/status/2132495161615650944) of 14 December: the native opcode currently implements SLH-DSA-SHA2-128s, the smallest signature among the standard parameter sets.

The idea is not new. On 13 December, in the [Kaspa R&D Telegram group](https://t.me/kasparnd), Maxim (biryukovmaxim) asked "What about allowing choose the set of params on script side?" and Ori replied "Yeah, I also had that in mind". The opcode in [rusty-kaspa#1199](https://github.com/kaspanet/rusty-kaspa/pull/1199) (`OpSphincsPlus`, on the `pq` branch) is fixed to SLH-DSA-SHA2-128s for now. This note fills in that idea.

## In short

Keep SLH-DSA-SHA2-128s as the default. Let the locking script push a one-byte tag that selects the parameter set, so that holders who want NIST category 3 or 5 can choose it. This is not a request to change the default or to make signatures smaller: whoever does not choose otherwise uses 128s, as planned.

| Tag | Parameter set | NIST category | Public key | Signature | Verification cost |
| --- | --- | --- | --- | --- | --- |
| default | SLH-DSA-SHA2-128s | 1 (comparable to AES-128) | 32 B | 7,856 B | 34 |
| optional | SLH-DSA-SHA2-192s | 3 (comparable to AES-192) | 48 B | 16,224 B | 49 |
| optional | SLH-DSA-SHA2-256s | 5 (comparable to AES-256) | 64 B | 29,792 B | 67 |
| reserved | SLH-DSA-SHAKE-128s/192s/256s | 1, 3, 5 | as above | as above | 93, 140, 205 |

Verification cost is in units of one Schnorr verification, priced at twice the mean verification time measured in a release benchmark on one aarch64 device (for the 128 sets this covers a signer who grinds the randomizer to lengthen verification).

## Why it is needed

- **Large, long-term holdings.** An institution that keeps a large balance for years may want, or be required by its own policy, to use a higher category than the one tuned for everyday payments. Germany's Federal Office for Information Security (BSI), for example, recommends only the SLH-DSA sets at categories 3 and 5, SHA2 and SHAKE alike, and none at category 1 ([TR-02102-1](https://www.bsi.bund.de/SharedDocs/Downloads/EN/BSI/Publications/TechGuidelines/TG02102/BSI-TR-02102-1.pdf), version 2026-01, Section 5.3.4.1); it does the same for ML-DSA and ML-KEM. An organisation that follows these guidelines cannot use 128s. With a tag it can use a recommended set from the January fork on, without waiting for another hard fork.
- **A distinct offer.** In a survey of other chains' pages made on 4 to 7 December 2026, no chain offered a stateless hash-based scheme (SLH-DSA or SPHINCS+) at category 5 on mainnet. QRL 2.0 has no mainnet date and moved SLH-DSA to after its mainnet; a Bitcoin Cash proposal (CHIP-2026-06) discusses SLH-DSA-128s and has no activation date; Algorand's live category 5 scheme, Falcon-1024, is lattice-based. QRL's current mainnet uses XMSS, a stateful hash-based scheme over 32-byte hashes, which has no NIST category. Kaspa could offer stateless hash-based signatures from category 1 to category 5 at launch.
- **A way out without a fork.** If a set is weakened, holders can move by spending to a script with another tag (see below). The roadmap already expects other hash-based standards in later forks; a tag gives them a place without a new opcode.
- **Room for smaller sets too.** The same group has also discussed going the other way. Ori suggested considering non-standard parameters like those in SHRINCS to reduce the signature size, and in his X reply weighed the result, still 5.7 kB, against a drop from 2^64 to 2^40 signatures per key. Michael Sutton would like a WOTS+C primitive used both as a one-time signature opcode and inside the SPHINCS+ implementation, and saefstroem noted that `OpHashChain` lets anyone build their own SPHINCS+ in script. None of these is a FIPS 205 set: FIPS 205 uses WOTS+, not WOTS+C. A tag lets such a variant, or the 2^24-signature sets of the SP 800-230 draft (3,856 B at category 1), be added later next to the standard sets, without changing the default or what an existing address means.
- **The roadmap's own reason, carried one step further.** The roadmap moves Kaspa to hash-based cryptography because "the pace of AI-assisted cryptanalysis has made us less confident" that Schnorr or ECDSA will remain secure against classical attacks for decades to come. That statement is about elliptic curves, not about SLH-DSA. Our extension of it: if the pace of cryptanalysis is hard to predict, a larger security margin within the hash-based family should also be available, and a tag puts it one byte away.

## How to build it

- **Opcode shape.** In #1199 the stack is `<sig> <msg_hash> <pubkey> OpSphincsPlus`, with the message hash pushed by `OpSigHash`. The suggestion adds one item, `<sig> <msg_hash> <pubkey> <tag> OpSphincsPlus`, with the tag pushed by the locking script, so that the address commits to the set and a spender cannot switch it. A tag the node does not know is a script error, so a new set needs a fork and cannot be used by accident before it.
- **Lengths.** The public key and the signature must have exactly the lengths of the selected set; anything else is an error, before any hashing.
- **One implementation.** The sets run the same algorithm with different constants (n, h, d, a, k, w). The `slh-dsa` crate (0.2.0) that #1199 already uses provides all twelve FIPS 205 sets as types (`Sha2_128s`, `Sha2_192s`, `Sha2_256s`, `Shake256s` and so on), so the tag becomes a `match` that picks the type; an in-house verifier can take the constants as a table.
- **Pricing.** #1199 charges a fixed 200,000 script units for 128s before verifying. Each tag would charge its own fixed amount in the same way, so a larger set cannot be used to slow nodes down; by the measurements in the table, 192s is about 1.4 times and 256s about 2.0 times the price of 128s. Bytes are charged by mass as for any transaction. With the draft's prices (one Schnorr verification at 1,000 compute mass, one compute mass per byte, 500,000 per block), a 128s spend takes about 42,000 compute mass and a 256s spend, about 30 kB, takes about 97,000: about 11 and 5 per block, within the per-transaction limit. Whoever picks a larger set pays for it.
- **Hash functions.** The SHA2 sets above category 1 use SHA-512 for `H`, `T_l` and `H_msg`, and keep SHA-256 for the hash chains (`F`) and `PRF` (FIPS 205, Section 11.2.2). Kaspa script has SHA-256, BLAKE2b and BLAKE3 but not SHA-512, which matters for verifiers written in script; a native verifier includes it.
- **Testing.** NIST's published test vectors for each set, plus differential tests against a second implementation, since a verifier bug is a consensus bug.

## What to do if a set is broken

| Case | What holders do | What consensus does |
| --- | --- | --- |
| The margin of one set is questioned (for example, a better attack on 128s) | Move to 192s or 256s by spending to a script with that tag. No fork is needed. | Later, with notice, a fork can stop accepting the weakened tag. It is one entry in a list. |
| A weakness in SHA-256 | Moving to 192s or 256s does not help, because their hash chains still use SHA-256. Move to a SHAKE (SHA-3) set, which shares no hash function with SHA-2. | This is why the SHAKE tags are worth reserving: they make a second hash family available at the cost of one table entry. |
| A bug in the verifier | Nothing on their side. | A fork that fixes the implementation; test vectors and a second implementation make this less likely. |
| Funds still under a broken tag | They have to move before an attacker does. | As for ECC, a fork could stop the broken tag and recover funds whose keys come from a seed, by a proof of knowledge of the seed (the roadmap's signature lifting). |

With a single fixed set, the only native alternative in the first two cases is WOTS+C, a one-time scheme that needs wallet state; a stateless set of a higher category, or one over another hash family, would need a hard fork first.

## Reference

Sample code that implements tags for all twelve FIPS 205 sets, both the six SHA2 sets and the six SHAKE sets (128s, 128f, 192s, 192f, 256s and 256f of each), with test vectors and the cost model above, is on the `pq-checksig` branch of [RossKU/rusty-kaspa](https://github.com/RossKU/rusty-kaspa/tree/pq-checksig) (`crypto/txscript/src/pq_signatures/tags.rs`). The code is a prototype.
