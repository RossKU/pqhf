//! Poseidon2 test vectors from Plonky3 0.8.0's own default instances (BabyBear, KoalaBear and
//! Mersenne31, widths 16 and 24): the parameters in the byte form OpPoseidon2Define takes
//! (t, d, rf, rp; M4, c, v, the full rounds' and the partial rounds' constants), read from
//! Plonky3's public constants and, for the matrices, from its linear layers applied to unit
//! vectors; then permutations of random states, the padding-free sponge (rate t - 8) over
//! several lengths, and the truncated-permutation compression of two 8-word digests.
//!
//!   cargo run --release -- <out.json>
use p3_baby_bear::*;
use p3_field::{PrimeCharacteristicRing, PrimeField32};
use p3_koala_bear::*;
use p3_mersenne_31::*;
use p3_poseidon2::GenericPoseidon2LinearLayers;
use p3_symmetric::{CryptographicHasher, PaddingFreeSponge, Permutation, PseudoCompressionFunction, TruncatedPermutation};
use serde_json::{Value, json};

fn hex(words: &[u32]) -> String {
    words.iter().flat_map(|w| w.to_le_bytes()).map(|b| format!("{b:02x}")).collect()
}

struct Lcg(u64);
impl Lcg {
    fn below(&mut self, p: u32) -> u32 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((self.0 >> 33) % p as u64) as u32
    }
}

macro_rules! instance {
    ($name:expr, $F:ty, $W:literal, $R:literal, $d:expr, $perm:expr, $ext_i:expr, $ext_f:expr, $int:expr, $LL:ty) => {{
        type F = $F;
        let perm = $perm;
        let p = <F as PrimeField32>::ORDER_U32;
        let to = |x: &F| x.as_canonical_u32();
        let unit = |j: usize| {
            let mut e = [F::ZERO; $W];
            e[j] = F::ONE;
            e
        };
        let (mut me, mut mi) = (vec![vec![0u32; $W]; $W], vec![vec![0u32; $W]; $W]);
        for j in 0..$W {
            let (mut e, mut f) = (unit(j), unit(j));
            <$LL as GenericPoseidon2LinearLayers<$W>>::external_linear_layer(&mut e);
            <$LL as GenericPoseidon2LinearLayers<$W>>::internal_linear_layer(&mut f);
            for i in 0..$W {
                me[i][j] = to(&e[i]);
                mi[i][j] = to(&f[i]);
            }
        }
        let m4: Vec<u32> = (0..16).map(|k| me[k / 4][4 + k % 4]).collect();
        for i in 0..$W {
            for j in 0..$W {
                let m = m4[(i % 4) * 4 + j % 4] as u64 * if i / 4 == j / 4 { 2 } else { 1 } % p as u64;
                assert_eq!(me[i][j] as u64, m, "{} M_E = circ(2 M4, M4, ...)", $name);
            }
        }
        let c = mi[0][1];
        assert!((0..$W).all(|i| (0..$W).all(|j| i == j || mi[i][j] == c)), "{} M_I = c J + diag(v)", $name);
        let v: Vec<u32> = (0..$W).map(|i| ((mi[i][i] as u64 + p as u64 - c as u64) % p as u64) as u32).collect();
        let ext_i: Vec<[F; $W]> = $ext_i.to_vec();
        let ext_f: Vec<[F; $W]> = $ext_f.to_vec();
        let int: Vec<F> = $int.to_vec();
        let mut words = m4.clone();
        words.push(c);
        words.extend(&v);
        for r in ext_i.iter().chain(&ext_f) {
            words.extend(r.iter().map(to));
        }
        words.extend(int.iter().map(to));
        let header = [$W as u8, $d as u8, (ext_i.len() + ext_f.len()) as u8, int.len() as u8];
        let params = format!("{}{}", header.iter().map(|b| format!("{b:02x}")).collect::<String>(), hex(&words));
        let mut rng = Lcg($W as u64 * 1000 + p as u64);
        let mut perms = vec![];
        for k in 0..8 {
            let input: [u32; $W] = match k {
                0 => std::array::from_fn(|i| i as u32),
                1 => [p - 1; $W],
                _ => std::array::from_fn(|_| rng.below(p)),
            };
            let out = perm.permute(input.map(F::new));
            perms.push(json!({"in": hex(&input), "out": hex(&out.map(|x| to(&x)))}));
        }
        let sponge = PaddingFreeSponge::<_, $W, $R, 8>::new(perm.clone());
        let mut sponges = vec![];
        for len in [0usize, 1, $R - 1, $R, $R + 1, 2 * $R, 3 * $R + 5, 86, 100] {
            let input: Vec<u32> = (0..len).map(|_| rng.below(p)).collect();
            let out: [F; 8] = sponge.hash_iter(input.iter().map(|x| F::new(*x)));
            sponges.push(json!({"in": hex(&input), "out": hex(&out.map(|x| to(&x)))}));
        }
        let compress = TruncatedPermutation::<_, 2, 8, $W>::new(perm.clone());
        let mut pairs = vec![];
        for _ in 0..4 {
            let (a, b): ([u32; 8], [u32; 8]) = (std::array::from_fn(|_| rng.below(p)), std::array::from_fn(|_| rng.below(p)));
            let out = compress.compress([a.map(F::new), b.map(F::new)]);
            pairs.push(json!({"left": hex(&a), "right": hex(&b), "out": hex(&out.map(|x| to(&x)))}));
        }
        json!({"name": $name, "p": p, "params": params, "perm": perms, "sponge": sponges, "compress": pairs})
    }};
}

