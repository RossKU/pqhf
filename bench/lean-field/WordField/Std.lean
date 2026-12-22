import WordField.Mul
/-! The quotient ring itself, as pairs and triples of coefficients, and the coefficient formula. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast Ring.intCast

/-- `R[X]/(X^2 - c)`: `a0 + a1 X` -/
@[ext] structure Quad (R : Type) [CommRing R] (c : R) where
  a0 : R
  a1 : R

/-- `R[X]/(X^3 - c)`: `a0 + a1 X + a2 X^2` -/
@[ext] structure Cubic (R : Type) [CommRing R] (c : R) where
  a0 : R
  a1 : R
  a2 : R

section
variable {R : Type} [CommRing R] {c : R}

instance : Mul (Quad R c) := ⟨fun x y => ⟨x.a0 * y.a0 + c * (x.a1 * y.a1), x.a0 * y.a1 + x.a1 * y.a0⟩⟩
instance : Add (Quad R c) := ⟨fun x y => ⟨x.a0 + y.a0, x.a1 + y.a1⟩⟩
instance : Neg (Quad R c) := ⟨fun x => ⟨-x.a0, -x.a1⟩⟩
instance : Sub (Quad R c) := ⟨fun x y => ⟨x.a0 - y.a0, x.a1 - y.a1⟩⟩
instance : NatCast (Quad R c) := ⟨fun n => ⟨(n : R), 0⟩⟩
instance : IntCast (Quad R c) := ⟨fun n => ⟨(n : R), 0⟩⟩
instance (n : Nat) : OfNat (Quad R c) n := ⟨((n : Nat) : Quad R c)⟩
def Quad.pow (x : Quad R c) : Nat → Quad R c
  | 0 => 1
  | n + 1 => Quad.pow x n * x
instance : HPow (Quad R c) Nat (Quad R c) := ⟨Quad.pow⟩
instance : SMul Nat (Quad R c) := ⟨fun n x => (n : Quad R c) * x⟩
instance : SMul Int (Quad R c) := ⟨fun n x => (n : Quad R c) * x⟩

@[simp] theorem Quad.mul0 (x y : Quad R c) : (x * y).a0 = x.a0 * y.a0 + c * (x.a1 * y.a1) := rfl
@[simp] theorem Quad.mul1 (x y : Quad R c) : (x * y).a1 = x.a0 * y.a1 + x.a1 * y.a0 := rfl
@[simp] theorem Quad.add0 (x y : Quad R c) : (x + y).a0 = x.a0 + y.a0 := rfl
@[simp] theorem Quad.add1 (x y : Quad R c) : (x + y).a1 = x.a1 + y.a1 := rfl
@[simp] theorem Quad.neg0 (x : Quad R c) : (-x).a0 = -x.a0 := rfl
@[simp] theorem Quad.neg1 (x : Quad R c) : (-x).a1 = -x.a1 := rfl
@[simp] theorem Quad.sub0 (x y : Quad R c) : (x - y).a0 = x.a0 - y.a0 := rfl
@[simp] theorem Quad.sub1 (x y : Quad R c) : (x - y).a1 = x.a1 - y.a1 := rfl
@[simp] theorem Quad.nat0 (n : Nat) : ((n : Quad R c)).a0 = (n : R) := rfl
@[simp] theorem Quad.nat1 (n : Nat) : ((n : Quad R c)).a1 = 0 := rfl
@[simp] theorem Quad.int0 (n : Int) : ((n : Quad R c)).a0 = (n : R) := rfl
@[simp] theorem Quad.int1 (n : Int) : ((n : Quad R c)).a1 = 0 := rfl
@[simp] theorem Quad.of0 (n : Nat) : (OfNat.ofNat n : Quad R c).a0 = (n : R) := rfl
@[simp] theorem Quad.of1 (n : Nat) : (OfNat.ofNat n : Quad R c).a1 = 0 := rfl
@[simp] theorem Quad.zero0 : (0 : Quad R c).a0 = 0 := Semiring.natCast_zero
@[simp] theorem Quad.one0 : (1 : Quad R c).a0 = 1 := Semiring.natCast_one
@[simp] theorem Quad.zero1 : (0 : Quad R c).a1 = 0 := rfl
@[simp] theorem Quad.one1 : (1 : Quad R c).a1 = 0 := rfl

