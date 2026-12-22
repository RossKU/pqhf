import WordField
/-! Evaluates the Lean definitions on vectors computed by the Rust code.
Usage: `lake env lean --run Check.lean vectors.txt` (31-bit layer) and the same with `vectors_generic.txt`. -/
open WordField

def nat (s : String) : Nat := s.toNat!
def u (s : String) : UInt64 := UInt64.ofNat (nat s)
def ws (s : String) : Array UInt64 :=
  if s == "" then #[] else (s.splitOn ",").toArray.map u
def shw (a : Array UInt64) : String := ",".intercalate (a.toList.map toString)
def shr : Res (Array UInt64) → String
  | .ok a => shw a
  | .error .fail => "E"
  | .error .panic => "P"

def run (name : String) (s : Shape) (a : List String) : Option String :=
  match name, a with
  | "new", [] => some s!"{s.md.m},{s.md.r64},{if s.n2_base then 1 else 0}"
  | "red", [x] => some (toString (s.md.red (u x)))
  | "redw", [x] => some (toString (s.md.red_wide (BitVec.ofNat 128 (nat x))))
  | "bmul", [x, y] => some (toString (s.md.mul (u x) (u y)))
  | "badd", [x, y] => some (toString (s.md.add (u x) (u y)))
  | "bsub", [x, y] => some (toString (s.md.sub (u x) (u y)))
  | "binv", [x] => some (match s.md.inv (u x) with
      | .ok (some v) => toString v | .ok none => "N" | .error _ => "P")
  | "l1", [x, y] => some (shr (s.l1_mul (ws x) (ws y) (Array.replicate 6 7)))
  | "n2", [x] => some (shr (s.n2_mul (ws x) (Array.replicate 6 9)))
  | "mul", [tx, x, ty, y, o] => some (shr (s.mul (nat tx) (ws x) (nat ty) (ws y) (ws o)))
  | "add", [x, y] => some (shr (s.apply .add (ws x) (ws y)))
  | "sub", [x, y] => some (shr (s.apply .sub (ws x) (ws y)))
  | "fmul", [x, y] => some (shr (s.apply .mul (ws x) (ws y)))
  | "dot", [x, y, n, m] => some (shr (s.dot (ws x) (ws y) (nat n) (nat m)))
  | "bitp", [x, y, q, lo, n, m] => some (shr (s.bit_product (ws x) (ws y) (u q) (nat lo) (nat n) (nat m)))
  | "fold", [v, tw, al, e, pos] => some (shr (s.fold (ws v) (ws tw) (ws al) (ws e) (nat pos)))
  | "binv2", [v, w, n] => some (shr (s.batch_inv (ws v) (ws w) (nat n)))
  | _, _ => none

/-! ### Generic layer: byte strings in, byte strings out -/
namespace G
open WordField.Generic

def hexd (c : Char) : UInt8 := UInt8.ofNat (if c.isDigit then c.toNat - 48 else c.toNat - 87)
def unhex (s : String) : List UInt8 :=
  let rec go : List Char → List UInt8
    | a :: b :: r => (hexd a * 16 + hexd b) :: go r
    | _ => []
  go s.toList
def digit (n : Nat) : Char := Char.ofNat (if n < 10 then 48 + n else 87 + n)
def hex (l : List UInt8) : String := String.ofList (l.flatMap fun b => [digit (b.toNat / 16), digit (b.toNat % 16)])
def show_ : Res (List UInt8) → String
  | .ok a => hex a
  | .error .fail => "E"
  | .error .panic => "P"

variable {E : Type} [Inhabited E] [DecidableEq E]

