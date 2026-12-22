import WordField.Generic.Defs
/-
Transcription of the vector operations of PR #5 on the generic path (F:669-821).  `*_run` is the part
after `decode_flat`; it works on decoded elements and is used for every base, packed or not.  The
wrappers `dot`, `batch_inv`, `bit_product`, `fold` add the operand checks for a base that is not
packed; `Generic/Bytes.lean` relates `decode_flat` to bytes.
`n.checked_mul(m)` is written `n * m`: on overflow Rust returns an error, and here no operand has
that many elements, so `shape` returns the error.
-/
namespace WordField.Generic.Tower
variable {E : Type} [Inhabited E] [DecidableEq E]

/-- `dot`, F:672-694, after parsing -/
def dot_run (T : Tower E) (packed : Bool) (ta tb : Nat) (av bv : Array E) (n m : Nat) : Res (Array E) := do
  let da := T.degree ta
  let db := T.degree tb
  let d := T.degree (if ta ≥ tb then ta else tb)
  if ta = 0 ∧ tb = 0 ∧ packed = false then
    loop m (Array.replicate m T.base.zero) fun r out => do
      let row ← slice av (r * n) n
      let acc ← loop n T.base.zero fun i acc => do
        return T.base.add acc (T.base.mul (← idx row i) (← idx bv i))
      put out r acc
  else
    let (out, _, _) ← loop m (Array.replicate (d * m) T.base.zero, Array.replicate d T.base.zero,
        Array.replicate (4 * d) T.base.zero) fun r st => loop n st fun i (out, prod, scratch) => do
      let x ← slice av ((r * n + i) * da) da
      let y ← slice bv (i * db) db
      let (prod, scratch) ← T.mul_mixed ta x tb y prod scratch
      return (← zipAt T.base.add out (r * d) d prod, prod, scratch)
    return out

def dot (T : Tower E) (a b : Array E) (n m : Nat) : Res (Array E) := do
  let ta ← T.decode_flat a (n * m)
  let tb ← T.decode_flat b n
  T.dot_run false ta tb a b n m

/-- `batch_inv`, F:703-723, after parsing -/
def batch_inv_run (T : Tower E) (t : Nat) (x w : Array E) (n : Nat) : Res (Array E) := do
  let d := T.degree t
  let zero := T.base.zero
  let pre ← splice (Array.replicate (d * n) zero) 0 (← slice x 0 d)
  let (pre, scratch) ← loop (n - 1) (pre, Array.replicate (4 * d) zero) fun i (pre, scratch) => do
    let (p, scratch) ← T.mul_into true t (← slice pre (i * d) d) (← slice x ((i + 1) * d) d)
      (← slice pre ((i + 1) * d) d) scratch
    return (← splice pre ((i + 1) * d) p, scratch)
  let (tmp, scratch) ← T.mul_into true t (← slice pre ((n - 1) * d) d) w (Array.replicate d zero) scratch
  if (← idx tmp 0) ≠ T.base.one ∨ (← slice tmp 1 (d - 1)).any (· ≠ zero) then .error .fail
  -- `for i in (1..n).rev()`: step `k` handles `i = n - 1 - k`
  let (out, inv, _, _) ← loop (n - 1) (Array.replicate (d * n) zero, w, tmp, scratch)
    fun k (out, inv, tmp, scratch) => do
      let i := n - 1 - k
      let (o, scratch) ← T.mul_into true t inv (← slice pre ((i - 1) * d) d) (← slice out (i * d) d) scratch
      let out ← splice out (i * d) o
      let (tmp, scratch) ← T.mul_into true t inv (← slice x (i * d) d) tmp scratch
      let inv ← cloneFrom inv tmp
      return (out, inv, tmp, scratch)
  splice out 0 inv

def batch_inv (T : Tower E) (v w : Array E) (n : Nat) : Res (Array E) := do
  if w.size * n ≠ v.size then .error .fail
  let t ← T.decode_flat v n
  let _ ← T.decode_flat w 1
  T.batch_inv_run t v w n