instance : CommRing (Quad R c) where
  add_zero x := by ext <;> simp <;> grind
  add_comm x y := by ext <;> simp <;> grind
  add_assoc x y z := by ext <;> simp <;> grind
  mul_assoc x y z := by ext <;> simp <;> grind
  mul_one x := by ext <;> simp <;> grind
  one_mul x := by ext <;> simp <;> grind
  left_distrib x y z := by ext <;> simp <;> grind
  right_distrib x y z := by ext <;> simp <;> grind
  mul_zero x := by ext <;> simp <;> grind
  zero_mul x := by ext <;> simp <;> grind
  mul_comm x y := by ext <;> simp <;> grind
  pow_zero x := rfl
  pow_succ x n := rfl
  ofNat_succ n := by ext <;> simp [Semiring.natCast_succ] <;> grind
  neg_add_cancel x := by ext <;> simp <;> grind
  sub_eq_add_neg x y := by ext <;> simp <;> grind
  neg_zsmul i x := by
    change ((-i : Int) : Quad R c) * x = -((i : Quad R c) * x)
    ext <;> simp [Ring.intCast_neg] <;> grind
  zsmul_natCast_eq_nsmul n x := by
    change (((n : Int)) : Quad R c) * x = (n : Quad R c) * x
    ext <;> simp [Ring.intCast_natCast]
  intCast_ofNat n := by
    ext
    · exact Ring.intCast_natCast n
    · rfl
  intCast_neg i := by ext <;> simp [Ring.intCast_neg] <;> grind

instance : Mul (Cubic R c) := ⟨fun x y =>
  ⟨x.a0 * y.a0 + c * (x.a1 * y.a2 + x.a2 * y.a1), x.a0 * y.a1 + x.a1 * y.a0 + c * (x.a2 * y.a2),
   x.a0 * y.a2 + x.a1 * y.a1 + x.a2 * y.a0⟩⟩
instance : Add (Cubic R c) := ⟨fun x y => ⟨x.a0 + y.a0, x.a1 + y.a1, x.a2 + y.a2⟩⟩
instance : Neg (Cubic R c) := ⟨fun x => ⟨-x.a0, -x.a1, -x.a2⟩⟩
instance : Sub (Cubic R c) := ⟨fun x y => ⟨x.a0 - y.a0, x.a1 - y.a1, x.a2 - y.a2⟩⟩
instance : NatCast (Cubic R c) := ⟨fun n => ⟨(n : R), 0, 0⟩⟩
instance : IntCast (Cubic R c) := ⟨fun n => ⟨(n : R), 0, 0⟩⟩
instance (n : Nat) : OfNat (Cubic R c) n := ⟨((n : Nat) : Cubic R c)⟩
def Cubic.pow (x : Cubic R c) : Nat → Cubic R c
  | 0 => 1
  | n + 1 => Cubic.pow x n * x
instance : HPow (Cubic R c) Nat (Cubic R c) := ⟨Cubic.pow⟩
instance : SMul Nat (Cubic R c) := ⟨fun n x => (n : Cubic R c) * x⟩
instance : SMul Int (Cubic R c) := ⟨fun n x => (n : Cubic R c) * x⟩

@[simp] theorem Cubic.mul0 (x y : Cubic R c) :
    (x * y).a0 = x.a0 * y.a0 + c * (x.a1 * y.a2 + x.a2 * y.a1) := rfl
@[simp] theorem Cubic.mul1 (x y : Cubic R c) :
    (x * y).a1 = x.a0 * y.a1 + x.a1 * y.a0 + c * (x.a2 * y.a2) := rfl