/-- `decode_flat`, both formats -/
def dec (C : Codec E) (T : Tower E) (b : List UInt8) (n : Nat) : Res (Nat × Array E) := do
  if C.packed then
    if n = 0 ∨ b.length % n ≠ 0 then .error .fail
    let t ← T.levelB C (b.length / n)
    let rows ← (chunks (b.length / n) b).mapM fun c => T.decode C c (T.degree t)
    return (t, rows.foldl (· ++ ·) #[])
  else T.decode_flatB C b n

/-- `encode_flat` -/
def enc (C : Codec E) (T : Tower E) (d : Nat) (a : Array E) : List UInt8 :=
  if C.packed then (chunks d a.toList).flatMap fun c => T.encode C c.toArray else T.encode C a

def deg (T : Tower E) (ts : List Nat) : Nat := T.degree (ts.foldl max 0)

def run (C : Codec E) (B : Base E) (red : List UInt8 → E) (short : Bool) (name desc : String) (a : List String) :
    Option String :=
  match Tower.new C ⟨B, #[]⟩ 1 (unhex desc) with
  | .error .fail => some "E"
  | .error .panic => some "P"
  | .ok T =>
    let ap op x y := some <| show_ do
      let (ta, x) ← dec C T (unhex x) 1
      let (tb, y) ← dec C T (unhex y) 1
      return enc C T (deg T [ta, tb]) (← T.apply short op x y)
    match name, a with
    | "def", [] => some "ok"
    | "add", [x, y] => ap .add x y
    | "sub", [x, y] => ap .sub x y
    | "mul", [x, y] => ap .mul x y
    | "dot", [x, y, n, m] => some <| show_ do
        let (ta, x) ← dec C T (unhex x) (nat n * nat m)
        let (tb, y) ← dec C T (unhex y) (nat n)
        let z ← if C.packed then T.dot_run true ta tb x y (nat n) (nat m) else T.dot x y (nat n) (nat m)
        return enc C T (deg T [ta, tb]) z
    | "bitp", [x, y, q, lo, n, m] => some <| show_ do
        let (ta, x) ← dec C T (unhex x) (nat m)
        let (tb, y) ← dec C T (unhex y) (nat n * nat m)
        return enc C T (deg T [ta, tb]) (← T.bit_product x y (u q) (nat lo) (nat n) (nat m))
    | "fold", [v, tw, al, e, pos] => some <| show_ do
        let (v, e) := (unhex v, unhex e)
        if e.length = 0 ∨ v.length % e.length ≠ 0 then .error .fail
        let n := v.length / e.length
        let (te, v) ← dec C T v n
        let (_, e) ← dec C T e 1
        let (tt, tw) ← dec C T (unhex tw) (n - 1)
        let (ta, al) ← dec C T (unhex al) 1
        return enc C T (deg T [te, tt, ta]) (← T.fold v tw al e (nat pos))
    | "binv", [v, w, n] => some <| show_ do
        let (t, v) ← dec C T (unhex v) (nat n)
        let (_, w) ← dec C T (unhex w) 1
        return enc C T (T.degree t) (← T.batch_inv v w (nat n))
    | "red", [b, n] =>
        if C.packed then some "E"
        else some (hex ((chunks ((unhex b).length / nat n) (unhex b)).flatMap fun c => C.encode (red c)))
    | _, _ => none

def line (name p desc : String) (a : List String) : Option String :=
  let p := leVal (unhex p)
  let (short, op) := (name.startsWith "g", (name.drop 1).toString)
  if p < 2 ^ 64 then
    let q := UInt64.ofNat p
    run (smallCodec q) (if short then smallP q else small1195 q) (smallReduce q) short op desc a
  else run (bigCodec p) (bigP p) (fun b => leVal b % p) short op desc a
end G

def main (args : List String) : IO UInt32 := do
  let lines ← IO.FS.lines (args.headD "vectors.txt")
  let mut bad := 0
  for l in lines do
    let fields := l.splitOn ";"
    if l.startsWith "g" || l.startsWith "o" then
      match fields with
      | name :: p :: desc :: rest =>
        let got := G.line name p desc rest.dropLast
        if got != some (rest.getLastD "") then
          bad := bad + 1
          if bad ≤ 10 then IO.println s!"MISMATCH {l}\n  lean: {got}"
      | _ => bad := bad + 1; IO.println s!"bad line {l}"
      continue
    match fields with
    | name :: k1 :: k2 :: p :: c1 :: n2 :: rest =>
      let s := Shape.new (nat k1) (nat k2) (u p) (u c1) (ws n2)
      let got := run name s rest.dropLast
      if got != some (rest.getLastD "") then
        bad := bad + 1
        if bad ≤ 10 then IO.println s!"MISMATCH {l}\n  lean: {got}"
    | _ => bad := bad + 1; IO.println s!"bad line {l}"
  IO.println s!"{lines.size} vectors, {bad} mismatches"
  return if bad == 0 && lines.size > 0 then 0 else 1