/-- `bit_product`, F:754-769, after parsing -/
def bit_product_run (T : Tower E) (ti tb : Nat) (iv bv : Array E) (q : UInt64) (lo n m : Nat) :
    Res (Array E) := do
  let di := T.degree ti
  let db := T.degree tb
  let t := if ti ≥ tb then ti else tb
  let d := T.degree t
  let zero := T.base.zero
  let (out, _, _) ← loop m (Array.replicate (d * m) zero, Array.replicate d zero, Array.replicate (4 * d) zero)
    fun r (out, tmp, scratch) => do
      let out ← splice out (r * d) (← slice iv (r * di) di)
      loop n (out, tmp, scratch) fun i (out, tmp, scratch) => do
        if (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1 then
          let (tmp, scratch) ← T.mul_mixed t (← slice out (r * d) d) tb (← slice bv ((r * n + i) * db) db)
            tmp scratch
          return (← splice out (r * d) tmp, tmp, scratch)
        else return (out, tmp, scratch)
  return out

def bit_product (T : Tower E) (init bases : Array E) (q : UInt64) (lo n m : Nat) : Res (Array E) := do
  if n = 0 ∨ m = 0 ∨ lo + n > 63 ∨ q >>> UInt64.ofNat (lo + n) ≠ 0 then .error .fail
  let ti ← T.decode_flat init m
  let tb ← T.decode_flat bases (n * m)
  T.bit_product_run ti tb init bases q lo n m

/-- F:802-812, one round.  `diff` and `sum` are copies of `e`, as in Rust. -/
def fold_round (T : Tower E) (t tt ta : Nat) (tw a : Array E) (len off : Nat)
    (st : Array E × Array E × Array E × Array E) : Res (Array E × Array E × Array E × Array E) :=
  let d := T.degree t
  let dt := T.degree tt
  loop (len / 2) st fun j (cur, p1, p2, scratch) => do
    let e ← slice cur (2 * j * d) d
    let o ← slice cur ((2 * j + 1) * d) d
    let diff ← zipAt T.base.sub e 0 d o
    let (p1, scratch) ← T.mul_mixed t diff tt (← slice tw ((off + j) * dt) dt) p1 scratch
    let (p2, scratch) ← T.mul_mixed t p1 ta a p2 scratch
    let sum ← zipAt T.base.add e 0 d o
    let sum ← zipAt T.base.add sum 0 d p2
    return (← splice cur (j * d) sum, p1, p2, scratch)

/-- F:801-819, the `while len > 1` loop -/
def fold_while (T : Tower E) (t tt ta : Nat) (tw a asq : Array E) (len off : Nat)
    (st : Array E × Array E × Array E × Array E) : Res (Array E) :=
  if _h : len > 1 then do
    let (cur, p1, p2, scratch) ← T.fold_round t tt ta tw a len off st
    let off := off + len / 2
    if len / 2 > 1 then
      let (asq, scratch) ← T.mul_into true ta a a asq scratch
      let a ← cloneFrom a asq
      T.fold_while t tt ta tw a asq (len / 2) off (cur, p1, p2, scratch)
    else T.fold_while t tt ta tw a asq (len / 2) off (cur, p1, p2, scratch)
  else return st.1
termination_by len
decreasing_by all_goals omega

/-- `fold`, F:788-820, after parsing -/
def fold_run (T : Tower E) (te tt ta : Nat) (vv tw a : Array E) (n : Nat) : Res (Array E) := do
  let t := max (max te tt) ta
  let d := T.degree t
  let de := T.degree te
  let da := T.degree ta
  let zero := T.base.zero
  let cur ← loop n (Array.replicate (d * n) zero) fun i cur => do
    splice cur (i * d) (← slice vv (i * de) de)
  let cur ← T.fold_while t tt ta tw a (Array.replicate da zero) n 0
    (cur, Array.replicate d zero, Array.replicate d zero, Array.replicate (4 * d) zero)
  slice cur 0 d

/-- F:773-787.  The byte comparison of F:783 is a comparison of elements here; encodings are unique. -/
def fold (T : Tower E) (values twiddles alpha expected : Array E) (pos : Nat) : Res (Array E) := do
  let w := expected.size
  let n := if w = 0 then 0 else values.size / w
  if w = 0 ∨ values.size % w ≠ 0 ∨ n < 2 ∨ ¬ Shape.isPow2 n then .error .fail
  if pos ≥ n then .error .fail
  let te ← T.decode_flat values n
  T.check expected
  if (← slice values (pos * w) w) ≠ expected then .error .fail
  let tt ← T.decode_flat twiddles (n - 1)
  let ta ← T.decode_flat alpha 1
  T.fold_run te tt ta values twiddles alpha n

end WordField.Generic.Tower
