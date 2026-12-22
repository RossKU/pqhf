import WordField.Ring
/-! One extension level over an arbitrary commutative ring: `R[X] / (X^k - (c_0 + ... + c_(k-1) X^(k-1)))`
on coefficient vectors.  Any `k >= 1`, any `c`; nothing about irreducibility. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast Ring.intCast

/-- Coefficient vectors of length `k`; `c` is the relation `X^k = sum c_i X^i`. -/
structure Ext (R : Type) (k : Nat) (c : Nat → R) where
  co : Fin k → R

namespace Ext
variable {R : Type} [CommRing R] {k : Nat} {c : Nat → R}

omit [CommRing R] in
theorem ext {v w : Ext R k c} (h : ∀ i, v.co i = w.co i) : v = w := by
  cases v; cases w; congr; exact funext h

def add (v w : Ext R k c) : Ext R k c := ⟨fun i => v.co i + w.co i⟩
def neg (v : Ext R k c) : Ext R k c := ⟨fun i => -v.co i⟩
def sub (v w : Ext R k c) : Ext R k c := ⟨fun i => v.co i - w.co i⟩
def zero : Ext R k c := ⟨fun _ => 0⟩
/-- `r * v` for `r` in the coefficient ring -/
def smul (r : R) (v : Ext R k c) : Ext R k c := ⟨fun i => r * v.co i⟩
/-- coefficient `i`, 0 outside -/
def at' (v : Ext R k c) (i : Nat) : R := if h : i < k then v.co ⟨i, h⟩ else 0
/-- `X^n` for `n < k` -/
def e (n : Nat) : Ext R k c := ⟨fun i => if i.val = n then 1 else 0⟩
/-- Multiplication by `X`: shift, and `X^k` replaced by the relation. -/
def T (v : Ext R k c) : Ext R k c :=
  ⟨fun i => (if i.val = 0 then 0 else at' v (i.val - 1)) + at' v (k - 1) * c i.val⟩
def Tn (n : Nat) (v : Ext R k c) : Ext R k c :=
  match n with
  | 0 => v
  | n + 1 => T (Tn n v)
def sum (n : Nat) (f : Nat → Ext R k c) : Ext R k c :=
  match n with
  | 0 => zero
  | n + 1 => add (sum n f) (f n)
/-- The product `x * w = sum x_i X^i w`. -/
def L (x w : Ext R k c) : Ext R k c := sum k fun i => smul (at' x i) (Tn i w)

theorem at_add (v w : Ext R k c) (i) : at' (add v w) i = at' v i + at' w i := by
  unfold at'; split
  · rfl
  · grind
theorem at_smul (r : R) (v : Ext R k c) (i) : at' (smul r v) i = r * at' v i := by
  unfold at'; split
  · rfl
  · grind
theorem at_zero (i) : at' (zero : Ext R k c) i = 0 := by unfold at'; split <;> rfl

theorem add_zero (v : Ext R k c) : add v zero = v := by apply ext; intro i; simp only [add, zero]; grind
theorem add_comm (v w : Ext R k c) : add v w = add w v := by apply ext; intro i; simp only [add]; grind
theorem add_assoc (u v w : Ext R k c) : add (add u v) w = add u (add v w) := by
  apply ext; intro i; simp only [add]; grind
theorem smul_add (r : R) (v w : Ext R k c) : smul r (add v w) = add (smul r v) (smul r w) := by
  apply ext; intro i; simp only [smul, add]; grind
theorem add_smul (r s : R) (v : Ext R k c) : smul (r + s) v = add (smul r v) (smul s v) := by
  apply ext; intro i; simp only [smul, add]; grind
theorem smul_smul (r s : R) (v : Ext R k c) : smul r (smul s v) = smul (r * s) v := by
  apply ext; intro i; simp only [smul]; grind
theorem smul_zero (r : R) : smul r (zero : Ext R k c) = zero := by
  apply ext; intro i; simp only [smul, zero]; grind
theorem one_smul (v : Ext R k c) : smul 1 v = v := by apply ext; intro i; simp only [smul]; grind

theorem T_add (v w : Ext R k c) : T (add v w) = add (T v) (T w) := by
  apply ext; intro i; simp only [T, at_add]; simp only [add]; split <;> grind
theorem T_smul (r : R) (v : Ext R k c) : T (smul r v) = smul r (T v) := by
  apply ext; intro i; simp only [T, at_smul]; simp only [smul]; split <;> grind
theorem T_zero : T (zero : Ext R k c) = zero := by
  apply ext; intro i; simp only [T, at_zero]; simp only [zero]; split <;> grind

theorem Tn_add (n) (v w : Ext R k c) : Tn n (add v w) = add (Tn n v) (Tn n w) := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [Tn, ih, T_add]
theorem Tn_smul (n) (r : R) (v : Ext R k c) : Tn n (smul r v) = smul r (Tn n v) := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [Tn, ih, T_smul]
theorem Tn_T (n) (v : Ext R k c) : Tn n (T v) = T (Tn n v) := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [Tn, ih]

theorem sum_congr {n : Nat} {f g : Nat → Ext R k c} (h : ∀ i, i < n → f i = g i) : sum n f = sum n g := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [sum]; rw [ih fun i hi => h i (by omega), h n (by omega)]
theorem sum_add (n) (f g : Nat → Ext R k c) : sum n (fun i => add (f i) (g i)) = add (sum n f) (sum n g) := by
  induction n with
  | zero => simp only [sum, add_zero]
  | succ n ih => simp only [sum, ih]; apply ext; intro i; simp only [add]; grind

/-- A map that is additive and compatible with scalars and with `X`. -/
structure Lin (F : Ext R k c → Ext R k c) : Prop where
  add : ∀ v w, F (Ext.add v w) = Ext.add (F v) (F w)
  smul : ∀ r v, F (Ext.smul r v) = Ext.smul r (F v)
  T : ∀ v, F (Ext.T v) = Ext.T (F v)

theorem Lin.sum {F : Ext R k c → Ext R k c} (h : Lin F) (n) (f : Nat → Ext R k c) :
    F (Ext.sum n f) = Ext.sum n fun i => F (f i) := by
  induction n with
  | zero =>
    have := h.smul 0 Ext.zero
    have z : ∀ v : Ext R k c, Ext.smul 0 v = Ext.zero := fun v => by
      apply ext; intro i; simp only [Ext.smul, Ext.zero]; grind
    rw [z, z] at this; exact this
  | succ n ih => simp only [Ext.sum, h.add, ih]
theorem Lin.Tn {F : Ext R k c → Ext R k c} (h : Lin F) (n) (v : Ext R k c) :
    F (Ext.Tn n v) = Ext.Tn n (F v) := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [Ext.Tn, h.T, ih]

theorem T_lin : Lin (T : Ext R k c → Ext R k c) := ⟨T_add, T_smul, fun _ => rfl⟩

theorem L_lin (x : Ext R k c) : Lin (L x) where
  add v w := by
    unfold L; rw [← sum_add]; apply sum_congr; intro i _; rw [Tn_add, smul_add]
  smul r v := by
    have hs : Lin (fun v : Ext R k c => Ext.smul r v) := ⟨smul_add r, fun s v => by
      rw [smul_smul, smul_smul, CommSemiring.mul_comm], fun v => (T_smul r v).symm⟩
    unfold L; rw [hs.sum]; apply sum_congr; intro i _
    rw [Tn_smul, smul_smul, smul_smul, CommSemiring.mul_comm]
  T v := by
    unfold L; rw [T_lin.sum]; apply sum_congr; intro i _; rw [Tn_T, T_smul]

/-- `X^n` is the unit vector `n`, for `n < k`. -/
theorem Tn_e0 (n) (h : n < k) : Tn n (e 0 : Ext R k c) = e n := by
  induction n with
  | zero => rfl
  | succ n ih =>
    simp only [Tn]; rw [ih (by omega)]
    apply ext; intro i
    have hi := i.isLt
    simp only [T, e, at']
    rw [dite_eq_left (by omega)]
    split
    · split <;> split <;> first | omega | grind
    · rw [dite_eq_left (by omega)]
      split <;> split <;> split <;> first | omega | grind

theorem sum_e (n) (v : Ext R k c) :
    sum n (fun i => smul (at' v i) (e i)) = (⟨fun i => if i.val < n then v.co i else 0⟩ : Ext R k c) := by
  induction n with
  | zero => rfl
  | succ n ih =>
    simp only [sum, ih]; apply ext; intro i
    have hi := i.isLt
    simp only [add, smul, e, at']
    by_cases h : i.val = n
    · subst h; simp [hi]; grind
    · by_cases h2 : i.val < n
      · simp only [h, h2, show i.val < n + 1 by omega, ite_true, ite_false]; grind
      · simp only [h, h2, show ¬ i.val < n + 1 by omega, ite_false]; grind

theorem L_e0 (v : Ext R k c) : L v (e 0) = v := by
  unfold L
  rw [sum_congr (g := fun i => smul (at' v i) (e i)) fun i hi => by rw [Tn_e0 i hi], sum_e]
  apply ext; intro i; simp

/-- A linear map that commutes with `X` is multiplication by its value at 1. -/
theorem Lin.rep {F : Ext R k c → Ext R k c} (h : Lin F) (v : Ext R k c) : F v = L v (F (e 0)) := by
  have : F v = F (L v (e 0)) := by rw [L_e0]
  rw [this]; unfold L
  rw [h.sum]; apply sum_congr; intro i _; rw [h.smul, h.Tn]

theorem L_comm (x y : Ext R k c) : L x y = L y x := by rw [(L_lin x).rep y, L_e0]

theorem L_assoc (x y z : Ext R k c) : L (L x y) z = L x (L y z) := by
  have h : Lin fun z => L x (L y z) :=
    ⟨fun v w => by simp only [(L_lin y).add, (L_lin x).add], fun r v => by
      simp only [(L_lin y).smul, (L_lin x).smul], fun v => by simp only [(L_lin y).T, (L_lin x).T]⟩
  rw [h.rep z, L_e0, L_comm]

instance : Add (Ext R k c) := ⟨add⟩
instance : Neg (Ext R k c) := ⟨neg⟩
instance : Sub (Ext R k c) := ⟨sub⟩
instance : Mul (Ext R k c) := ⟨L⟩
/-- The coefficient ring inside the extension. -/
def ι (r : R) : Ext R k c := smul r (e 0)
instance : NatCast (Ext R k c) := ⟨fun n => ι (n : R)⟩
instance : IntCast (Ext R k c) := ⟨fun n => ι (n : R)⟩
instance (n : Nat) : OfNat (Ext R k c) n := ⟨((n : Nat) : Ext R k c)⟩
def pow (x : Ext R k c) : Nat → Ext R k c
  | 0 => 1
  | n + 1 => pow x n * x
instance : HPow (Ext R k c) Nat (Ext R k c) := ⟨pow⟩
instance : SMul Nat (Ext R k c) := ⟨fun n x => (n : Ext R k c) * x⟩
instance : SMul Int (Ext R k c) := ⟨fun n x => (n : Ext R k c) * x⟩

theorem zero_eq : (0 : Ext R k c) = zero := by
  show smul ((0 : Nat) : R) (e 0) = zero
  rw [Semiring.natCast_zero]; apply ext; intro i; simp only [smul, zero]; grind
theorem one_eq : (1 : Ext R k c) = e 0 := by
  show smul ((1 : Nat) : R) (e 0) = _
  rw [Semiring.natCast_one, one_smul]
theorem ι_add (r s : R) : (ι (r + s) : Ext R k c) = ι r + ι s := add_smul r s _
theorem ι_neg (r : R) : (ι (-r) : Ext R k c) = -ι r := by
  show smul (-r) (e 0) = neg (smul r (e 0)); apply ext; intro i; simp only [smul, neg]; grind
theorem ι_mul_eq (r : R) (v : Ext R k c) : ι r * v = smul r v := by
  show L (smul r (e 0)) v = _
  rw [L_comm, (L_lin v).smul, L_e0]

instance : CommRing (Ext R k c) where
  add_zero x := by rw [zero_eq]; exact add_zero x
  add_comm := add_comm
  add_assoc := add_assoc
  mul_assoc := L_assoc
  mul_one x := by rw [one_eq]; exact L_e0 x
  one_mul x := by rw [one_eq]; exact (L_comm _ _).trans (L_e0 x)
  left_distrib x := (L_lin x).add
  right_distrib x y z := by
    show L (add x y) z = add (L x z) (L y z)
    rw [L_comm, (L_lin z).add, L_comm z x, L_comm z y]
  zero_mul x := by
    rw [zero_eq]; show L zero x = zero
    have := ι_mul_eq (0 : R) x
    rw [show (ι (0 : R) : Ext R k c) = zero from by
      apply ext; intro i; simp only [ι, smul, zero]; grind] at this
    refine this.trans ?_; apply ext; intro i; simp only [smul, zero]; grind
  mul_zero x := by
    rw [zero_eq]; have h := (L_lin x).smul 0 zero
    rw [smul_zero] at h; refine h.trans ?_; apply ext; intro i; simp only [smul, zero]; grind
  mul_comm := L_comm
  pow_zero _ := rfl
  pow_succ _ _ := rfl
  ofNat_succ n := by
    show (ι ((n + 1 : Nat) : R) : Ext R k c) = ι (n : R) + ι ((1 : Nat) : R)
    rw [Semiring.natCast_succ, ι_add, Semiring.natCast_one]
  neg_add_cancel x := by
    rw [zero_eq]; show add (neg x) x = zero; apply ext; intro i; simp only [add, neg, zero]; grind
  sub_eq_add_neg x y := by
    show sub x y = add x (neg y); apply ext; intro i; simp only [add, neg, sub]; grind
  neg_zsmul i x := by
    show ι ((-i : Int) : R) * x = -(ι (i : R) * x)
    rw [ι_mul_eq, ι_mul_eq, Ring.intCast_neg]
    show smul _ x = neg (smul _ x); apply ext; intro j; simp only [smul, neg]; grind
  zsmul_natCast_eq_nsmul n x := by
    show ι (((n : Int)) : R) * x = ι (n : R) * x
    rw [Ring.intCast_natCast]
  intCast_ofNat n := by
    show (ι ((n : Int) : R) : Ext R k c) = ι (n : R)
    rw [Ring.intCast_natCast]
  intCast_neg i := by
    show (ι ((-i : Int) : R) : Ext R k c) = -ι (i : R)
    rw [Ring.intCast_neg, ι_neg]

theorem ι_zero : (ι (0 : R) : Ext R k c) = 0 := by
  rw [zero_eq]; apply ext; intro i; simp only [ι, smul, zero]; grind
theorem ι_one : (ι (1 : R) : Ext R k c) = 1 := by rw [one_eq]; exact one_smul _
theorem ι_mul (r s : R) : (ι (r * s) : Ext R k c) = ι r * ι s := by
  rw [ι_mul_eq]; exact (smul_smul r s _).symm
theorem ι_sub (r s : R) : (ι (r - s) : Ext R k c) = ι r - ι s := by
  show smul (r - s) (e 0) = sub (smul r (e 0)) (smul s (e 0))
  apply ext; intro i; simp only [smul, sub]; grind
theorem ι_inj (hk : 0 < k) {r s : R} (h : (ι r : Ext R k c) = ι s) : r = s := by
  have := congrArg (fun v : Ext R k c => v.co ⟨0, hk⟩) h
  simp only [ι, smul, e, ite_true] at this; grind

/-- The class of `X`. -/
def X : Ext R k c := T (e 0)

theorem X_mul (v : Ext R k c) : v * X = T v := by
  show L v (T (e 0)) = _
  rw [(L_lin v).T, L_e0]

theorem X_pow (n) : (X : Ext R k c) ^ n = Tn n (e 0) := by
  induction n with
  | zero => rw [Semiring.pow_zero, one_eq]; rfl
  | succ n ih => rw [Semiring.pow_succ, ih, X_mul]; rfl

theorem sum_eq (n) (f : Nat → Ext R k c) : sum n f = sumN n f := by
  induction n with
  | zero => exact zero_eq.symm
  | succ n ih => simp only [sum, sumN, ih]; rfl

/-- Every element is the polynomial with its coefficients. -/
theorem eq_poly (v : Ext R k c) : v = sumN k fun i => (ι (at' v i) : Ext R k c) * (X : Ext R k c) ^ i := by
  have := (L_e0 v).symm
  unfold L at this
  rw [sum_eq] at this
  refine this.trans (sumN_congr fun i _ => ?_)
  rw [ι_mul_eq, X_pow]

/-- The defining relation. -/
theorem X_pow_k (hk : 0 < k) : (X : Ext R k c) ^ k = sumN k fun i => (ι (c i) : Ext R k c) * (X : Ext R k c) ^ i := by
  have h : (X : Ext R k c) ^ k = ⟨fun i => c i.val⟩ := by
    rw [X_pow, show k = (k - 1) + 1 by omega]
    simp only [Tn]
    rw [show k - 1 + 1 = k by omega, Tn_e0 (k - 1) (by omega)]
    apply ext; intro i
    have hi := i.isLt
    simp only [T, e, at', show k - 1 < k by omega, dite_true, ite_true]
    split
    · grind
    · rw [dite_eq_left (by omega), ite_eq_right (by omega)]; grind
  rw [h, eq_poly (⟨fun i => c i.val⟩ : Ext R k c)]
  exact sumN_congr fun i hi => by simp [at', hi]

end Ext
end WordField
