use crypto_bigint::{modular::{BoxedMontyForm as M, BoxedMontyParams}, BoxedUint, Odd, Resize};
pub struct B { p: BoxedUint, pr: BoxedMontyParams, w: usize, bits: u32, limbs: u64 }
impl B {
    pub fn make(p: BigUint) -> Self {
        let w = ((&p - 1u8).bits() as usize).div_ceil(8);
        let bits = (p.bits() as u32).next_multiple_of(64);
        let m = BoxedUint::from_le_slice(&p.to_bytes_le(), bits).unwrap();
        Self { pr: BoxedMontyParams::new_vartime(Odd::new(m.clone()).unwrap()), p: m, w, bits, limbs: p.bits().div_ceil(64) + 1 }
    }
}
impl Base for B {
    type E = M;
    fn width(&self) -> usize { self.w }
    fn prices(&self) -> (u64, u64, u64) { let l = self.limbs; (5500 + 100 * l, 8000 + 60 * l * l, 8000 * l * l * l) }
    fn decode(&self, b: &[u8]) -> Option<M> { let v = BoxedUint::from_le_slice(b, self.bits).ok()?; (v < self.p).then(|| M::new(v, &self.pr)) }
    fn encode(&self, e: &M, out: &mut Vec<u8>) { out.extend_from_slice(&e.retrieve().to_le_bytes()[..self.w]); }
    fn zero(&self) -> M { M::zero(&self.pr) }
    fn one(&self) -> M { M::one(&self.pr) }
    fn add(&self, a: &M, b: &M) -> M { a.add(b) }
    fn sub(&self, a: &M, b: &M) -> M { a.sub(b) }
    fn mul(&self, a: &M, b: &M) -> M { a.mul(b) }
    fn inv(&self, a: &M) -> Option<M> { a.invert_vartime().into_option() }
    fn reduce(&self, b: &[u8]) -> M {
        let v = BoxedUint::from_le_slice(b, (b.len() as u32 * 8).next_multiple_of(64).max(self.bits)).unwrap();
        let n = crypto_bigint::NonZero::new((&self.p).resize(v.bits_precision())).unwrap();
        M::new(v.rem_vartime(&n).resize(self.bits), &self.pr)
    }
}