@[simp] theorem Cubic.mul2 (x y : Cubic R c) :
    (x * y).a2 = x.a0 * y.a2 + x.a1 * y.a1 + x.a2 * y.a0 := rfl
@[simp] theorem Cubic.add0 (x y : Cubic R c) : (x + y).a0 = x.a0 + y.a0 := rfl
@[simp] theorem Cubic.add1 (x y : Cubic R c) : (x + y).a1 = x.a1 + y.a1 := rfl
@[simp] theorem Cubic.add2 (x y : Cubic R c) : (x + y).a2 = x.a2 + y.a2 := rfl
@[simp] theorem Cubic.neg0 (x : Cubic R c) : (-x).a0 = -x.a0 := rfl
@[simp] theorem Cubic.neg1 (x : Cubic R c) : (-x).a1 = -x.a1 := rfl
@[simp] theorem Cubic.neg2 (x : Cubic R c) : (-x).a2 = -x.a2 := rfl
@[simp] theorem Cubic.sub0 (x y : Cubic R c) : (x - y).a0 = x.a0 - y.a0 := rfl
@[simp] theorem Cubic.sub1 (x y : Cubic R c) : (x - y).a1 = x.a1 - y.a1 := rfl
@[simp] theorem Cubic.sub2 (x y : Cubic R c) : (x - y).a2 = x.a2 - y.a2 := rfl
@[simp] theorem Cubic.nat0 (n : Nat) : ((n : Cubic R c)).a0 = (n : R) := rfl
@[simp] theorem Cubic.nat1 (n : Nat) : ((n : Cubic R c)).a1 = 0 := rfl
@[simp] theorem Cubic.nat2 (n : Nat) : ((n : Cubic R c)).a2 = 0 := rfl
@[simp] theorem Cubic.int0 (n : Int) : ((n : Cubic R c)).a0 = (n : R) := rfl
@[simp] theorem Cubic.int1 (n : Int) : ((n : Cubic R c)).a1 = 0 := rfl
@[simp] theorem Cubic.int2 (n : Int) : ((n : Cubic R c)).a2 = 0 := rfl
@[simp] theorem Cubic.of0 (n : Nat) : (OfNat.ofNat n : Cubic R c).a0 = (n : R) := rfl
@[simp] theorem Cubic.of1 (n : Nat) : (OfNat.ofNat n : Cubic R c).a1 = 0 := rfl
@[simp] theorem Cubic.of2 (n : Nat) : (OfNat.ofNat n : Cubic R c).a2 = 0 := rfl
@[simp] theorem Cubic.zero0 : (0 : Cubic R c).a0 = 0 := Semiring.natCast_zero
@[simp] theorem Cubic.one0 : (1 : Cubic R c).a0 = 1 := Semiring.natCast_one
@[simp] theorem Cubic.zero1 : (0 : Cubic R c).a1 = 0 := rfl
@[simp] theorem Cubic.one1 : (1 : Cubic R c).a1 = 0 := rfl
@[simp] theorem Cubic.zero2 : (0 : Cubic R c).a2 = 0 := rfl
@[simp] theorem Cubic.one2 : (1 : Cubic R c).a2 = 0 := rfl

instance : CommRing (Cubic R c) where
  add_zero x := by ext <;> simp <;> grind
  add_comm x y := by ext <;> simp <;> grind
  add_assoc x y z := by ext <;> simp <;> grind
  mul_assoc x y z := by ext <;> simp <;> grind
  mul_one x := by ext <;> simp <;> grind
  one_mul x := by ext <;> simp <;> grind
  left_distrib x y z := by ext <;> simp <;> grind
  right_distrib x y z := by ext <;> simp <;> grind
  mul_zero x := by ext <;> simp <;> grind
  zero_mul x := by ext <;> simp <;> grind
  mul_comm x y := by ext <;> simp <;> grind
  pow_zero x := rfl
  pow_succ x n := rfl
  ofNat_succ n := by ext <;> simp [Semiring.natCast_succ] <;> grind
  neg_add_cancel x := by ext <;> simp <;> grind
  sub_eq_add_neg x y := by ext <;> simp <;> grind
  neg_zsmul i x := by
    change ((-i : Int) : Cubic R c) * x = -((i : Cubic R c) * x)
    ext <;> simp [Ring.intCast_neg] <;> grind
  zsmul_natCast_eq_nsmul n x := by
    change (((n : Int)) : Cubic R c) * x = (n : Cubic R c) * x
    ext <;> simp [Ring.intCast_natCast]
  intCast_ofNat n := by
    ext
    · exact Ring.intCast_natCast n
    · rfl
    · rfl
  intCast_neg i := by ext <;> simp [Ring.intCast_neg] <;> grind

