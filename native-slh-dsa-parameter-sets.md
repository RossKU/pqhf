# Native SLH-DSA in Kaspa: choosing a parameter set

`OpSphincs` verifies SLH-DSA signatures (FIPS 205) in Kaspa script. It was written by Ori Newman ([#1199](https://github.com/kaspanet/rusty-kaspa/pull/1199)) and is merged into rusty-kaspa's `pq` branch, where it is active on testnet-14 only. A one-byte tag selects any of the twelve FIPS 205 parameter sets. This page describes the choice: what each set costs, when a higher category matters, and what holders can do if a set is broken.

## In short

- **SLH-DSA-SHA2-128s** has the smallest signature of the standard sets. Ori Newman [suggests](https://x.com/OriNewman/status/2132724358670110919) it as the default in Silverscript.
- **192s and 256s** give NIST categories 3 and 5, for holders whose policy asks for more than category 1. They cost about two and four times the bytes.
- **The SHAKE sets** rest on a different hash family, in case SHA-2 is weakened.
- **The locking script pushes the tag**, so the address commits to the set and a spender cannot switch it.

## The sets

| Tag | Parameter set | NIST category | Public key | Signature | Price in #1202 (script units) |
| --- | --- | --- | --- | --- | --- |
| 0x00 | SLH-DSA-SHA2-128s | 1 (comparable to AES-128) | 32 B | 7,856 B | 200,000 |
| 0x01 | SLH-DSA-SHAKE-128s | 1 | 32 B | 7,856 B | 746,002 |
| 0x02 | SLH-DSA-SHA2-128f | 1 | 32 B | 17,088 B | 563,535 |
| 0x03 | SLH-DSA-SHAKE-128f | 1 | 32 B | 17,088 B | 2,265,927 |
| 0x04 | SLH-DSA-SHA2-192s | 3 (comparable to AES-192) | 48 B | 16,224 B | 350,030 |
| 0x05 | SLH-DSA-SHAKE-192s | 3 | 48 B | 16,224 B | 1,118,731 |
| 0x06 | SLH-DSA-SHA2-192f | 3 | 48 B | 35,664 B | 920,159 |
| 0x07 | SLH-DSA-SHAKE-192f | 3 | 48 B | 35,664 B | 3,456,490 |
| 0x08 | SLH-DSA-SHA2-256s | 5 (comparable to AES-256) | 64 B | 29,792 B | 492,072 |
| 0x09 | SLH-DSA-SHAKE-256s | 5 | 64 B | 29,792 B | 1,641,632 |
| 0x0a | SLH-DSA-SHA2-256f | 5 | 64 B | 49,856 B | 986,094 |
| 0x0b | SLH-DSA-SHAKE-256f | 5 | 64 B | 49,856 B | 3,415,591 |

On the `pq` branch every set costs 200,000 script units. [#1202](https://github.com/kaspanet/rusty-kaspa/pull/1202) (Ori Newman, open) keeps that for SHA2-128s and scales the others by measured verification time; the table shows its prices. 200,000 units are 2,000 compute mass, two Schnorr verifications.

The "f" sets sign faster, with larger signatures. In a script that pays for bytes, the "s" sets are the compact choice.

**Bytes set the cost.** A block holds 1,000,000 transient mass at 4 per byte. With one signature per transaction and about 240 bytes for the rest, that is about 30 spends per block with a 128s set, 15 with 192s and 8 with 256s (estimate). Verifying one signature of a SHA2 "s" set is at most about 5,000 of a block's 500,000 compute mass at the prices above, bytes not included.

## How the opcode works

- **Stack:** signature, 32-byte message hash, public key, tag, with the tag on top. `OpSigHash` supplies the transaction digest; a script can also check a signature over other data.
- **Errors:** an unknown tag, or a public key or signature that does not decode for the selected set, is a script error. A well-formed signature that does not verify pushes FALSE.
- **Price first:** the charge is taken before verification.
- **Outside FIPS 205:** smaller non-standard sets and a BLAKE2b variant are under [discussion](README.md#stage-1--fork-1-pq-ready-with-a-backstop). A new set needs a new tag, and so a fork.

## When a higher category matters

- **Policy.** Germany's Federal Office for Information Security (BSI) recommends only the SLH-DSA sets at categories 3 and 5, SHA2 and SHAKE alike ([TR-02102-1](https://www.bsi.bund.de/SharedDocs/Downloads/EN/BSI/Publications/TechGuidelines/TG02102/BSI-TR-02102-1.pdf), version 2026-01, Section 5.3.4.1); it does the same for ML-DSA and ML-KEM. An organisation that follows these guidelines can use 192s or 256s.
- **Long-term holdings.** A balance that stays put for years pays the larger signature rarely, and gets a larger margin against advances in cryptanalysis.
- **Other chains.** In a survey of other chains' pages made on 4 to 7 December 2026, none offered a stateless hash-based scheme at category 5 on mainnet. Algorand's live category 5 scheme, Falcon-1024, is lattice-based; QRL's mainnet uses XMSS, which is stateful and has no NIST category.

**Hash functions.** The SHA2 sets above category 1 use SHA-512 for `H`, `T_l` and `H_msg`, and SHA-256 for the hash chains (`F`) and `PRF` (FIPS 205, Section 11.2.2). Kaspa script has no SHA-512, so these sets are practical through the native opcode rather than a verifier written in script.

## What to do if a set is broken

| Case | What holders do | What consensus does |
| --- | --- | --- |
| The margin of one set is questioned (for example, a better attack on 128s) | Move to 192s or 256s by spending to a script with that tag. No fork is needed. | Later, with notice, a fork can stop accepting the weakened tag. It is one entry in a list. |
| A weakness in SHA-256 | Moving to 192s or 256s does not help, because their hash chains still use SHA-256. Move to a SHAKE (SHA-3) set, which shares no hash function with SHA-2. Spending from the old address needs its SHA-2 signature once more. | Nothing new is needed: the SHAKE sets have their own tags. |
| A bug in the verifier | Nothing on their side. | A fork that fixes the implementation; test vectors and a second implementation make this less likely. |
| Funds still under a broken tag | They have to move before an attacker does. | As for ECC, a fork could stop the broken tag and recover funds whose keys come from a seed, by a proof of knowledge of the seed (the roadmap's signature lifting). |

WOTS+C ([#1201](https://github.com/kaspanet/rusty-kaspa/pull/1201), open) is the other native hash-based scheme. It is one-time and needs wallet state.

## Reference

- Opcode: `crypto/txscript/src/opcodes/sphincs_plus.rs` on the [`pq` branch](https://github.com/kaspanet/rusty-kaspa/tree/pq), built on RustCrypto's `slh-dsa` crate.
- A separate prototype by the author, with all twelve sets and test vectors: the `pq-checksig` branch of [RossKU/rusty-kaspa](https://github.com/RossKU/rusty-kaspa/tree/pq-checksig) (`crypto/txscript/src/pq_signatures/tags.rs`). Its opcodes and tags differ from `OpSphincs`.
- Where this fits in the migration: [the outline](README.md).
