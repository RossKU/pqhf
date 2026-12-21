"""Adds operation counters to the vendored Plonky3 crates (p3-field, p3-koala-bear,
p3-poseidon2 0.4.3-succinct) and phase marks to SP1's verifier, for the Kaspa opcode
benchmark. Run from the SP1 checkout: python3 instrument.py <vendor dir>."""
import re, sys, os

vendor = sys.argv[1]

def edit(path, pairs):
    s = open(path, encoding='utf-8').read()
    for old, new in pairs:
        assert s.count(old) == 1, (path, old[:70], s.count(old))
        s = s.replace(old, new)
    open(path, 'w', encoding='utf-8').write(s)

COUNT_MOD = r'''
/// Operation counters for the Kaspa opcode benchmark: per verifier phase (global) and kind.
/// Work inside a composite operation (an extension-field operation, an inversion, a
/// Poseidon2 permutation) counts once, as that operation.
pub mod bench_count {
    extern crate std;
    use core::cell::Cell;
    use core::sync::atomic::{AtomicU64, AtomicUsize, Ordering::Relaxed};
    use std::sync::Mutex;
    use std::vec::Vec;

    pub const KINDS: [&str; 9] = ["F*F", "F+F", "F inv", "EF*EF", "EF*F", "EF+EF", "EF+F", "EF inv", "poseidon2"];
    pub const F_MUL: usize = 0;
    pub const F_ADD: usize = 1;
    pub const F_INV: usize = 2;
    pub const EF_MUL: usize = 3;
    pub const EF_MUL_F: usize = 4;
    pub const EF_ADD: usize = 5;
    pub const EF_ADD_F: usize = 6;
    pub const EF_INV: usize = 7;
    pub const POSEIDON2: usize = 8;
    const PHASES: usize = 48;
    static COUNTS: [[AtomicU64; 9]; PHASES] = [const { [const { AtomicU64::new(0) }; 9] }; PHASES];
    static PHASE: AtomicUsize = AtomicUsize::new(0);
    static NAMES: Mutex<Vec<&'static str>> = Mutex::new(Vec::new());
    std::thread_local! {
        static DEPTH: Cell<u32> = const { Cell::new(0) };
    }

    #[inline]
    pub fn bump_n(kind: usize, n: u64) {
        if DEPTH.with(|d| d.get()) == 0 {
            COUNTS[PHASE.load(Relaxed)][kind].fetch_add(n, Relaxed);
        }
    }

    #[inline]
    pub fn bump(kind: usize) {
        bump_n(kind, 1)
    }

    pub struct Guard;

    impl Drop for Guard {
        #[inline]
        fn drop(&mut self) {
            DEPTH.with(|d| d.set(d.get() - 1));
        }
    }

    /// Counts one `kind` and keeps the work inside the guard's lifetime from being counted.
    #[inline]
    pub fn enter(kind: usize) -> Guard {
        bump(kind);
        DEPTH.with(|d| d.set(d.get() + 1));
        Guard
    }

    pub fn phase(name: &'static str) {
        let mut names = NAMES.lock().unwrap();
        if names.is_empty() {
            names.push("start");
        }
        let i = match names.iter().position(|n| *n == name) {
            Some(i) => i,
            None => {
                names.push(name);
                names.len() - 1
            }
        };
        PHASE.store(i, Relaxed);
    }

    pub fn reset() {
        for row in COUNTS.iter() {
            for c in row.iter() {
                c.store(0, Relaxed);
            }
        }
        phase("start");
    }

    static STASH: Mutex<Vec<(&'static str, &'static str, std::string::String)>> = Mutex::new(Vec::new());

    /// Keeps a value the verifier computed (as its Debug text), with the current phase.
    pub fn stash(name: &'static str, value: std::string::String) {
        let phase = NAMES.lock().unwrap().get(PHASE.load(Relaxed)).copied().unwrap_or("start");
        STASH.lock().unwrap().push((phase, name, value));
    }

    pub fn take_stash() -> Vec<(&'static str, &'static str, std::string::String)> {
        core::mem::take(&mut *STASH.lock().unwrap())
    }

    pub fn report() -> Vec<(&'static str, [u64; 9])> {
        let names = NAMES.lock().unwrap();
        names.iter().enumerate().map(|(i, n)| (*n, core::array::from_fn(|k| COUNTS[i][k].load(Relaxed)))).collect()
    }
}
'''

# p3-field: the counter module, and the extension field's operations
f = os.path.join(vendor, 'p3-field-0.4.3-succinct/src/lib.rs')
s = open(f, encoding='utf-8').read()
s = s.replace('extern crate alloc;\n', 'extern crate alloc;\n' + COUNT_MOD, 1)
open(f, 'w', encoding='utf-8').write(s)