end

namespace Shape
variable {s : Shape}

/-- `Z/p` -/
abbrev Fp (s : Shape) [NeZero s.md.p.toNat] : Type := Fin s.md.p.toNat

theorem fp_p [NeZero s.md.p.toNat] : ((s.md.p.toNat : Nat) : Fp s) = 0 :=
  (IsCharP.natCast_eq_zero_iff s.md.p.toNat s.md.p.toNat).2 (Nat.mod_self _)

theorem fp_inj [NeZero s.md.p.toNat] {x y : Nat} (h : (x : Fp s) = (y : Fp s)) :
    x % s.md.p.toNat = y % s.md.p.toNat :=
  (IsCharP.natCast_ext_iff s.md.p.toNat).1 h

section models
variable [NeZero s.md.p.toNat]

/-- 2x1: `(Z/p)[X]/(X^2 - c1)` -/
def std21 (h1 : s.K1 = 2) (h2 : s.K2 = 1) : Model s where
  S := Quad (Fp s) (s.c1.toNat : Fp s)
  X := ⟨0, 1⟩
  Y := 0
  hp := by ext <;> simp [fp_p]
  hX := by rw [h1]; ext <;> simp [Semiring.pow_succ, Semiring.pow_zero] <;> grind
  hY h := by omega

/-- 3x1: `(Z/p)[X]/(X^3 - c1)` -/
def std31 (h1 : s.K1 = 3) (h2 : s.K2 = 1) : Model s where
  S := Cubic (Fp s) (s.c1.toNat : Fp s)
  X := ⟨0, 1, 0⟩
  Y := 0
  hp := by ext <;> simp [fp_p]
  hX := by rw [h1]; ext <;> simp [Semiring.pow_succ, Semiring.pow_zero] <;> grind
  hY h := by omega

/-- 2x2: `L[Y]/(Y^2 - n2)` over `L = (Z/p)[X]/(X^2 - c1)` -/
def std22 (h1 : s.K1 = 2) : Model s where
  S := Quad (Quad (Fp s) (s.c1.toNat : Fp s)) ⟨(s.n2[0]!.toNat : Fp s), (s.n2[1]!.toNat : Fp s)⟩
  X := ⟨⟨0, 1⟩, 0⟩
  Y := ⟨0, 1⟩
  hp := by ext <;> simp [fp_p]
  hX := by rw [h1]; ext <;> simp [Semiring.pow_succ, Semiring.pow_zero] <;> grind
  hY _ := by
    rw [h1]; ext <;> simp [sumN, Semiring.pow_succ, Semiring.pow_zero] <;> grind

/-- 3x2: `L[Y]/(Y^2 - n2)` over `L = (Z/p)[X]/(X^3 - c1)` -/
def std32 (h1 : s.K1 = 3) : Model s where
  S := Quad (Cubic (Fp s) (s.c1.toNat : Fp s))
    ⟨(s.n2[0]!.toNat : Fp s), (s.n2[1]!.toNat : Fp s), (s.n2[2]!.toNat : Fp s)⟩
  X := ⟨⟨0, 1, 0⟩, 0⟩
  Y := ⟨0, 1⟩
  hp := by ext <;> simp [fp_p]
  hX := by rw [h1]; ext <;> simp [Semiring.pow_succ, Semiring.pow_zero] <;> grind
  hY _ := by
    rw [h1]; ext <;> simp [sumN, Semiring.pow_succ, Semiring.pow_zero] <;> grind

