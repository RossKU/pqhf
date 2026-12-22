import WordField.Defs
/-
Transcription of the generic path of `crypto/txscript/src/field.rs` (referred to as F).
The conventions are those of `WordField/Defs.lean`.  `trait Base` is a structure of functions.
Where PR #5 differs from #1195 (commit 68f1444b), both versions are given.

Elements are handled after decoding: operands are arrays of base elements, `valid` is the range
test of `Base::decode`.  The byte formats are in `Generic/Bytes.lean`.
-/
namespace WordField.Generic

/-- F:176-192, the arithmetic part of `trait Base` -/
structure Base (E : Type) where
  zero : E
  one : E
  add : E → E → E
  sub : E → E → E
  mul : E → E → E
  valid : E → Bool

/-- F:242-245 (same in #1195) -/
def smallAdd (p a b : UInt64) : UInt64 :=
  let s := a + b
  let carry := a.toNat + b.toNat ≥ 2 ^ 64
  if carry ∨ s ≥ p then s - p else s

/-- F:246-248 (same in #1195).  The operators are the checked ones; `smallSub_ok` shows that they
do not overflow. -/
def smallSub (p a b : UInt64) : UInt64 := if a ≥ b then a - b else a + (p - b)

/-- `(a as u128 * b as u128 % p as u128) as u64` -/
def mulWide (p a b : UInt64) : UInt64 := lo64 (u128 a * u128 b % u128 p)

/-- F:249-259, PR #5: Barrett when `m != 0` -/
def smallMul (p m a b : UInt64) : UInt64 :=
  if m = 0 then mulWide p a b
  else
    let x := a * b
    let q := lo64 ((u128 x * u128 m) >>> 64)
    let r := x - q * p
    if r ≥ p then r - p else r

/-- #1195: `true => a * b % self, false => u128` -/
def smallMul1195 (p a b : UInt64) : UInt64 :=
  if p ≤ 4294967296 then a * b % p else mulWide p a b

/-- `SmallP` (PR #5), with `m` from `SmallP::new` (F:202-206) -/
def smallP (p : UInt64) : Base UInt64 where
  zero := 0
  one := 1
  add := smallAdd p
  sub := smallSub p
  mul := smallMul p (Modulus.new p).m
  valid v := v < p

/-- `impl Base for u64` (#1195) -/
def small1195 (p : UInt64) : Base UInt64 where
  zero := 0
  one := 1
  add := smallAdd p
  sub := smallSub p
  mul := smallMul1195 p
  valid v := v < p

/-- `impl Base for BigUint` (F:279-318, same in #1195).  ASSUMPTION: `+ - * %` and `<` of
num-bigint are the operations of the natural numbers. -/
def bigP (p : Nat) : Base Nat where
  zero := 0
  one := 1
  add a b := (a + b) % p
  sub a b := (a + p - b) % p
  mul a b := a * b % p
  valid v := v < p

/-- F:321-327.  `levels[t] = (k, terms)`, `terms = [(i, c)]` for `X^k = sum c X^i`. -/
structure Tower (E : Type) where
  base : Base E
  levels : Array (Nat × Array (Nat × Array E))

instance : Inhabited (Tower UInt64) := ⟨⟨smallP 2, #[]⟩⟩

namespace Tower
variable {E : Type} [Inhabited E]

/-- `out.clone_from_slice(v)` -/
def cloneFrom (out v : Array E) : Res (Array E) := if out.size = v.size then .ok v else .error .panic

/-- `a[off..off+n].iter_mut().zip(b).for_each(|(a, b)| *a = f(a, b))` with `n <= b.len()` -/
def zipAt (f : E → E → E) (a : Array E) (off n : Nat) (b : Array E) : Res (Array E) :=
  loop n a fun c a => do put a (off + c) (f (← idx a (off + c)) (← idx b c))

/-- F:449-491.  `short = true` is PR #5; `short = false` is #1195, which has no `t == 1` case.
The scratch buffer is returned because the caller reuses it. -/
def mul_into (T : Tower E) (short : Bool) (t : Nat) (x y out scratch : Array E) :
    Res (Array E × Array E) :=
  match t with
  | 0 => do
    let out ← put out 0 (T.base.mul (← idx x 0) (← idx y 0))
    return (out, scratch)
  | t + 1 => do
    let (k, terms) ← idx T.levels t
    if short = true ∧ t = 0 then
      let r ← slice scratch 0 (2 * k - 1)
      let r ← loop (2 * k - 1) r fun c r => put r c T.base.zero
      let r ← loop k r fun i r => loop k r fun j r => do
        let p := T.base.mul (← idx x i) (← idx y j)
        put r (i + j) (T.base.add (← idx r (i + j)) p)
      -- `for m in (k..2 * k - 1).rev()`
      let r ← loop (k - 1) r fun q r => do
        let m := 2 * k - 2 - q
        loop terms.size r fun l r => do
          let (i, c) ← idx terms l
          let p := T.base.mul (← idx c 0) (← idx r m)
          put r (m - k + i) (T.base.add (← idx r (m - k + i)) p)
      let out ← cloneFrom out (← slice r 0 k)
      return (out, ← splice scratch 0 r)
    else
      let s := x.size / k
      let r ← slice scratch 0 ((2 * k - 1) * s)
      let rest ← slice scratch ((2 * k - 1) * s) (scratch.size - (2 * k - 1) * s)
      let tmp ← slice rest 0 s
      let rest ← slice rest s (rest.size - s)
      let r ← loop r.size r fun c r => put r c T.base.zero
      let (r, tmp, rest) ← loop k (r, tmp, rest) fun i st => loop k st fun j (r, tmp, rest) => do
        let (tmp, rest) ← T.mul_into short t (← slice x (i * s) s) (← slice y (j * s) s) tmp rest
        return (← zipAt T.base.add r ((i + j) * s) s tmp, tmp, rest)
      let (r, tmp, rest) ← loop (k - 1) (r, tmp, rest) fun q st => do
        let m := 2 * k - 2 - q
        loop terms.size st fun l (r, tmp, rest) => do
          let (i, c) ← idx terms l
          let (tmp, rest) ← T.mul_into short t c (← slice r (m * s) s) tmp rest
          return (← zipAt T.base.add r ((m - k + i) * s) s tmp, tmp, rest)
      let out ← cloneFrom out (← slice r 0 (k * s))
      return (out, r ++ tmp ++ rest)

/-- F:443-447 -/
def mul (T : Tower E) (short : Bool) (t : Nat) (x y : Array E) : Res (Array E) := do
  let (out, _) ← T.mul_into short t x y (Array.replicate x.size T.base.zero)
    (Array.replicate (4 * x.size) T.base.zero)
  return out

/-- F:527-529 -/
def degree (T : Tower E) (t : Nat) : Nat :=
  match t with
  | 0 => 1
  | t + 1 => T.levels[t]!.1 * T.degree t

/-- F:643-659 -/
def mul_mixed (T : Tower E) (tx : Nat) (x : Array E) (ty : Nat) (y out scratch : Array E) :
    Res (Array E × Array E) :=
  let go (th : Nat) (h : Array E) (tl : Nat) (l : Array E) : Res (Array E × Array E) := do
    if th = tl then T.mul_into true th h l out scratch
    else if tl = 0 then
      let out ← loop (min out.size h.size) out fun c out => do put out c (T.base.mul (← idx h c) (← idx l 0))
      return (out, scratch)
    else
      let dl := l.size
      loop (min (out.size / dl) (h.size / dl)) (out, scratch) fun i (out, scratch) => do
        let (o, scratch) ← T.mul_into true tl (← slice h (i * dl) dl) l (← slice out (i * dl) dl) scratch
        return (← splice out (i * dl) o, scratch)
  if tx ≥ ty then go tx x ty y else go ty y tx x

/-- F:359-368 `level`, for a base that is not packed (`p != 2`), in base elements instead of
bytes.  The last matching level wins, as in Rust. -/
def level (T : Tower E) (width : Nat) : Res Nat :=
  match (List.range (T.levels.size + 1)).foldl (fun found t => if T.degree t = width then some t else found) none with
  | some t => .ok t
  | none => .error .fail

/-- The range test of F:405-407, 622-626 (`decode` returns `None` for a non-canonical element) -/
def check (T : Tower E) (a : Array E) : Res Unit :=
  if a.all T.base.valid then .ok () else .error .fail

/-- F:543-548 -/
def shape (T : Tower E) (len count : Nat) : Res Nat :=
  if count = 0 ∨ len % count ≠ 0 then .error .fail else T.level (len / count)

/-- F:613-629 -/
def decode_flat (T : Tower E) (a : Array E) (count : Nat) : Res Nat := do
  let t ← T.shape a.size count
  T.check a
  return t

/-- `x.resize(d, zero)` -/
def resize (T : Tower E) (x : Array E) (d : Nat) : Array E :=
  Array.ofFn (n := d) fun i => if i.val < x.size then x[i.val]! else T.base.zero

/-- F:422-441 without the inverse (same in #1195 with `short = false`) -/
def apply (T : Tower E) (short : Bool) (op : Shape.Op) (a b : Array E) : Res (Array E) := do
  let ta ← T.level a.size
  T.check a
  let tb ← T.level b.size
  let (t, n) := (max ta tb, max (T.degree ta) (T.degree tb))
  T.check b
  let x := T.resize a n
  let y := T.resize b n
  let z := Array.replicate n T.base.zero
  match op with
  | .add => loop n z fun i o => do put o i (T.base.add (← idx x i) (← idx y i))
  | .sub => loop n z fun i o => do put o i (T.base.sub (← idx x i) (← idx y i))
  | .mul => T.mul short t x y

end Tower
end WordField.Generic
