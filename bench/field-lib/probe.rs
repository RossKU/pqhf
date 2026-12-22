#[allow(dead_code)]
impl Field {
    pub fn has_word(&self) -> bool { self.1.is_some() }
    /// arithmetic only: x <- x*y n times (op 0) or x <- 1/x (op 1), after one decode, before one encode
    pub fn probe(&self, op: u8, a: &[u8], b: &[u8], n: usize) -> (Vec<u8>, std::time::Duration) {
        fn go<B: Base>(t: &Tower<B>, op: u8, a: &[u8], b: &[u8], n: usize) -> (Vec<u8>, std::time::Duration) {
            let (l, d) = t.level(a.len()).unwrap();
            let (mut x, y) = (t.decode(a, d).unwrap(), t.decode(b, d).unwrap());
            let s = std::time::Instant::now();
            for _ in 0..n { x = if op == 0 { t.mul(l, &x, std::hint::black_box(&y)) } else { t.inv(l, &x).unwrap() }; }
            let e = s.elapsed();
            (t.encode(&x), e)
        }
        match (&self.0, &self.1) {
            (Inner::Small(_), Some(w)) => {
                let rd = |b: &[u8]| b.chunks(4).map(|c| u32::from_le_bytes(c.try_into().unwrap()) as u64).collect::<Vec<_>>();
                let (mut x, y) = (rd(a), rd(b));
                let s = std::time::Instant::now();
                if op == 0 { w.probe_mul(&mut x, &y, n) } else { w.probe_inv(&mut x, n) }
                let e = s.elapsed();
                (x.iter().flat_map(|v| (*v as u32).to_le_bytes()).collect(), e)
            }
            (Inner::Small(t), None) => go(t, op, a, b, n),
            (Inner::Big(t), _) => go(t, op, a, b, n),
        }
    }
    /// decode + encode of a whole vector of `n` elements
    pub fn probe_conv(&self, b: &[u8], n: usize) -> Vec<u8> {
        match (&self.0, &self.1) {
            (_, Some(w)) => w.probe_conv(b),
            (Inner::Small(t), None) => { let (_, d, v) = t.decode_flat(b, n).unwrap(); t.encode_flat(&v, d) }
            (Inner::Big(t), _) => { let (_, d, v) = t.decode_flat(b, n).unwrap(); t.encode_flat(&v, d) }
        }
    }
}
