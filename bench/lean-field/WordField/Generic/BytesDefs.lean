import WordField.Generic.Defs
/-
Transcription of the byte formats: `Base::{width, decode, encode, reduce}` (F:209-318),
`Tower::{new, bytes, level, decode, encode}` (F:329-420) and `decode_flat` (F:613-629).
Byte strings are `List UInt8`.  `from_le_bytes`/`to_le_bytes` of the standard library and
`from_bytes_le`/`to_bytes_le` of num-bigint are `leVal` and `leBytes`.
-/
namespace WordField.Generic

/-- little-endian value -/
def leVal : List UInt8 → Nat
  | [] => 0
  | b :: bs => b.toNat + 256 * leVal bs

/-- the `n` low bytes of `v`, little endian -/
def leBytes : Nat → Nat → List UInt8
  | 0, _ => []
  | n + 1, v => UInt8.ofNat (v % 256) :: leBytes n (v / 256)

/-- `slice::chunks(w)` -/
def chunks {α : Type} (w : Nat) (l : List α) : List (List α) :=
  if _h : w = 0 ∨ l = [] then [] else l.take w :: chunks w (l.drop w)
termination_by l.length
decreasing_by
  have : 0 < l.length := List.length_pos_iff.2 fun e => _h (.inr e)
  rw [List.length_drop]; omega

/-- The byte format of a base. -/
structure Codec (E : Type) where
  width : Nat
  packed : Bool
  decode : List UInt8 → Option E
  encode : E → List UInt8

/-- F:204, `((64 - (p - 1).leading_zeros()) as usize).div_ceil(8).max(1)`; also F:281-283 -/
def widthOf (p : Nat) : Nat := max 1 (((if p - 1 = 0 then 0 else (p - 1).log2 + 1) + 7) / 8)

/-- F:223-232.  The slice copy `buf[..len]` needs `len <= 8`; chunks have length `w <= 8`. -/
def smallDecode (p : UInt64) (bytes : List UInt8) : Option UInt64 :=
  if bytes.length = 4 then
    let v := UInt64.ofNat (leVal bytes)
    if v < p then some v else none
  else
    let buf := bytes ++ List.replicate (8 - bytes.length) 0
    let v := UInt64.ofNat (leVal buf)
    if v < p then some v else none

/-- `Base for SmallP`.  (#1195 has the same format without the 4-byte case.) -/
def smallCodec (p : UInt64) : Codec UInt64 where
  width := widthOf p.toNat
  packed := p == 2
  decode := smallDecode p
  encode e := (leBytes 8 e.toNat).take (widthOf p.toNat)

/-- `Base for BigUint`, F:279-296.  `to_bytes_le` returns the bytes without leading zeros. -/
def bigCodec (p : Nat) : Codec Nat where
  width := widthOf p
  packed := false
  decode bytes := let v := leVal bytes; if v < p then some v else none
  encode e :=
    let bytes := leBytes (max 1 (widthOf (e + 1))) e
    bytes.take (widthOf p) ++ List.replicate (widthOf p - bytes.length) 0

/-- F:268-276 `reduce` (the `BigUint` version F:315-317 is `leVal bytes % p`) -/
def smallReduce (p : UInt64) (bytes : List UInt8) : UInt64 :=
  if bytes.length ≤ 16 then
    let buf := bytes ++ List.replicate (16 - bytes.length) 0
    lo64 (BitVec.ofNat 128 (leVal buf) % u128 p)
  else UInt64.ofNat (leVal bytes % p.toNat)

/-- `(bytes[i / 8] >> (i % 8)) & 1 == 1` -/
def bitAt (bytes : List UInt8) (i : Nat) : Bool := (bytes[i / 8]! >>> UInt8.ofNat (i % 8)) &&& 1 == 1

namespace Tower
variable {E : Type} [Inhabited E] [DecidableEq E]

/-- F:397-408 -/
def decode (T : Tower E) (C : Codec E) (bytes : List UInt8) (degree : Nat) : Res (Array E) :=
  if C.packed then
    if (List.range (bytes.length * 8)).all fun i => i < degree || !bitAt bytes i then
      .ok (Array.ofFn (n := degree) fun i => if bitAt bytes i.val then T.base.one else T.base.zero)
    else .error .fail
  else match (chunks C.width bytes).mapM C.decode with
    | some l => .ok l.toArray
    | none => .error .fail

/-- F:410-420 -/
def encode (T : Tower E) (C : Codec E) (e : Array E) : List UInt8 :=
  if C.packed then
    (List.range e.size).foldl (fun bytes i =>
        if e[i]! ≠ T.base.zero then bytes.set (i / 8) (bytes[i / 8]! ||| (1 <<< UInt8.ofNat (i % 8))) else bytes)
      (List.replicate ((e.size + 7) / 8) 0)
  else e.toList.flatMap C.encode

/-- F:352-357 (saturation needs a degree near 2^64, longer than any byte string) -/
def bytes (_ : Tower E) (C : Codec E) (degree : Nat) : Nat :=
  if C.packed then (degree + 7) / 8 else degree * C.width

/-- F:359-368, on byte lengths -/
def levelB (T : Tower E) (C : Codec E) (width : Nat) : Res Nat :=
  match (List.range (T.levels.size + 1)).foldl
      (fun found t => if T.bytes C (T.degree t) = width then some t else found) none with
  | some t => .ok t
  | none => .error .fail

/-- F:613-629 for a base that is not packed -/
def decode_flatB (T : Tower E) (C : Codec E) (b : List UInt8) (count : Nat) : Res (Nat × Array E) := do
  if count = 0 ∨ b.length % count ≠ 0 then .error .fail
  let t ← T.levelB C (b.length / count)
  match (chunks C.width b).mapM C.decode with
  | some l => .ok (t, l.toArray)
  | none => .error .fail

/-- The loop of `Tower::new`, F:332-348.  `degree` is `T.degree T.levels.size`. -/
def new (C : Codec E) (T : Tower E) (degree : Nat) (desc : List UInt8) : Res (Tower E) :=
  match desc with
  | [] => .ok T
  | kb :: rest =>
    let k := kb.toNat
    let next := degree * k
    if next ≥ 2 ^ 64 then .error .fail
    else
      let len := T.bytes C next
      if k < 2 ∨ rest.length < len then .error .fail
      else match T.decode C (rest.take len) next with
        | .error e => .error e
        | .ok r =>
          let terms := (List.range k).filterMap fun i =>
            let c := r.extract (i * degree) (i * degree + degree)
            if c.any (· ≠ T.base.zero) then some (i, c) else none
          new C { T with levels := T.levels.push (k, terms.toArray) } next (rest.drop len)
termination_by desc.length
decreasing_by simp only [List.length_drop, List.length_cons]; omega

end Tower
end WordField.Generic
