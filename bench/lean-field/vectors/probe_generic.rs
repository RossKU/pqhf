
/// Vectors for the generic path, on byte strings.  Uses only the public functions of `Field`.
pub mod generic_probe {
    use super::*;
    use crate::{Rng, hex};
    use std::panic::{AssertUnwindSafe, catch_unwind};

    pub struct Base {
        p: BigUint,
        width: usize,
        packed: bool,
    }
    impl Base {
        fn elem(&self, r: &mut Rng) -> BigUint {
            match r.below(8) {
                0 => BigUint::ZERO,
                1 => BigUint::from(1u8),
                2 | 3 => &self.p - 1u8,
                4 => &self.p - 2u8,
                _ => (0..self.width / 8 + 2).fold(BigUint::ZERO, |a, _| (a << 64) + r.next()) % &self.p,
            }
        }
        /// `count` elements of `d` coefficients; `zeros` in ten coefficients are 0
        fn vec(&self, r: &mut Rng, d: usize, count: usize, zeros: u64) -> Vec<u8> {
            let mut out = vec![];
            for _ in 0..count {
                let e: Vec<_> = (0..d).map(|_| if r.below(10) < zeros { BigUint::ZERO } else { self.elem(r) }).collect();
                if self.packed {
                    let mut b = vec![0u8; d.div_ceil(8)];
                    e.iter().enumerate().for_each(|(i, v)| b[i / 8] |= (u8::try_from(v).unwrap()) << (i % 8));
                    out.extend(b);
                } else {
                    for v in e {
                        let mut b = v.to_bytes_le();
                        b.resize(self.width, 0);
                        out.extend(b);
                    }
                }
            }
            out
        }
    }

    fn damage(r: &mut Rng, v: &mut Vec<u8>) {
        match r.below(20) {
            0 if !v.is_empty() => {
                let i = r.below(v.len() as u64) as usize;
                v[i] = 255;
            }
            1 => v.push(0),
            2 => _ = v.pop(),
            3 => v.extend([0; 8]),
            _ => {}
        }
    }

    fn res(f: impl FnOnce() -> Result<Vec<u8>, TxScriptError>) -> String {
        match catch_unwind(AssertUnwindSafe(f)) {
            Err(_) => "P".into(),
            Ok(Err(_)) => "E".into(),
            Ok(Ok(o)) => hex(&o),
        }
    }

