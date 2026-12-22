
pub(super) mod probe {
    use super::*;
    use crate::field::{Field, FieldOp};
    use std::panic::{AssertUnwindSafe, catch_unwind};

    struct Rng(u64);
    impl Rng {
        fn next(&mut self) -> u64 {
            self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
            let mut z = self.0;
            z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
            z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
            z ^ (z >> 31)
        }
        fn below(&mut self, n: u64) -> u64 {
            self.next() % n
        }
        /// canonical, with many extreme values
        fn elem(&mut self, p: u64) -> u64 {
            match self.below(8) {
                0 => 0,
                1 => 1,
                2 | 3 => p - 1,
                4 => p - 2,
                _ => self.below(p),
            }
        }
        fn vec(&mut self, p: u64, n: usize) -> Vec<u64> {
            match self.below(6) {
                0 => vec![p - 1; n],
                _ => (0..n).map(|_| self.elem(p)).collect(),
            }
        }
        fn wide(&mut self, p: u64) -> u64 {
            let k = self.below(u64::MAX / p + 1);
            match self.below(8) {
                0 => self.below(4),
                1 => u64::MAX - self.below(4),
                2 => (u64::MAX / p) * p - self.below(3),
                3 => k * p,
                4 => (k * p).wrapping_sub(1),
                5 => (k * p).saturating_add(p - 1),
                _ => self.next(),
            }
        }
    }

    fn j(v: &[u64]) -> String {
        v.iter().map(|x| x.to_string()).collect::<Vec<_>>().join(",")
    }
    fn b(v: &[u64]) -> Vec<u8> {
        v.iter().flat_map(|x| (*x as u32).to_le_bytes()).collect()
    }
    fn res(f: impl FnOnce() -> Result<Vec<u8>, TxScriptError>) -> String {
        match catch_unwind(AssertUnwindSafe(f)) {
            Err(_) => "P".into(),
            Ok(Err(_)) => "E".into(),
            Ok(Ok(o)) => j(&o.chunks_exact(4).map(|c| u32::from_le_bytes([c[0], c[1], c[2], c[3]]) as u64).collect::<Vec<_>>()),
        }
    }

    fn shape_probe<const K1: usize, const K2: usize>(s: &Shape<K1, K2>, h: &str, r: &mut Rng) {
        let p = s.md.p;
        println!("new;{h};{},{},{}", s.md.m, s.md.r64, s.n2_base as u64);
        for _ in 0..60 {
            let x = r.wide(p);
            println!("red;{h};{x};{}", s.md.red(x));
            let w = ((r.wide(p) as u128) << 64) | r.wide(p) as u128;
            println!("redw;{h};{w};{}", s.md.red_wide(w));
            let (a, c) = (r.elem(p), r.elem(p));
            println!("bmul;{h};{a};{c};{}", s.md.mul(a, c));
            println!("badd;{h};{a};{c};{}", s.md.add(a, c));
            println!("bsub;{h};{a};{c};{}", s.md.sub(a, c));
            println!("binv;{h};{a};{}", s.md.inv(a).map_or("N".into(), |v| v.to_string()));
        }
        for _ in 0..40 {
            let (a, c, mut o) = (r.vec(p, K1), r.vec(p, K1), vec![7u64; 6]);
            println!("l1;{h};{};{};{}", j(&a), j(&c), { s.l1_mul(&a, &c, &mut o); j(&o) });
            let mut o = vec![9u64; 6];
            println!("n2;{h};{};{}", j(&a), { s.n2_mul(&a, &mut o); j(&o) });
            for tx in 0..=K2 {
                for ty in 0..=K2 {
                    let (x, y, mut o) = (r.vec(p, Shape::<K1, K2>::deg(tx)), r.vec(p, Shape::<K1, K2>::deg(ty)), r.vec(p, 6));
                    let o0 = o.clone();
                    s.mul(tx, &x, ty, &y, &mut o);
                    println!("mul;{h};{tx};{};{ty};{};{};{}", j(&x), j(&y), j(&o0), j(&o));
                }
            }
        }
    }

    /// Sometimes damages an operand: a word out of range, or a wrong length.
    fn damage(r: &mut Rng, p: u64, v: &mut Vec<u64>) {
        match r.below(24) {
            0 if !v.is_empty() => {
                let i = r.below(v.len() as u64) as usize;
                v[i] = [p, p + 1, u32::MAX as u64][r.below(3) as usize];
            }
            1 => v.push(0),
            2 => _ = v.pop(),
            _ => {}
        }
    }