be = os.path.join(vendor, 'p3-field-0.4.3-succinct/src/extension/binomial_extension.rs')
s = open(be, encoding='utf-8').read()
def guard_fn(s, header, kind):
    i = s.index(header)
    j = s.index('{', i + len(header) - 1) if not header.endswith('{') else i + len(header) - 1
    return s[:j + 1] + '\n        let _g = crate::bench_count::enter(crate::bench_count::%s);' % kind + s[j + 1:]
for impl, fn, kind in [
    ('impl<AF, const D: usize> Add for BinomialExtensionField<AF, D>', 'fn add(self, rhs: Self) -> Self {', 'EF_ADD'),
    ('impl<AF, const D: usize> Add<AF> for BinomialExtensionField<AF, D>', 'fn add(self, rhs: AF) -> Self {', 'EF_ADD_F'),
    ('impl<AF, const D: usize> Sub for BinomialExtensionField<AF, D>', 'fn sub(self, rhs: Self) -> Self {', 'EF_ADD'),
    ('impl<AF, const D: usize> Sub<AF> for BinomialExtensionField<AF, D>', 'fn sub(self, rhs: AF) -> Self {', 'EF_ADD_F'),
    ('impl<AF, const D: usize> Neg for BinomialExtensionField<AF, D>', 'fn neg(self) -> Self {', 'EF_ADD'),
    ('impl<AF, const D: usize> Mul for BinomialExtensionField<AF, D>', 'fn mul(self, rhs: Self) -> Self {', 'EF_MUL'),
    ('impl<AF, const D: usize> Mul<AF> for BinomialExtensionField<AF, D>', 'fn mul(self, rhs: AF) -> Self {', 'EF_MUL_F'),
    ('impl<F: BinomiallyExtendable<D>, const D: usize> Field for BinomialExtensionField<F, D>', 'fn try_inverse(&self) -> Option<Self> {', 'EF_INV'),
]:
    i = s.index(impl)
    j = s.index(fn, i)
    k = j + len(fn)
    s = s[:k] + '\n        let _g = crate::bench_count::enter(crate::bench_count::%s);' % kind + s[k:]
open(be, 'w', encoding='utf-8').write(s)

# p3-koala-bear: base-field operations
kb = os.path.join(vendor, 'p3-koala-bear-0.4.3-succinct/src/koala_bear.rs')
s = open(kb, encoding='utf-8').read()
for impl, fn, kind in [
    ('impl Add for KoalaBear', 'fn add(self, rhs: Self) -> Self {', 'F_ADD'),
    ('impl Sub for KoalaBear', 'fn sub(self, rhs: Self) -> Self {', 'F_ADD'),
    ('impl Mul for KoalaBear', 'fn mul(self, rhs: Self) -> Self {', 'F_MUL'),
]:
    i = s.index(impl)
    j = s.index(fn, i)
    k = j + len(fn)
    s = s[:k] + '\n        p3_field::bench_count::bump(p3_field::bench_count::%s);' % kind + s[k:]
i = s.index('fn try_inverse(&self) -> Option<Self> {')
k = i + len('fn try_inverse(&self) -> Option<Self> {')
s = s[:k] + '\n        let _g = p3_field::bench_count::enter(p3_field::bench_count::F_INV);' + s[k:]
old = '''        let sum = iter.map(|x| (x.value as u64)).sum::<u64>();'''
new = '''        let mut terms = 0u64;
        let sum = iter.map(|x| { terms += 1; x.value as u64 }).sum::<u64>();
        p3_field::bench_count::bump_n(p3_field::bench_count::F_ADD, terms.saturating_sub(1));'''
assert s.count(old) == 1
s = s.replace(old, new)
open(kb, 'w', encoding='utf-8').write(s)

# p3-poseidon2: one count per permutation
p2 = os.path.join(vendor, 'p3-poseidon2-0.4.3-succinct/src/lib.rs')
s = open(p2, encoding='utf-8').read()
old = '''    fn permute_mut(&self, state: &mut [AF; WIDTH]) {
        // The initial linear layer.'''
new = '''    fn permute_mut(&self, state: &mut [AF; WIDTH]) {
        let _g = p3_field::bench_count::enter(p3_field::bench_count::POSEIDON2);
        // The initial linear layer.'''
assert s.count(old) == 1
s = s.replace(old, new)
open(p2, 'w', encoding='utf-8').write(s)
print('vendored crates instrumented')
