/-
Transcription of `crypto/txscript/src/field/word.rs` (referred to as W) and of the
parts of `crypto/txscript/src/field.rs` it uses (referred to as F).

One Lean definition per Rust function, same order of operations.

Conventions
* `u64`  is `UInt64` (`+ - *` wrap modulo 2^64, like `wrapping_*`), `u128` is `BitVec 128`.
* `usize` index arithmetic is `Nat`.  (All indices are below the length of a slice.)
* A slice is an `Array`.  Every index, slice or write goes through `idx`, `slice`, `put`,
  `splice`, which return `Err.panic` when Rust would panic on the bounds.
* `Err(TxScriptError)` is `Err.fail`.
* `for i in 0..n` is `loop n`.  An `out: &mut [u64]` parameter is an argument that is
  returned after the writes.
* Byte strings are represented by their little-endian 32-bit words (`Array UInt64`, entries
  below 2^32); `decode`/`check` keep their range test `v >= p`.
-/
namespace WordField

inductive Err where
  | panic
  | fail
  deriving Repr, DecidableEq

abbrev Res (α : Type) := Except Err α

/-- `a[i]` -/
def idx [Inhabited α] (a : Array α) (i : Nat) : Res α :=
  if i < a.size then .ok a[i]! else .error .panic

/-- `a[i] = v` -/
def put (a : Array α) (i : Nat) (v : α) : Res (Array α) :=
  if i < a.size then .ok (a.setIfInBounds i v) else .error .panic

/-- `&a[off..off + len]` -/
def slice (a : Array α) (off len : Nat) : Res (Array α) :=
  if off + len ≤ a.size then .ok (a.extract off (off + len)) else .error .panic

/-- `for i in 0..n { s = f(i, s)? }` -/
def loop (n : Nat) (s : σ) (f : Nat → σ → Res σ) : Res σ :=
  match n with
  | 0 => .ok s
  | n + 1 => (loop n s f).bind (f n)

/-- `a[off..off + v.len()].copy_from_slice(v)`, also the write-back of a `&mut` sub-slice -/
def splice [Inhabited α] (a : Array α) (off : Nat) (v : Array α) : Res (Array α) :=
  loop v.size a fun i a => put a (off + i) v[i]!

def u128 (x : UInt64) : BitVec 128 := x.toBitVec.setWidth 128
def lo64 (x : BitVec 128) : UInt64 := UInt64.ofBitVec (x.setWidth 64)

/-- W:6 -/
def MAX_DEGREE : Nat := 6

/-- W:7-11 -/
structure Modulus where
  p : UInt64
  m : UInt64
  r64 : UInt64
  deriving Repr