    pub fn run() {
        let r = &mut Rng(20240801);
        let primes = [2147483647u64, 2013265921, 2130706433, 16777217, 16777259, 2147483646, 1 << 30, 1000000007, 0, 0];
        for (k1, k2) in [(2usize, 1usize), (3, 1), (2, 2), (3, 2)] {
            for (pi, p0) in primes.iter().enumerate() {
                let p = if *p0 == 0 { (1 << 24) + 1 + r.below((1 << 31) - (1 << 24) - 1) } else { *p0 };
                let c1 = if pi == 1 { 0 } else { r.elem(p) };
                let mut n2 = vec![0; k1];
                if k2 == 2 {
                    n2 = r.vec(p, k1);
                    if pi % 3 == 0 {
                        n2[1..].iter_mut().for_each(|v| *v = 0);
                    }
                }
                let mut desc = vec![k1 as u8];
                let mut l1 = vec![0; k1];
                l1[0] = c1;
                desc.extend(b(&l1));
                if k2 == 2 {
                    desc.push(2);
                    let mut l2 = n2.clone();
                    l2.resize(2 * k1, 0);
                    desc.extend(b(&l2));
                }
                let f = Field::define(&(p as u32).to_le_bytes(), &desc).unwrap();
                let h = format!("{k1};{k2};{p};{c1};{}", j(&n2));
                each_shape!(f.1.as_ref().unwrap(), s => shape_probe(s, &h, r));
                let deg = [1usize, k1, k1 * k2];
                for _ in 0..60 {
                    let lv = |r: &mut Rng| r.below(k2 as u64 + 1) as usize;
                    // apply
                    let (ta, tb) = (lv(r), lv(r));
                    let (mut x, mut y) = (r.vec(p, deg[ta]), r.vec(p, deg[tb]));
                    damage(r, p, &mut x);
                    damage(r, p, &mut y);
                    for (o, name) in [(FieldOp::Add, "add"), (FieldOp::Sub, "sub"), (FieldOp::Mul, "fmul")] {
                        println!("{name};{h};{};{};{}", j(&x), j(&y), res(|| f.apply(o, &b(&x), &b(&y))));
                    }
                    // dot
                    let (n, m) = (1 + r.below(9) as usize, 1 + r.below(3) as usize);
                    let (mut x, mut y) = (r.vec(p, deg[ta] * n * m), r.vec(p, deg[tb] * n));
                    damage(r, p, &mut x);
                    damage(r, p, &mut y);
                    println!("dot;{h};{};{};{n};{m};{}", j(&x), j(&y), res(|| f.dot(&b(&x), &b(&y), n, m)));
                    // bit_product
                    let lo = r.below(4) as usize + if r.below(4) == 0 { 63 - n } else { 0 };
                    let q = (r.next() >> 1) & ((1u64 << (lo + n).min(63)) - 1) | if r.below(20) == 0 { 1 << 62 } else { 0 };
                    let (mut x, mut y) = (r.vec(p, deg[ta] * m), r.vec(p, deg[tb] * n * m));
                    damage(r, p, &mut x);
                    damage(r, p, &mut y);
                    println!("bitp;{h};{};{};{q};{lo};{n};{m};{}", j(&x), j(&y), res(|| f.bit_product(&b(&x), &b(&y), q, lo as u32, n, m)));
                    // fold
                    let n = 1usize << (1 + r.below(4));
                    let tt = lv(r);
                    let (mut v, mut tw, mut al) = (r.vec(p, deg[ta] * n), r.vec(p, deg[tt] * (n - 1)), r.vec(p, deg[tb]));
                    damage(r, p, &mut v);
                    damage(r, p, &mut tw);
                    damage(r, p, &mut al);
                    let over = if r.below(10) == 0 { 2 } else { 0 };
                    let pos = r.below(n as u64 + over) as usize;
                    let mut e: Vec<u64> = (0..deg[ta]).map(|c| v.get(pos * deg[ta] + c).copied().unwrap_or(0)).collect();
                    damage(r, p, &mut e);
                    println!("fold;{h};{};{};{};{};{pos};{}", j(&v), j(&tw), j(&al), j(&e), res(|| f.fold(&b(&v), &b(&tw), &b(&al), &b(&e), pos)));
                    // batch_inv, witness from the code's own inverse when it exists
                    let n = 1 + r.below(5) as usize;
                    let mut v: Vec<u64> = (0..deg[ta] * n).map(|_| r.below(p)).collect();
                    let mut prod = b(&v[..deg[ta]]);
                    for i in 1..n {
                        prod = f.apply(FieldOp::Mul, &prod, &b(&v[i * deg[ta]..(i + 1) * deg[ta]])).unwrap();
                    }
                    let mut w: Vec<u64> = match f.apply(FieldOp::Inv, &prod, &[]) {
                        Ok(w) => w.chunks_exact(4).map(|c| u32::from_le_bytes([c[0], c[1], c[2], c[3]]) as u64).collect(),
                        Err(_) => r.vec(p, deg[ta]),
                    };
                    damage(r, p, &mut v);
                    damage(r, p, &mut w);
                    println!("binv2;{h};{};{};{n};{}", j(&v), j(&w), res(|| f.batch_inv(&b(&v), &b(&w), n)));
                }
            }
        }
    }
}
