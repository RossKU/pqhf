use malachite_base::num::{arithmetic::traits::ModInverse, basic::traits::{One, Zero}};
use malachite_nz::natural::Natural as N;
pub struct B { p: N, w: usize, limbs: u64 }
fn from_le(b: &[u8]) -> N { N::from_owned_limbs_asc(b.chunks(8).map(|c| { let mut x = [0u8; 8]; x[..c.len()].copy_from_slice(c); u64::from_le_bytes(x) }).collect()) }
impl B { pub fn make(p: BigUint) -> Self { Self { w: ((&p - 1u8).bits() as usize).div_ceil(8), limbs: p.bits().div_ceil(64) + 1, p: from_le(&p.to_bytes_le()) } } }
impl Base for B {
    type E = N;
    fn width(&self) -> usize { self.w }
    fn prices(&self) -> (u64, u64, u64) { let l = self.limbs; (5500 + 100 * l, 8000 + 60 * l * l, 8000 * l * l * l) }
    fn decode(&self, b: &[u8]) -> Option<N> { let v = from_le(b); (v < self.p).then_some(v) }
    fn encode(&self, e: &N, out: &mut Vec<u8>) { let s = out.len(); for l in e.to_limbs_asc() { out.extend_from_slice(&l.to_le_bytes()); } out.resize(s + self.w, 0); }
    fn zero(&self) -> N { N::ZERO }
    fn one(&self) -> N { N::ONE }
    fn add(&self, a: &N, b: &N) -> N { let s = a + b; if s >= self.p { s - &self.p } else { s } }
    fn sub(&self, a: &N, b: &N) -> N { if a >= b { a - b } else { a + &self.p - b } }
    fn mul(&self, a: &N, b: &N) -> N { a * b % &self.p }
    fn inv(&self, a: &N) -> Option<N> { if *a == N::ZERO { return None; } a.mod_inverse(&self.p) }
    fn reduce(&self, b: &[u8]) -> N { from_le(b) % &self.p }
}
