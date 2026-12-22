import WordField.Arith
/-! The meaning of a coefficient vector: its value in a ring where `p = 0`, `X^K1 = c1` and
`Y^K2 = n2(X)`. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast

/-- `f 0 + ... + f (n-1)` -/
def sumN {S : Type} [CommRing S] (n : Nat) (f : Nat → S) : S :=
  match n with
  | 0 => 0
  | n + 1 => sumN n f + f n

/-- `f 0 * ... * f (n-1)` -/
def prodN {S : Type} [CommRing S] (n : Nat) (f : Nat → S) : S :=
  match n with
  | 0 => 1
  | n + 1 => prodN n f * f n

section sums
variable {S : Type} [CommRing S]

theorem sumN_congr {n : Nat} {f g : Nat → S} (h : ∀ i, i < n → f i = g i) : sumN n f = sumN n g := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [sumN]; rw [ih fun i hi => h i (by omega), h n (by omega)]

theorem prodN_congr {n : Nat} {f g : Nat → S} (h : ∀ i, i < n → f i = g i) : prodN n f = prodN n g := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [prodN]; rw [ih fun i hi => h i (by omega), h n (by omega)]

theorem sumN_add (n : Nat) (f g : Nat → S) : sumN n (fun i => f i + g i) = sumN n f + sumN n g := by
  induction n with
  | zero => simp only [sumN]; grind
  | succ n ih => simp only [sumN, ih]; grind

theorem sumN_sub (n : Nat) (f g : Nat → S) : sumN n (fun i => f i - g i) = sumN n f - sumN n g := by
  induction n with
  | zero => simp only [sumN]; grind
  | succ n ih => simp only [sumN, ih]; grind

theorem sumN_mul (n : Nat) (f : Nat → S) (a : S) : sumN n (fun i => f i * a) = sumN n f * a := by
  induction n with
  | zero => simp only [sumN]; grind
  | succ n ih => simp only [sumN, ih]; grind

theorem sumN_zero (n : Nat) : sumN n (fun _ => (0 : S)) = 0 := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [sumN, ih]; grind

theorem sumN_extend {n m : Nat} (h : n ≤ m) (f : Nat → S) (hz : ∀ i, n ≤ i → i < m → f i = 0) :
    sumN m f = sumN n f := by
  induction m with
  | zero => rw [show n = 0 by omega]
  | succ m ih =>
    by_cases hm : n = m + 1
    · rw [hm]
    · simp only [sumN]; rw [ih (by omega) fun i a b => hz i a (by omega), hz m (by omega) (by omega)]; grind

end sums

namespace Shape

/-- The four shapes and constants that `Word::recognize` (W:80-113) lets through. -/
structure Ok (s : Shape) : Prop where
  md : s.md.Ok
  dims : (s.K1 = 2 ∨ s.K1 = 3) ∧ (s.K2 = 1 ∨ s.K2 = 2)
  c1 : s.c1.toNat < s.md.p.toNat
  n2_size : s.n2.size = s.K1
  n2_lt : ∀ i, i < s.K1 → (s.n2[i]!).toNat < s.md.p.toNat
  n2_base : s.n2_base = true → ∀ i, 0 < i → i < s.K1 → s.n2[i]! = 0

/-- Any commutative ring with elements `X`, `Y` that satisfy the defining relations of the
tower.  The quotient ring `(Z/p)[X,Y] / (X^K1 - c1, Y^K2 - n2(X))` is one of them (`std`). -/
structure Model (s : Shape) where
  S : Type
  [ring : CommRing S]
  X : S
  Y : S
  hp : ((s.md.p.toNat : Nat) : S) = 0
  hX : X ^ s.K1 = ((s.c1.toNat : Nat) : S)
  hY : s.K2 = 2 → Y ^ 2 = sumN s.K1 fun i => ((s.n2[i]!.toNat : Nat) : S) * X ^ i

attribute [instance] Model.ring

variable {s : Shape}

/-- `X^(c mod K1) * Y^(c div K1)`, the basis element of coefficient `c` -/
def Model.mon (M : Model s) (c : Nat) : M.S := M.X ^ (c % s.K1) * M.Y ^ (c / s.K1)

/-- Value of the coefficients `f 0, ..., f (d-1)` -/
def Model.evF (M : Model s) (d : Nat) (f : Nat → Nat) : M.S :=
  sumN d fun c => ((f c : Nat) : M.S) * M.mon c

/-- Value of the element of degree `d` that starts at index `off` of a word array -/
def Model.ev (M : Model s) (d : Nat) (a : Array UInt64) (off : Nat := 0) : M.S :=
  M.evF d fun c => a[off + c]!.toNat

/-- The `d` words from `off` on are below `p` -/
def Canon (s : Shape) (d : Nat) (a : Array UInt64) (off : Nat := 0) : Prop :=
  ∀ c, c < d → a[off + c]!.toNat < s.md.p.toNat

theorem Model.cast_mod (M : Model s) (n : Nat) :
    ((n % s.md.p.toNat : Nat) : M.S) = ((n : Nat) : M.S) := by
  have h := Nat.div_add_mod n s.md.p.toNat
  have hp := M.hp
  generalize n % s.md.p.toNat = r at *
  generalize n / s.md.p.toNat = q at *
  rw [← h, Semiring.natCast_add, Semiring.natCast_mul, hp]; grind

theorem Model.evF_add (M : Model s) (d f g) :
    M.evF d (fun c => f c + g c) = M.evF d f + M.evF d g := by
  simp only [Model.evF, ← sumN_add]
  apply sumN_congr; intro i _; rw [Semiring.natCast_add]; grind

theorem Model.evF_mod (M : Model s) (d f) :
    M.evF d (fun c => f c % s.md.p.toNat) = M.evF d f := by
  simp only [Model.evF, M.cast_mod]

theorem Model.evF_mul (M : Model s) (d f) (k : Nat) :
    M.evF d (fun c => f c * k) = M.evF d f * (k : M.S) := by
  simp only [Model.evF, ← sumN_mul]
  apply sumN_congr; intro i _; rw [Semiring.natCast_mul]; grind

theorem Model.evF_congr (M : Model s) {d f g} (h : ∀ c, c < d → f c = g c) :
    M.evF d f = M.evF d g := sumN_congr fun i hi => by rw [h i hi]

theorem Model.evF_zero (M : Model s) (d) : M.evF d (fun _ => 0) = 0 := by
  unfold Model.evF
  rw [show (fun c => ((0 : Nat) : M.S) * M.mon c) = fun _ => 0 from by
    funext c; rw [Semiring.natCast_zero]; grind]
  exact sumN_zero d

theorem Model.evF_extend (M : Model s) {d d'} (h : d ≤ d') (f) (hz : ∀ c, d ≤ c → c < d' → f c = 0) :
    M.evF d' f = M.evF d f := by
  apply sumN_extend h; intro i a b; rw [hz i a b, Semiring.natCast_zero]; grind

end Shape
end WordField
