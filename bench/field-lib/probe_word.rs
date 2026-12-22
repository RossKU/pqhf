#[allow(dead_code)]
impl Word {
    /// repeated x <- x*y at the top level of a two-level quadratic tower, no byte conversion
    pub(super) fn probe_mul(&self, x: &mut [u64], y: &[u64], n: usize) {
        if let Word::S22(s) = self { let mut o = [0u64; 4]; for _ in 0..n { s.mul(2, x, 2, std::hint::black_box(y), &mut o); x.copy_from_slice(&o); } } else { panic!() }
    }
    pub(super) fn probe_inv(&self, x: &mut [u64], n: usize) {
        if let Word::S22(s) = self { for _ in 0..n { let o = s.inv(2, x).unwrap(); x.copy_from_slice(&o[..4]); } } else { panic!() }
    }
    pub(super) fn probe_conv(&self, b: &[u8]) -> Vec<u8> {
        if let Word::S22(s) = self { let mut v = Vec::new(); s.decode(b, &mut v).unwrap(); Shape::<2,2>::encode(&v) } else { panic!() }
    }
}
