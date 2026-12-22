//! Prints test vectors computed by the unmodified functions of `field.rs` / `field/word.rs`.
//! `gen.sh` copies the files into `src/` and appends `probe.rs` and `probe_generic.rs` as child
//! modules, because `Modulus` and `Shape` are private.
#[derive(Debug, Clone, PartialEq)]
pub enum TxScriptError {
    InvalidState(String),
}
pub const MAX_SCRIPT_ELEMENT_SIZE: usize = 1_000_000;
mod field;
#[cfg(feature = "old")]
mod field_1195;

pub struct Rng(pub u64);
impl Rng {
    pub fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^ (z >> 31)
    }
    pub fn below(&mut self, n: u64) -> u64 {
        self.next() % n
    }
}
pub fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

type Old = Box<dyn Fn(usize, &[u8], &[u8]) -> Result<Vec<u8>, TxScriptError>>;

/// add, sub, mul of the #1195 version, if its `field.rs` was given to `gen.sh`
#[cfg(feature = "old")]
pub fn old(p: &[u8], levels: &[u8]) -> Option<Old> {
    use field_1195::{Field, FieldOp};
    let f = Field::define(p, levels).unwrap();
    Some(Box::new(move |i, a, b| f.apply([FieldOp::Add, FieldOp::Sub, FieldOp::Mul][i], a, b)))
}
#[cfg(not(feature = "old"))]
pub fn old(_: &[u8], _: &[u8]) -> Option<Old> {
    None
}

fn main() {
    std::panic::set_hook(Box::new(|_| {}));
    match std::env::args().nth(1).as_deref() {
        Some("generic") => field::generic_probe::run(),
        _ => field::run_probe(),
    }
}