omit [NeZero s.md.p.toNat] in
theorem Model.evF_eq2 (M : Model s) (hK : s.K1 = 2) (f : Nat → Nat) :
    M.evF 2 f = (f 0 : M.S) + (f 1 : M.S) * M.X := by
  simp only [Model.evF, sumN, Model.mon, hK]; simp; grind

omit [NeZero s.md.p.toNat] in
theorem Model.evF_eq3 (M : Model s) (hK : s.K1 = 3) (f : Nat → Nat) :
    M.evF 3 f = (f 0 : M.S) + (f 1 : M.S) * M.X + (f 2 : M.S) * (M.X * M.X) := by
  simp only [Model.evF, sumN, Model.mon, hK]; simp; grind

omit [NeZero s.md.p.toNat] in
theorem Model.evF_eq4 (M : Model s) (hK : s.K1 = 2) (f : Nat → Nat) :
    M.evF 4 f = (f 0 : M.S) + (f 1 : M.S) * M.X + M.Y * ((f 2 : M.S) + (f 3 : M.S) * M.X) := by
  simp only [Model.evF, sumN, Model.mon, hK]; simp; grind

omit [NeZero s.md.p.toNat] in
theorem Model.evF_eq6 (M : Model s) (hK : s.K1 = 3) (f : Nat → Nat) :
    M.evF 6 f = (f 0 : M.S) + (f 1 : M.S) * M.X + (f 2 : M.S) * (M.X * M.X)
      + M.Y * ((f 3 : M.S) + (f 4 : M.S) * M.X + (f 5 : M.S) * (M.X * M.X)) := by
  simp only [Model.evF, sumN, Model.mon, hK]; simp; grind

/-- In the quotient ring the coefficients are determined modulo `p`. -/
def Model.Faithful (M : Model s) : Prop :=
  ∀ f g : Nat → Nat, M.evF (s.K1 * s.K2) f = M.evF (s.K1 * s.K2) g →
    ∀ c, c < s.K1 * s.K2 → f c % s.md.p.toNat = g c % s.md.p.toNat

theorem faithful21 (h1 : s.K1 = 2) (h2 : s.K2 = 1) : (std21 h1 h2).Faithful := by
  intro f g h c hc
  rw [h1, h2] at h hc
  simp only [Nat.reduceMul] at h hc
  rw [Model.evF_eq2 _ h1, Model.evF_eq2 _ h1] at h
  have h : (let R := Quad (Fp s) (s.c1.toNat : Fp s)
      let x : R := ⟨0, 1⟩
      (f 0 : R) + (f 1 : R) * x =
      (g 0 : R) + (g 1 : R) * x) := h
  dsimp only at h
  have e0 := congrArg Quad.a0 h
  have e1 := congrArg Quad.a1 h
  simp at e0 e1
  apply fp_inj
  have : c = 0 ∨ c = 1 := by omega
  rcases this with rfl | rfl <;> grind

theorem faithful31 (h1 : s.K1 = 3) (h2 : s.K2 = 1) : (std31 h1 h2).Faithful := by
  intro f g h c hc
  rw [h1, h2] at h hc
  simp only [Nat.reduceMul] at h hc
  rw [Model.evF_eq3 _ h1, Model.evF_eq3 _ h1] at h
  have h : (let R := Cubic (Fp s) (s.c1.toNat : Fp s)
      let x : R := ⟨0, 1, 0⟩
      (f 0 : R) + (f 1 : R) * x + (f 2 : R) * (x * x) =
      (g 0 : R) + (g 1 : R) * x + (g 2 : R) * (x * x)) := h
  dsimp only at h
  have e0 := congrArg Cubic.a0 h
  have e1 := congrArg Cubic.a1 h
  have e2 := congrArg Cubic.a2 h
  simp at e0 e1 e2
  apply fp_inj
  have : c = 0 ∨ c = 1 ∨ c = 2 := by omega
  rcases this with rfl | rfl | rfl <;> grind

