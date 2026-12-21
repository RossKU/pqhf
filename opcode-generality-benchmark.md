# Are Dot, Gather and BitProduct generic? A benchmark plan

Michael Sutton [suggests](https://t.me/kasparnd/5467/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are and which additions help most across systems. This page is the plan for that benchmark. Results will be added here when measured.

## The question

For each proof system, and for each of `OpFieldDot`, `OpGather` and `OpFieldBitProduct`:

1. Where in the system's verifier can the opcode be used?
2. How much compute does it save there, measured against #1195's base opcodes alone?

## Systems

| System | Verifier |
| --- | --- |
| RISC Zero | native STARK verifier |
| SP1 | native STARK verifier |
| leanVM | verifier |
| Flock | verifier |

## Method

1. Run each system's own verifier on a real proof and count the operations in it (field and extension-field multiplications, hashes, folding steps), to find the parts that dominate.
2. Write those parts as Kaspa scripts twice: with #1195's base opcodes only, and with the three opcodes added.
3. Feed both versions the real proof data. Check that they accept it and give the same values as the system's verifier, and that they reject tampered data.
4. Measure compute and transient mass of each version, as for the Stwo results in [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md).
5. Multiply each part's cost by its count from step 1 to estimate the cost of the whole verifier.

## Results

| System | Dot | Gather | BitProduct |
| --- | --- | --- | --- |
| RISC Zero | — | — | — |
| SP1 | — | — | — |
| leanVM | — | — | — |
| Flock | — | — | — |

Each cell will give where the opcode is used and the compute saved. A dash means not yet measured.