/-- F:202-206 `SmallP::new`, field `m`, together with W:85 -/
def Modulus.new (p : UInt64) : Modulus where
  p := p
  m := if p ≤ 4294967296 then lo64 ((1#128 <<< 64) / u128 p) else 0
  r64 := lo64 ((1#128 <<< 64) % u128 p)

namespace Modulus

/-- W:15-19 -/
def red (md : Modulus) (x : UInt64) : UInt64 :=
  let q := lo64 ((u128 x * u128 md.m) >>> 64)
  let r := x - q * md.p
  if r ≥ md.p then r - md.p else r

/-- W:22-25 -/
def red_wide (md : Modulus) (x : BitVec 128) : UInt64 :=
  let hi := md.red (lo64 (x >>> 64))
  md.red (hi * md.r64 + md.red (lo64 x))

/-- W:28-30 -/
def mul (md : Modulus) (a b : UInt64) : UInt64 := md.red (a * b)

/-- W:33-36 -/
def add (md : Modulus) (a b : UInt64) : UInt64 :=
  let s := a + b
  if s ≥ md.p then s - md.p else s

/-- W:39-41 -/
def sub (md : Modulus) (a b : UInt64) : UInt64 :=
  if a ≥ b then a - b else a + md.p - b

/-- W:45-48, the `while r1 != 0` loop.  `fuel` bounds the number of iterations (Lean functions
must terminate); `inv_spec` shows that it does not run out. -/
def euclid (fuel : Nat) (r0 r1 t0 t1 : Int64) : Res (Int64 × Int64) :=
  match fuel with
  | 0 => .error .panic
  | fuel + 1 =>
    if r1 ≠ 0 then
      let q := r0 / r1
      euclid fuel r1 (r0 - q * r1) t1 (t0 - q * t1)
    else .ok (r0, t0)

/-- W:43-50.  `Option` as in Rust; `i64::rem_euclid` is written with `Int.emod`. -/
def inv (md : Modulus) (a : UInt64) : Res (Option UInt64) := do
  let (r0, t0) ← euclid (md.p.toNat + 1) md.p.toInt64 a.toInt64 0 1
  return if r0 = 1 then some (UInt64.ofNat (t0.toInt % md.p.toInt64.toInt).toNat) else none

end Modulus

/-- W:54-59.  The const generics `K1`, `K2` are fields. -/
structure Shape where
  K1 : Nat
  K2 : Nat
  md : Modulus
  c1 : UInt64
  n2 : Array UInt64
  n2_base : Bool
  deriving Repr

/-- W:82-105 for an accepted `p`, with the constants `c1` and `n2` of the tower -/
def Shape.new (K1 K2 : Nat) (p c1 : UInt64) (n2 : Array UInt64) : Shape where
  K1 := K1
  K2 := K2
  md := Modulus.new p
  c1 := c1
  n2 := n2
  n2_base := (n2.extract 1 n2.size).all (· == 0)

namespace Shape

/-- W:160-166 -/
def deg (s : Shape) (t : Nat) : Nat :=
  match t with
  | 0 => 1
  | 1 => s.K1
  | _ => s.K1 * s.K2

/-- F:359-368 `Tower::level`, in words of 4 bytes -/
def level (s : Shape) (width : Nat) : Res Nat :=
  if s.K2 ≠ 1 ∧ width = s.K1 * s.K2 then .ok 2
  else if width = s.K1 then .ok 1
  else if width = 1 then .ok 0
  else .error .fail

/-- F:543-548 `Tower::shape`, in words of 4 bytes -/
def shape (s : Shape) (len count : Nat) : Res Nat :=
  if count = 0 ∨ len % count ≠ 0 then .error .fail else s.level (len / count)

/-- W:347-354 `check`, W:168-173 `decode` -/
def check (s : Shape) (ws : Array UInt64) : Res Unit :=
  if ws.any (· ≥ s.md.p) then .error .fail else .ok ()

/-- W:175-180 -/
def decode_flat (s : Shape) (ws : Array UInt64) (count : Nat) : Res Nat := do
  let lvl ← s.shape ws.size count
  s.check ws
  return lvl

/-- W:191-206 -/
def l1_mul (s : Shape) (a b out : Array UInt64) : Res (Array UInt64) := do
  let a ← slice a 0 s.K1
  let b ← slice b 0 s.K1
  let r ← loop s.K1 (Array.replicate 7 (0 : UInt64)) fun i r =>
    loop s.K1 r fun j r => do
      put r (i + j) ((← idx r (i + j)) + (← idx a i) * (← idx b j))
  loop s.K1 out fun k out => do
    let v ← idx r k
    let v ← if k + s.K1 < 2 * s.K1 - 1 then
        pure (v + s.c1 * s.md.red (← idx r (k + s.K1)))
      else pure v
    put out k (s.md.red v)

/-- W:209-217 -/
def n2_mul (s : Shape) (x out : Array UInt64) : Res (Array UInt64) :=
  if s.n2_base then
    loop s.K1 out fun i out => do
      put out i (s.md.mul (← idx x i) (← idx s.n2 0))
  else
    s.l1_mul s.n2 x out

/-- W:220-259, the `K2 == 2` branch.  (`K2 != 2` is only instantiated with `K2 = 1`, where
`mul` never reaches it because no operand has level 2.) -/
def l2_mul (s : Shape) (a b out : Array UInt64) : Res (Array UInt64) := do
  if s.K2 = 2 then
    let z := Array.replicate s.K1 (0 : UInt64)
    let t0 ← s.l1_mul (← slice a 0 s.K1) (← slice b 0 s.K1) z
    let t1 ← s.l1_mul (← slice a s.K1 s.K1) (← slice b s.K1 s.K1) z
    let sa ← loop s.K1 z fun i sa => do
      put sa i (s.md.add (← idx a i) (← idx a (s.K1 + i)))
    let sb ← loop s.K1 z fun i sb => do
      put sb i (s.md.add (← idx b i) (← idx b (s.K1 + i)))
    let t2 ← s.l1_mul sa sb z
    let nt ← s.n2_mul t1 z
    loop s.K1 out fun i out => do
      let out ← put out i (s.md.add (← idx t0 i) (← idx nt i))
      put out (s.K1 + i) (s.md.sub (s.md.sub (← idx t2 i) (← idx t0 i)) (← idx t1 i))
  else
    .error .panic

/-- W:262-279, after the swap of W:263 -/
def mul_ord (s : Shape) (th : Nat) (h : Array UInt64) (tl : Nat) (l out : Array UInt64) :
    Res (Array UInt64) :=
  match th, tl with
  | th, 0 => do
    let k ← idx l 0
    let _ ← slice out 0 (s.deg th)
    loop (min (s.deg th) h.size) out fun c out => do
      put out c (s.md.mul (← idx h c) k)
  | 1, 1 => s.l1_mul h l out
  | _, 1 =>
    loop s.K2 out fun c out => do
      let o ← slice out (c * s.K1) s.K1
      let o ← s.l1_mul (← slice h (c * s.K1) s.K1) l o
      splice out (c * s.K1) o
  | _, _ => s.l2_mul h l out

/-- W:262-279 -/
def mul (s : Shape) (tx : Nat) (x : Array UInt64) (ty : Nat) (y out : Array UInt64) :
    Res (Array UInt64) :=
  if tx ≥ ty then s.mul_ord tx x ty y out else s.mul_ord ty y tx x out

/-- `x.resize(d, 0)` -/
def resize (x : Array UInt64) (d : Nat) : Array UInt64 :=
  Array.ofFn (n := d) fun i => if i.val < x.size then x[i.val]! else 0

inductive Op where
  | add
  | sub
  | mul

/-- W:320-345 without the inverse -/
def apply (s : Shape) (op : Op) (a b : Array UInt64) : Res (Array UInt64) := do
  let ta ← s.level a.size
  s.check a
  let tb ← s.level b.size
  s.check b
  let t := max ta tb
  let d := max (s.deg ta) (s.deg tb)
  let x := resize a d
  let y := resize b d
  let z := Array.replicate d (0 : UInt64)
  match op with
  | .add => loop d z fun i o => do put o i (s.md.add (← idx x i) (← idx y i))
  | .sub => loop d z fun i o => do put o i (s.md.sub (← idx x i) (← idx y i))
  | .mul => s.mul t x t y z

/-- W:356-401 -/
def dot (s : Shape) (a b : Array UInt64) (n m : Nat) : Res (Array UInt64) := do
  let ta ← s.shape a.size (n * m)
  s.check a
  let tb ← s.shape b.size n
  s.check b
  let da := s.deg ta
  let db := s.deg tb
  let d := max da db
  let out := Array.replicate (d * m) (0 : UInt64)
  if tb = 0 ∨ ta = 0 then
    loop (out.size / d) out fun r out => do
      let (wide, narrow, wd) ←
        if tb = 0 then pure (← slice a (r * n * da) (n * da), b, da)
        else pure (b, ← slice a (r * n) n, db)
      let acc ← loop (min (wide.size / wd) narrow.size) (Array.replicate MAX_DEGREE (0 : BitVec 128))
        fun i acc => do
          let w ← slice wide (i * wd) wd
          let x ← idx narrow i
          loop (min MAX_DEGREE w.size) acc fun c acc => do
            put acc c ((← idx acc c) + u128 ((← idx w c) * x))
      loop (min d acc.size) out fun c out => do
        put out (r * d + c) (s.md.red_wide (← idx acc c))
  else
    loop (out.size / d) out fun r out => do
      let row ← slice a (r * n * da) (n * da)
      let acc ← loop (min (row.size / da) (b.size / db)) (Array.replicate MAX_DEGREE (0 : UInt64))
        fun i acc => do
          let prod ← s.mul ta (← slice row (i * da) da) tb (← slice b (i * db) db)
            (Array.replicate MAX_DEGREE 0)
          loop (min MAX_DEGREE d) acc fun c acc => do
            put acc c ((← idx acc c) + (← idx prod c))
      loop (min d acc.size) out fun c out => do
        put out (r * d + c) (s.md.red (← idx acc c))

/-- `v[..d]` padded to the `MAX_DEGREE` buffers of the Rust code -/
def zeros : Array UInt64 := Array.replicate MAX_DEGREE 0

/-- W:403-433 -/
def batch_inv (s : Shape) (v w : Array UInt64) (n : Nat) : Res (Array UInt64) := do
  if w.size * n ≠ v.size then .error .fail
  let t ← s.decode_flat v n
  let _ ← s.decode_flat w 1
  let d := s.deg t
  let prefix0 ← splice (Array.replicate (d * n) (0 : UInt64)) 0 (← slice v 0 d)
  let prev0 ← splice zeros 0 (← slice v 0 d)
  let (pre, _) ← loop (n - 1) (prefix0, prev0) fun i (pre, prev) => do
    let p ← slice pre ((i + 1) * d) d
    let p ← s.mul t (← slice prev 0 d) t (← slice v ((i + 1) * d) d) p
    return (← splice pre ((i + 1) * d) p, ← splice prev 0 p)
  let tmp ← s.mul t (← slice pre ((n - 1) * d) d) t w zeros
  if (← idx tmp 0) ≠ 1 ∨ (← slice tmp 1 (d - 1)).any (· ≠ 0) then .error .fail
  let inv0 ← splice zeros 0 w
  -- `for i in (1..n).rev()`: step `k` handles `i = n - 1 - k`
  let (out, inv, _) ← loop (n - 1) (Array.replicate (d * n) (0 : UInt64), inv0, tmp)
    fun k (out, inv, tmp) => do
      let i := n - 1 - k
      let o ← slice out (i * d) d
      let o ← s.mul t (← slice inv 0 d) t (← slice pre ((i - 1) * d) d) o
      let out ← splice out (i * d) o
      let tmp ← s.mul t (← slice inv 0 d) t (← slice v (i * d) d) tmp
      let inv ← splice inv 0 (← slice tmp 0 d)
      return (out, inv, tmp)
  splice out 0 (← slice inv 0 d)

/-- W:436-468 -/
def bit_product (s : Shape) (init bases : Array UInt64) (q : UInt64) (lo n m : Nat) :
    Res (Array UInt64) := do
  if n = 0 ∨ m = 0 ∨ lo + n > 63 ∨ q >>> UInt64.ofNat (lo + n) ≠ 0 then .error .fail
  let ti ← s.decode_flat init m
  let tb ← s.decode_flat bases (n * m)
  let di := s.deg ti
  let db := s.deg tb
  let t := max ti tb
  let d := s.deg t
  -- `sel` (W:457) is folded into the loop: step `i` does nothing when bit `lo + i` is 0
  let (out, _, _) ← loop m (Array.replicate (d * m) (0 : UInt64), zeros, zeros)
    fun r (out, acc, tmp) => do
      let acc ← loop d acc fun c acc => put acc c 0
      let acc ← splice acc 0 (← slice init (r * di) di)
      let (acc, tmp) ← loop n (acc, tmp) fun i (acc, tmp) => do
        if (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1 then
          let tmp ← s.mul t (← slice acc 0 d) tb (← slice bases ((r * n + i) * db) db) tmp
          return (← splice acc 0 (← slice tmp 0 d), tmp)
        else return (acc, tmp)
      return (← splice out (r * d) (← slice acc 0 d), acc, tmp)
  return out

/-- `usize::is_power_of_two` -/
def isPow2 (n : Nat) : Bool := n ≠ 0 ∧ 2 ^ n.log2 = n

/-- W:509-519, one round of the fold.  State: `cur`, `diff`, `p1`, `p2`. -/
def fold_round (s : Shape) (t tt ta : Nat) (tv a : Array UInt64) (len off : Nat)
    (cur : Array UInt64) : Res (Array UInt64) := do
  let d := s.deg t
  let dt := s.deg tt
  loop (len / 2) cur fun j cur => do
    let diff ← loop d zeros fun k diff => do
      put diff k (s.md.sub (← idx cur (2 * j * d + k)) (← idx cur ((2 * j + 1) * d + k)))
    let p1 ← s.mul t (← slice diff 0 d) tt (← slice tv ((off + j) * dt) dt) zeros
    let p2 ← s.mul t (← slice p1 0 d) ta a zeros
    loop d cur fun k cur => do
      let v := s.md.add (s.md.add (← idx cur (2 * j * d + k)) (← idx cur ((2 * j + 1) * d + k)))
        (← idx p2 k)
      put cur (j * d + k) v

/-- W:508-526, the `while len > 1` loop -/
def fold_while (s : Shape) (t tt ta : Nat) (tv : Array UInt64) (a : Array UInt64) (len off : Nat)
    (cur : Array UInt64) : Res (Array UInt64) :=
  if h : len > 1 then do
    let cur ← s.fold_round t tt ta tv a len off cur
    let off := off + len / 2
    let a ← if len / 2 > 1 then do
        let asq ← s.mul ta a ta a zeros
        slice asq 0 (s.deg ta)
      else pure a
    s.fold_while t tt ta tv a (len / 2) off cur
  else return cur
termination_by len
decreasing_by omega

/-- W:470-528 -/
def fold (s : Shape) (values twiddles alpha expected : Array UInt64) (pos : Nat) :
    Res (Array UInt64) := do
  let w := expected.size
  let n := if w = 0 then 0 else values.size / w
  if w = 0 ∨ values.size % w ≠ 0 ∨ n < 2 ∨ ¬ isPow2 n then .error .fail
  if pos ≥ n then .error .fail
  let te ← s.decode_flat values n
  let de := s.deg te
  s.check expected
  if (← slice values (pos * w) w) ≠ expected then .error .fail
  let tt ← s.decode_flat twiddles (n - 1)
  let ta ← s.decode_flat alpha 1
  let t := max (max te tt) ta
  let d := s.deg t
  let cur ← loop n (Array.replicate (d * n) (0 : UInt64)) fun i cur => do
    splice cur (i * d) (← slice values (i * de) de)
  let cur ← s.fold_while t tt ta twiddles alpha n 0 cur
  slice cur 0 d

end Shape
end WordField