theorem faithful22 (h1 : s.K1 = 2) (h2 : s.K2 = 2) : (std22 h1).Faithful := by
  intro f g h c hc
  rw [h1, h2] at h hc
  simp only [Nat.reduceMul] at h hc
  rw [Model.evF_eq4 _ h1, Model.evF_eq4 _ h1] at h
  have h : (let R := Quad (Quad (Fp s) (s.c1.toNat : Fp s)) ⟨(s.n2[0]!.toNat : Fp s), (s.n2[1]!.toNat : Fp s)⟩
      let x : R := ⟨⟨0, 1⟩, 0⟩
      let y : R := ⟨0, 1⟩
      (f 0 : R) + (f 1 : R) * x
        + y * ((f 2 : R) + (f 3 : R) * x) =
      (g 0 : R) + (g 1 : R) * x
        + y * ((g 2 : R) + (g 3 : R) * x)) := h
  dsimp only at h
  have e0 := congrArg (·.a0.a0) h
  have e1 := congrArg (·.a0.a1) h
  have e2 := congrArg (·.a1.a0) h
  have e3 := congrArg (·.a1.a1) h
  simp at e0 e1 e2 e3
  apply fp_inj
  have : c = 0 ∨ c = 1 ∨ c = 2 ∨ c = 3 := by omega
  rcases this with rfl | rfl | rfl | rfl <;> grind

theorem faithful32 (h1 : s.K1 = 3) (h2 : s.K2 = 2) : (std32 h1).Faithful := by
  intro f g h c hc
  rw [h1, h2] at h hc
  simp only [Nat.reduceMul] at h hc
  rw [Model.evF_eq6 _ h1, Model.evF_eq6 _ h1] at h
  have h : (let R := Quad (Cubic (Fp s) (s.c1.toNat : Fp s)) ⟨(s.n2[0]!.toNat : Fp s), (s.n2[1]!.toNat : Fp s), (s.n2[2]!.toNat : Fp s)⟩
      let x : R := ⟨⟨0, 1, 0⟩, 0⟩
      let y : R := ⟨0, 1⟩
      (f 0 : R) + (f 1 : R) * x + (f 2 : R) * (x * x)
        + y * ((f 3 : R) + (f 4 : R) * x + (f 5 : R) * (x * x)) =
      (g 0 : R) + (g 1 : R) * x + (g 2 : R) * (x * x)
        + y * ((g 3 : R) + (g 4 : R) * x + (g 5 : R) * (x * x))) := h
  dsimp only at h
  have e0 := congrArg (·.a0.a0) h
  have e1 := congrArg (·.a0.a1) h
  have e2 := congrArg (·.a0.a2) h
  have e3 := congrArg (·.a1.a0) h
  have e4 := congrArg (·.a1.a1) h
  have e5 := congrArg (·.a1.a2) h
  simp at e0 e1 e2 e3 e4 e5
  apply fp_inj
  have : c = 0 ∨ c = 1 ∨ c = 2 ∨ c = 3 ∨ c = 4 ∨ c = 5 := by omega
  rcases this with rfl | rfl | rfl | rfl | rfl | rfl <;> grind

end models

theorem exists_faithful (h : s.Ok) : ∃ M : Model s, M.Faithful := by
  haveI : NeZero s.md.p.toNat := ⟨by have := h.md.pos; omega⟩
  rcases h.dims with ⟨h1 | h1, h2 | h2⟩
  · exact ⟨_, faithful21 h1 h2⟩
  · exact ⟨_, faithful22 h1 h2⟩
  · exact ⟨_, faithful31 h1 h2⟩
  · exact ⟨_, faithful32 h1 h2⟩

theorem deg_le (h : s.Ok) {t : Nat} (ht : t ≤ s.K2) : s.deg t ≤ s.K1 * s.K2 ∧ 0 < s.deg t := by
  have := h.dims
  rcases h.dims with ⟨h1 | h1, h2 | h2⟩ <;> rw [h2] at ht <;>
    (have : t = 0 ∨ t = 1 ∨ t = 2 := by omega) <;>
    rcases this with rfl | rfl | rfl <;> simp [deg, h1, h2] <;> omega

