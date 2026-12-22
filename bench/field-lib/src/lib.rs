#![allow(clippy::all)]
#[derive(Debug, Clone, PartialEq)]
pub enum TxScriptError { InvalidState(String) }
pub const MAX_SCRIPT_ELEMENT_SIZE: usize = 1_000_000;
#[allow(dead_code)] pub mod cur { pub mod field; }
#[allow(dead_code)] pub mod cb { pub mod field; }
#[allow(dead_code)] pub mod fx { pub mod field; }
#[allow(dead_code)] pub mod fx1 { pub mod field; }
#[allow(dead_code)] pub mod ml { pub mod field; }
#[repr(C)] pub struct Opaque { _p: [u8; 0] }
unsafe extern "C" {
    pub fn orc_new(p: *const u8, pl: usize, l: *const u8, ll: usize) -> *mut Opaque;
    pub fn orc_free(o: *mut Opaque);
    pub fn orc_op(o: *mut Opaque, op: i32, a: *const u8, da: i64, b: *const u8, db: i64, out: *mut u8) -> i32;
    pub fn orc_dot(o: *mut Opaque, a: *const u8, da: i64, b: *const u8, db: i64, n: i64, out: *mut u8) -> i32;
    pub fn orc_is_unit(o: *mut Opaque, a: *const u8, d: i64) -> i32;
    pub fn orc_is_prime(o: *mut Opaque) -> i32;
    pub fn orc_reduce(o: *mut Opaque, c: *const u8, n: usize, out: *mut u8);
    pub fn fqd_new(p: *const u8, pl: usize, rel: *const u8, k: i64, w: usize, two: i32) -> *mut Opaque;
    pub fn fqd_irred(f: *mut Opaque) -> i32;
    pub fn fqd_op(f: *mut Opaque, op: i32, a: *const u8, b: *const u8, out: *mut u8) -> i32;
    pub fn fqd_free(f: *mut Opaque);
    pub fn bug2892(n: u64, len: i64) -> i64;
    pub fn bug2892_fq(n: u64, d: i64) -> i64;
    pub fn q_init();
    pub fn qt_load(b: *const u8, n: i64) -> *mut Opaque; pub fn qt_free(v: *mut Opaque, n: i64);
    pub fn qt_mul_chain(r: *mut Opaque, b: *const Opaque, n: i64); pub fn qt_inv_chain(r: *mut Opaque, n: i64);
    pub fn qa_load(b: *const u8, n: i64) -> *mut Opaque; pub fn qa_reload(v: *mut Opaque, b: *const u8, n: i64);
    pub fn qa_store(b: *mut u8, v: *const Opaque, n: i64); pub fn qa_free(v: *mut Opaque, n: i64);
    pub fn qa_mul_chain(r: *mut Opaque, b: *const Opaque, n: i64); pub fn qa_inv_chain(r: *mut Opaque, n: i64);
    pub fn qa_dot(o: *mut u8, a: *const Opaque, b: *const Opaque, n: i64); pub fn qa_grdot(o: *mut u8, a: *const Opaque, b: *const Opaque, n: i64) -> i32;
    pub fn qa_op_bytes(op: i32, a: *const u8, b: *const u8, o: *mut u8); pub fn qa_dot_bytes(a: *const u8, b: *const u8, n: i64, o: *mut u8);
    pub fn qs_split(a: *const u8, n: i64, s: *mut u64); pub fn qs_dot(a: *const u64, b: *const u64, n: i64, o: *mut u8); pub fn qs_dot_bytes(a: *const u8, b: *const u8, n: i64, o: *mut u8);
    pub fn b_init(p: *const u8) -> i32; pub fn b_load(a: *const u8, n: i64) -> *mut Opaque; pub fn b_free(v: *mut Opaque, n: i64); pub fn b_get(o: *mut u8, x: *const Opaque);
    pub fn b_mul_chain(r: *mut Opaque, b: *const Opaque, n: i64); pub fn b_inv_chain(r: *mut Opaque, n: i64); pub fn b_dot(r: *mut Opaque, a: *const Opaque, b: *const Opaque, n: i64);
    pub fn m_mul_chain(r: *mut u64, b: *const u64, n: i64); pub fn m_inv_chain(r: *mut u64, n: i64) -> i32; pub fn m_dot(r: *mut u64, a: *const u64, b: *const u64, n: i64) -> i32;
}