fn main() {
    let out: Vec<Value> = vec![
        instance!(
            "BabyBear t=16 x^7",
            BabyBear,
            16,
            8,
            7,
            default_babybear_poseidon2_16(),
            BABYBEAR_POSEIDON2_RC_16_EXTERNAL_INITIAL,
            BABYBEAR_POSEIDON2_RC_16_EXTERNAL_FINAL,
            BABYBEAR_POSEIDON2_RC_16_INTERNAL,
            GenericPoseidon2LinearLayersBabyBear
        ),
        instance!(
            "BabyBear t=24 x^7",
            BabyBear,
            24,
            16,
            7,
            default_babybear_poseidon2_24(),
            BABYBEAR_POSEIDON2_RC_24_EXTERNAL_INITIAL,
            BABYBEAR_POSEIDON2_RC_24_EXTERNAL_FINAL,
            BABYBEAR_POSEIDON2_RC_24_INTERNAL,
            GenericPoseidon2LinearLayersBabyBear
        ),
        instance!(
            "KoalaBear t=16 x^3",
            KoalaBear,
            16,
            8,
            3,
            default_koalabear_poseidon2_16(),
            KOALABEAR_POSEIDON2_RC_16_EXTERNAL_INITIAL,
            KOALABEAR_POSEIDON2_RC_16_EXTERNAL_FINAL,
            KOALABEAR_POSEIDON2_RC_16_INTERNAL,
            GenericPoseidon2LinearLayersKoalaBear
        ),
        instance!(
            "KoalaBear t=24 x^3",
            KoalaBear,
            24,
            16,
            3,
            default_koalabear_poseidon2_24(),
            KOALABEAR_POSEIDON2_RC_24_EXTERNAL_INITIAL,
            KOALABEAR_POSEIDON2_RC_24_EXTERNAL_FINAL,
            KOALABEAR_POSEIDON2_RC_24_INTERNAL,
            GenericPoseidon2LinearLayersKoalaBear
        ),
        instance!(
            "Mersenne31 t=16 x^5",
            Mersenne31,
            16,
            8,
            5,
            default_mersenne31_poseidon2_16(),
            MERSENNE31_POSEIDON2_RC_16_EXTERNAL_INITIAL,
            MERSENNE31_POSEIDON2_RC_16_EXTERNAL_FINAL,
            MERSENNE31_POSEIDON2_RC_16_INTERNAL,
            GenericPoseidon2LinearLayersMersenne31
        ),
        instance!(
            "Mersenne31 t=24 x^5",
            Mersenne31,
            24,
            16,
            5,
            default_mersenne31_poseidon2_24(),
            MERSENNE31_POSEIDON2_RC_24_EXTERNAL_INITIAL,
            MERSENNE31_POSEIDON2_RC_24_EXTERNAL_FINAL,
            MERSENNE31_POSEIDON2_RC_24_INTERNAL,
            GenericPoseidon2LinearLayersMersenne31
        ),
    ];
    let path = std::env::args().nth(1).expect("output path");
    std::fs::write(&path, serde_json::to_string_pretty(&out).unwrap()).unwrap();
    println!("wrote {} instances to {path}", out.len());
}