/-- The words of `a` from `off` on, extended by zeros after `d` of them. -/
def coeffs (d : Nat) (a : Array UInt64) (off : Nat := 0) (c : Nat) : Nat :=
  if c < d then a[off + c]!.toNat else 0

theorem Model.evF_coeffs (M : Model s) (h : s.Ok) {t : Nat} (ht : t ≤ s.K2) (a off) :
    M.evF (s.K1 * s.K2) (coeffs (s.deg t) a off) = M.ev (s.deg t) a off := by
  rw [M.evF_extend (deg_le h ht).1 _ (fun c h1 _ => by simp [coeffs]; omega)]
  exact M.evF_congr fun c hc => by simp [coeffs, hc]

/-- Canonical vectors with the same value in a faithful model are equal. -/
theorem Model.Faithful.ext {M : Model s} (hM : M.Faithful) (h : s.Ok) {t : Nat} (ht : t ≤ s.K2)
    {a b : Array UInt64} {i j : Nat} (ca : s.Canon (s.deg t) a i) (cb : s.Canon (s.deg t) b j)
    (he : M.ev (s.deg t) a i = M.ev (s.deg t) b j) : ∀ c, c < s.deg t → a[i + c]! = b[j + c]! := by
  intro c hc
  rw [← M.evF_coeffs h ht, ← M.evF_coeffs h ht] at he
  have := hM _ _ he c (Nat.lt_of_lt_of_le hc (deg_le h ht).1)
  simp only [coeffs, hc, ite_true] at this
  rw [Nat.mod_eq_of_lt (ca c hc), Nat.mod_eq_of_lt (cb c hc)] at this
  exact UInt64.toNat_inj.1 this

/-- `f 0 + ... + f (n-1)` in `Nat` -/
def sumNat (n : Nat) (f : Nat → Nat) : Nat :=
  match n with
  | 0 => 0
  | n + 1 => sumNat n f + f n

/-- Coefficient `k` of the product of two polynomials of degree `< K` modulo `X^K = c`. -/
def polyMul (K c : Nat) (a b : Nat → Nat) (k : Nat) : Nat :=
  sumNat K fun i => sumNat K fun j =>
    if i + j = k then a i * b j else if i + j = k + K then c * (a i * b j) else 0

/-- Coefficient `c` of the product in the tower: `polyMul` on both levels, `Y^2 = n2`.
Coefficient `c` belongs to `X^(c mod K1) Y^(c div K1)`. -/
def towerMul (K1 K2 c1 : Nat) (n2 a b : Nat → Nat) (c : Nat) : Nat :=
  let A i := fun k => a (i * K1 + k)
  let B i := fun k => b (i * K1 + k)
  let mul := polyMul K1 c1
  if K2 = 1 then mul (A 0) (B 0) c
  else if c < K1 then mul (A 0) (B 0) c + mul n2 (mul (A 1) (B 1)) c
  else mul (A 0) (B 1) (c - K1) + mul (A 1) (B 0) (c - K1)

theorem Model.evF_polyMul (M : Model s) (h : s.Ok) (a b : Nat → Nat) :
    M.evF s.K1 (polyMul s.K1 s.c1.toNat a b) = M.evF s.K1 a * M.evF s.K1 b := by
  have hX := M.hX
  rcases h.dims.1 with hK | hK
  · rw [hK] at hX ⊢
    simp [Model.evF, sumN, Model.mon, hK, polyMul, sumNat, Semiring.natCast_add, Semiring.natCast_mul]
    grind
  · rw [hK] at hX ⊢
    simp [Model.evF, sumN, Model.mon, hK, polyMul, sumNat, Semiring.natCast_add, Semiring.natCast_mul]
    grind

