use crypto_bigint::{modular::{FixedMontyForm as F, FixedMontyParams}, U256, Odd};
type M = F<4>;
pub struct B { p: U256, pr: FixedMontyParams<4>, w: usize }
impl B {
    pub fn make(p: BigUint) -> Self {
        let w = ((&p - 1u8).bits() as usize).div_ceil(8);
        let mut b = p.to_bytes_le(); b.resize(32, 0);
        let m = U256::from_le_slice(&b);
        Self { pr: FixedMontyParams::new_vartime(Odd::new(m).unwrap()), p: m, w }
    }
}
impl Base for B {
    type E = M;
    fn width(&self) -> usize { self.w }
    fn prices(&self) -> (u64, u64, u64) { (6000, 9500, 1000000) }
    fn decode(&self, b: &[u8]) -> Option<M> { let mut x = [0u8; 32]; x[..b.len()].copy_from_slice(b); let v = U256::from_le_slice(&x); (v < self.p).then(|| M::new(&v, &self.pr)) }
    fn encode(&self, e: &M, out: &mut Vec<u8>) { let b = e.retrieve().to_le_bytes(); out.extend_from_slice(&b.as_ref()[..self.w]); }
    fn zero(&self) -> M { M::zero(&self.pr) }
    fn one(&self) -> M { M::one(&self.pr) }
    fn add(&self, a: &M, b: &M) -> M { a.add(b) }
    fn sub(&self, a: &M, b: &M) -> M { a.sub(b) }
    fn mul(&self, a: &M, b: &M) -> M { a.mul(b) }
    fn inv(&self, a: &M) -> Option<M> { a.invert_vartime().into_option() }
    fn reduce(&self, _b: &[u8]) -> M { unimplemented!("bench only") }
}