    pub fn run() {
        let r = &mut Rng(77);
        let two = |k: u32| BigUint::from(1u8) << k;
        let mut moduli: Vec<BigUint> = [2u64, 3, 4, 5, 7, 255, 256, 257, 65537, 1 << 24, (1 << 24) + 43, 2013265921, (1 << 31) - 1, (1 << 31) + 11, u32::MAX as u64 - 4]
            .iter().map(|p| BigUint::from(*p)).collect();
        moduli.extend([two(32) - 1u8, two(32), two(32) + 1u8, two(32) + 15u8, two(40) - 87u8, two(56) - 5u8, two(61) - 1u8, two(63) - 25u8,
            two(64) - two(32) + 1u8, two(64) - 59u8, two(64) - 1u8, two(64), two(64) + 13u8, two(89) - 1u8, two(128) - 159u8, two(255) - 19u8,
            two(256) - two(32) - 977u32]);
        for _ in 0..6 {
            let bits = r.below(62) as u32 + 2;
            moduli.push(BigUint::from(r.next() >> (64 - bits)) + 2u8);
        }
        let towers: [&[usize]; 9] = [&[], &[2], &[3], &[5], &[2, 2], &[3, 2], &[2, 3], &[2, 2, 2], &[2, 3, 2]];
        for p in &moduli {
            let base = Base { p: p.clone(), width: ((p - 1u8).bits() as usize).div_ceil(8).max(1), packed: *p == BigUint::from(2u8) };
            for ks in towers {
                for zeros in [0u64, 7] {
                    let (mut desc, mut deg) = (vec![], vec![1usize]);
                    for k in ks {
                        let d = deg.last().unwrap() * k;
                        desc.push(*k as u8);
                        desc.extend(base.vec(r, d, 1, zeros));
                        deg.push(d);
                    }
                    if r.below(12) == 0 {
                        damage(r, &mut desc);
                    }
                    let h = format!("{};{}", hex(&p.to_bytes_le()), hex(&desc));
                    let Ok(f) = Field::define(&p.to_bytes_le(), &desc) else {
                        println!("gdef;{h};E");
                        continue;
                    };
                    assert!(f.1.is_none(), "run with STWO_NO_WORD_KERNELS=1");
                    println!("gdef;{h};ok");
                    let old = crate::old(&p.to_bytes_le(), &desc);
                    let lv = |r: &mut Rng| r.below(deg.len() as u64) as usize;
                    for _ in 0..5 {
                        let (ta, tb, tt) = (lv(r), lv(r), lv(r));
                        let (mut x, mut y) = (base.vec(r, deg[ta], 1, 0), base.vec(r, deg[tb], 1, 0));
                        damage(r, &mut x);
                        damage(r, &mut y);
                        for (op, name, i) in [(FieldOp::Add, "add", 0), (FieldOp::Sub, "sub", 1), (FieldOp::Mul, "mul", 2)] {
                            println!("g{name};{h};{};{};{}", hex(&x), hex(&y), res(|| f.apply(op, &x, &y)));
                            if let Some(old) = &old {
                                println!("o{name};{h};{};{};{}", hex(&x), hex(&y), res(|| old(i, &x, &y)));
                            }
                        }
                        let (n, m) = (1 + r.below(5) as usize, 1 + r.below(3) as usize);
                        let (mut x, mut y) = (base.vec(r, deg[ta], n * m, 0), base.vec(r, deg[tb], n, 0));
                        damage(r, &mut x);
                        damage(r, &mut y);
                        println!("gdot;{h};{};{};{n};{m};{}", hex(&x), hex(&y), res(|| f.dot(&x, &y, n, m)));
                        let lo = r.below(4) as usize + if r.below(4) == 0 { 63 - n } else { 0 };
                        let q = (r.next() >> 1) & ((1u64 << (lo + n).min(63)) - 1);
                        let (mut x, mut y) = (base.vec(r, deg[ta], m, 0), base.vec(r, deg[tb], n * m, 0));
                        damage(r, &mut x);
                        damage(r, &mut y);
                        println!("gbitp;{h};{};{};{q};{lo};{n};{m};{}", hex(&x), hex(&y), res(|| f.bit_product(&x, &y, q, lo as u32, n, m)));
                        let n = 1usize << (1 + r.below(3));
                        let (mut v, mut tw, mut al) = (base.vec(r, deg[ta], n, 0), base.vec(r, deg[tt], n - 1, 0), base.vec(r, deg[tb], 1, 0));
                        let w = v.len() / n;
                        let pos = r.below(n as u64) as usize;
                        let mut e = v[pos * w..(pos + 1) * w].to_vec();
                        damage(r, &mut v);
                        damage(r, &mut tw);
                        damage(r, &mut al);
                        damage(r, &mut e);
                        println!("gfold;{h};{};{};{};{};{pos};{}", hex(&v), hex(&tw), hex(&al), hex(&e), res(|| f.fold(&v, &tw, &al, &e, pos)));
                        // batch_inv with the witness of the code's own inverse, when there is one
                        let n = 1 + r.below(4) as usize;
                        let v: Vec<Vec<u8>> = (0..n).map(|_| base.vec(r, deg[ta], 1, 0)).collect();
                        let prod = v[1..].iter().fold(v[0].clone(), |a, b| f.apply(FieldOp::Mul, &a, b).unwrap());
                        let mut w = f.apply(FieldOp::Inv, &prod, &[]).unwrap_or_else(|_| base.vec(r, deg[ta], 1, 0));
                        damage(r, &mut w);
                        println!("gbinv;{h};{};{};{n};{}", hex(&v.concat()), hex(&w), res(|| f.batch_inv(&v.concat(), &w, n)));
                        let (n, c) = (1 + r.below(3) as usize, 1 + r.below(64) as usize);
                        let b: Vec<u8> = (0..n * c).map(|_| r.next() as u8).collect();
                        println!("gred;{h};{};{n};{}", hex(&b), res(|| f.reduce(&b, n)));
                    }
                }
            }
        }
    }
}