theorem Model.evF_split (M : Model s) (h : s.Ok) (f : Nat → Nat) :
    M.evF (s.K1 * 2) f = M.evF s.K1 f + M.Y * M.evF s.K1 (fun c => f (s.K1 + c)) := by
  rcases h.dims.1 with hK | hK <;> rw [hK] <;> simp [Model.evF, sumN, Model.mon, hK] <;> grind

theorem Model.evF_towerMul (M : Model s) (h : s.Ok) (a b : Nat → Nat) :
    M.evF (s.K1 * s.K2) (towerMul s.K1 s.K2 s.c1.toNat (fun i => s.n2[i]!.toNat) a b) =
      M.evF (s.K1 * s.K2) a * M.evF (s.K1 * s.K2) b := by
  rcases h.dims.2 with h2 | h2
  · rw [h2, Nat.mul_one, ← M.evF_polyMul h]
    exact M.evF_congr fun c _ => by simp [towerMul]
  · have Y2 := M.Y2 h h2
    have en : M.ev s.K1 s.n2 = M.evF s.K1 (fun i => s.n2[i]!.toNat) := M.evF_congr fun c _ => by simp
    rw [h2, M.evF_split h, M.evF_split h, M.evF_split h]
    rw [M.evF_congr (g := fun c => polyMul s.K1 s.c1.toNat a b c +
        polyMul s.K1 s.c1.toNat (fun i => s.n2[i]!.toNat)
          (polyMul s.K1 s.c1.toNat (fun k => a (s.K1 + k)) (fun k => b (s.K1 + k))) c)
        (fun c hc => by simp [towerMul, hc]),
      M.evF_congr (f := fun c => towerMul _ _ _ _ _ _ (s.K1 + c))
        (g := fun c => polyMul s.K1 s.c1.toNat a (fun k => b (s.K1 + k)) c +
          polyMul s.K1 s.c1.toNat (fun k => a (s.K1 + k)) b c)
        (fun c hc => by simp [towerMul, show ¬ s.K1 + c < s.K1 by omega]),
      M.evF_add, M.evF_add, M.evF_polyMul h, M.evF_polyMul h, M.evF_polyMul h, M.evF_polyMul h,
      M.evF_polyMul h, ← en]
    grind

/-- **Coefficient formula.**  Every output word of `mul` is the coefficient of the product in
`(Z/p)[X,Y]/(X^K1 - c1, Y^K2 - n2(X))`, reduced modulo `p`. -/
theorem mul_coeff (h : s.Ok) (tx ty : Nat) (htx : tx ≤ s.K2) (hty : ty ≤ s.K2) (x y o : Array UInt64)
    (hx : x.size = s.deg tx) (hy : y.size = s.deg ty) (ho : s.deg (max tx ty) ≤ o.size)
    (cx : s.Canon (s.deg tx) x) (cy : s.Canon (s.deg ty) y) :
    ∃ z, s.mul tx x ty y o = .ok z ∧ z.size = o.size ∧ ∀ c, c < s.deg (max tx ty) →
      z[c]!.toNat = towerMul s.K1 s.K2 s.c1.toNat (fun i => s.n2[i]!.toNat)
        (coeffs (s.deg tx) x) (coeffs (s.deg ty) y) c % s.md.p.toNat := by
  obtain ⟨z, h1, h2, h3, -, h5⟩ := mul_ok h tx ty htx hty x y o hx hy ho cx cy
  obtain ⟨M, hM⟩ := exists_faithful h
  refine ⟨z, h1, h2, fun c hc => ?_⟩
  have hm : max tx ty ≤ s.K2 := by omega
  have e := h5 M
  rw [← M.evF_coeffs h hm, ← M.evF_coeffs h htx, ← M.evF_coeffs h hty, ← M.evF_towerMul h] at e
  have := hM _ _ e c (Nat.lt_of_lt_of_le hc (deg_le h hm).1)
  simp only [coeffs, hc, ite_true, Nat.zero_add] at this
  rw [Nat.mod_eq_of_lt (by simpa using h3 c hc)] at this
  exact this

end Shape
end WordField
