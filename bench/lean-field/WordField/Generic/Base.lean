import WordField.Generic.Defs
import WordField.Arith
import WordField.Ring
/-! The base field operations are arithmetic modulo `p`.  `p >= 2` is arbitrary (not assumed prime). -/
namespace WordField.Generic
open Lean.Grind
attribute [local instance] Semiring.natCast

/-- `φ` interprets the operations of a base in a commutative ring, faithfully on valid elements. -/
structure Base.Ok {E : Type} (B : Base E) {R : Type} [CommRing R] (φ : E → R) : Prop where
  zero : B.valid B.zero = true ∧ φ B.zero = 0
  one : B.valid B.one = true ∧ φ B.one = 1
  add : ∀ a b, B.valid a = true → B.valid b = true → B.valid (B.add a b) = true ∧ φ (B.add a b) = φ a + φ b
  sub : ∀ a b, B.valid a = true → B.valid b = true → B.valid (B.sub a b) = true ∧ φ (B.sub a b) = φ a - φ b
  mul : ∀ a b, B.valid a = true → B.valid b = true → B.valid (B.mul a b) = true ∧ φ (B.mul a b) = φ a * φ b
  inj : ∀ a b, B.valid a = true → B.valid b = true → φ a = φ b → a = b

section small
variable {p a b : UInt64}

/-- `add` for every modulus up to 2^64 - 1; the sum may wrap. -/
theorem smallAdd_spec (ha : a.toNat < p.toNat) (hb : b.toNat < p.toNat) :
    (smallAdd p a b).toNat = (a.toNat + b.toNat) % p.toNat := by
  have hp := p.toNat_lt
  simp only [smallAdd, ge_iff_le, UInt64.le_iff_toNat_le, UInt64.toNat_add]
  split
  · rename_i h
    rw [Nat.mod_eq_sub_mod (by omega), Nat.mod_eq_of_lt (b := p.toNat) (by omega), UInt64.toNat_sub,
      UInt64.toNat_add]
    omega
  · rename_i h
    rw [UInt64.toNat_add, Nat.mod_eq_of_lt (b := p.toNat) (by omega)]; omega

theorem smallSub_spec (ha : a.toNat < p.toNat) (hb : b.toNat < p.toNat) :
    (smallSub p a b).toNat = (a.toNat + (p.toNat - b.toNat)) % p.toNat := by
  have hp := p.toNat_lt
  simp only [smallSub, ge_iff_le, UInt64.le_iff_toNat_le]
  split
  · rw [show a.toNat + (p.toNat - b.toNat) = a.toNat - b.toNat + p.toNat by omega, Nat.add_mod_right,
      Nat.mod_eq_of_lt (by omega), UInt64.toNat_sub]; omega
  · rw [Nat.mod_eq_of_lt (by omega), UInt64.toNat_add, UInt64.toNat_sub]; omega

/-- The unchecked operators of `sub` cannot overflow: `a - b` only runs for `a >= b`, and
`p - b`, `a + (p - b)` stay in range. -/
theorem smallSub_ok (hb : b.toNat < p.toNat) (h : ¬ a ≥ b) :
    b.toNat ≤ p.toNat ∧ a.toNat + (p.toNat - b.toNat) < 2 ^ 64 := by
  have hp := p.toNat_lt
  rw [ge_iff_le, UInt64.le_iff_toNat_le] at h; omega

theorem mulWide_spec (hp : 0 < p.toNat) : (mulWide p a b).toNat = a.toNat * b.toNat % p.toNat := by
  have h1 : a.toNat * b.toNat < 2 ^ 64 * 2 ^ 64 := Nat.mul_lt_mul'' a.toNat_lt b.toNat_lt
  have h2 := Nat.mod_lt (a.toNat * b.toNat) hp
  have h3 := p.toNat_lt
  rw [mulWide, lo64_toNat, BitVec.toNat_umod, BitVec.toNat_mul, u128_toNat, u128_toNat, u128_toNat,
    Nat.mod_eq_of_lt (a := a.toNat * b.toNat) (by omega), Nat.mod_eq_of_lt (by omega)]

theorem mul_fits (hp : p.toNat ≤ 2 ^ 32) (ha : a.toNat < p.toNat) (hb : b.toNat < p.toNat) :
    a.toNat * b.toNat < 2 ^ 64 := by
  have : a.toNat * b.toNat < 2 ^ 32 * 2 ^ 32 := Nat.mul_lt_mul'' (by omega) (by omega)
  omega

/-- `mul` of PR #5, both branches, for every modulus `2 <= p < 2^64`. -/
theorem smallMul_spec (h2 : 2 ≤ p.toNat) (ha : a.toNat < p.toNat) (hb : b.toNat < p.toNat) :
    (smallMul p (Modulus.new p).m a b).toNat = a.toNat * b.toNat % p.toNat := by
  unfold smallMul
  split
  · exact mulWide_spec (by omega)
  · rename_i hm
    have hp : p.toNat ≤ 2 ^ 32 := by
      refine Decidable.byContradiction fun hc => hm ?_
      have : ¬ p ≤ 4294967296 := by rw [UInt64.le_iff_toNat_le]; simpa using hc
      simp only [Modulus.new, ite_eq_right this]
    have := (Modulus.new p).red_general h2 (show p.toNat ≤ 2 ^ 63 by omega) (Modulus.new_m p h2 hp) (a * b)
    rw [UInt64.toNat_mul, Nat.mod_eq_of_lt (mul_fits hp ha hb)] at this
    exact this

/-- `mul` of #1195.  In the first branch `a * b` does not overflow (`mul_fits`). -/
theorem smallMul1195_spec (h2 : 2 ≤ p.toNat) (ha : a.toNat < p.toNat) (hb : b.toNat < p.toNat) :
    (smallMul1195 p a b).toNat = a.toNat * b.toNat % p.toNat := by
  unfold smallMul1195
  split
  · rename_i h
    rw [UInt64.le_iff_toNat_le] at h
    rw [UInt64.toNat_mod, UInt64.toNat_mul, Nat.mod_eq_of_lt (mul_fits (by simpa using h) ha hb)]
  · exact mulWide_spec (by omega)

end small

theorem cast_mod_fin {n : Nat} [NeZero n] (x : Nat) : ((x % n : Nat) : Fin n) = (x : Fin n) :=
  IsCharP.natCast_emod n x

theorem cast_sub_fin {n : Nat} [NeZero n] {a b : Nat} (hb : b ≤ n) :
    ((a + (n - b) : Nat) : Fin n) = (a : Fin n) - (b : Fin n) := by
  have h : ((n - b + b : Nat) : Fin n) = 0 := by
    rw [Nat.sub_add_cancel hb]; exact (IsCharP.natCast_eq_zero_iff n n).2 (Nat.mod_self _)
  rw [Semiring.natCast_add] at h
  rw [Semiring.natCast_add]; grind

theorem cast_inj_fin {n : Nat} [NeZero n] {a b : Nat} (ha : a < n) (hb : b < n)
    (h : (a : Fin n) = (b : Fin n)) : a = b := (IsCharP.natCast_eq_iff_of_lt n ha hb).1 h

theorem small_ok_of {p : UInt64} [NeZero p.toNat] (h2 : 2 ≤ p.toNat) (B : Base UInt64)
    (e0 : B.zero = 0) (e1 : B.one = 1) (ea : B.add = smallAdd p) (es : B.sub = smallSub p)
    (ev : ∀ v, B.valid v = decide (v < p))
    (em : ∀ a b, a.toNat < p.toNat → b.toNat < p.toNat → (B.mul a b).toNat = a.toNat * b.toNat % p.toNat) :
    B.Ok (fun x => ((x.toNat : Nat) : Fin p.toNat)) := by
  have v : ∀ x, B.valid x = true ↔ x.toNat < p.toNat := fun x => by
    rw [ev]; simp [UInt64.lt_iff_toNat_lt]
  have pos : 0 < p.toNat := by omega
  refine ⟨⟨by rw [v, e0]; simpa using pos, by rw [e0]; exact Semiring.natCast_zero⟩,
    ⟨by rw [v, e1]; show 1 < p.toNat; omega, by rw [e1]; exact Semiring.natCast_one⟩, ?_, ?_, ?_, ?_⟩ <;>
    intro a b ha hb <;> rw [v] at ha hb
  · rw [v, ea, smallAdd_spec ha hb]
    exact ⟨Nat.mod_lt _ pos, by rw [cast_mod_fin, Semiring.natCast_add]⟩
  · rw [v, es, smallSub_spec ha hb]
    exact ⟨Nat.mod_lt _ pos, by rw [cast_mod_fin, cast_sub_fin (by omega)]⟩
  · rw [v, em a b ha hb]
    exact ⟨Nat.mod_lt _ pos, by rw [cast_mod_fin, Semiring.natCast_mul]⟩
  · intro h; exact UInt64.toNat_inj.1 (cast_inj_fin ha hb h)

/-- **PR #5 base**, every modulus `2 <= p < 2^64`. -/
theorem smallP_ok (p : UInt64) [NeZero p.toNat] (h2 : 2 ≤ p.toNat) :
    (smallP p).Ok (fun x => ((x.toNat : Nat) : Fin p.toNat)) :=
  small_ok_of h2 _ rfl rfl rfl rfl (fun _ => rfl) fun _ _ ha hb => smallMul_spec h2 ha hb

/-- **#1195 base**, every modulus `2 <= p < 2^64`. -/
theorem small1195_ok (p : UInt64) [NeZero p.toNat] (h2 : 2 ≤ p.toNat) :
    (small1195 p).Ok (fun x => ((x.toNat : Nat) : Fin p.toNat)) :=
  small_ok_of h2 _ rfl rfl rfl rfl (fun _ => rfl) fun _ _ ha hb => smallMul1195_spec h2 ha hb

/-- **BigUint base**, any modulus `p >= 2`, given exact num-bigint arithmetic. -/
theorem bigP_ok (p : Nat) [NeZero p] (h2 : 2 ≤ p) : (bigP p).Ok (fun x => ((x : Nat) : Fin p)) := by
  have pos : 0 < p := by omega
  refine ⟨⟨by simp [bigP, pos], Semiring.natCast_zero⟩, ⟨by simp [bigP]; omega, Semiring.natCast_one⟩, ?_, ?_, ?_, ?_⟩ <;>
    intro a b ha hb <;> simp only [bigP, decide_eq_true_eq] at ha hb ⊢
  · exact ⟨Nat.mod_lt _ pos, by rw [cast_mod_fin, Semiring.natCast_add]⟩
  · exact ⟨Nat.mod_lt _ pos, by rw [cast_mod_fin, Nat.add_sub_assoc (by omega), cast_sub_fin (by omega)]⟩
  · exact ⟨Nat.mod_lt _ pos, by rw [cast_mod_fin, Semiring.natCast_mul]⟩
  · exact cast_inj_fin ha hb

/-- `BigUint::sub` does not underflow (num-bigint would panic). -/
theorem bigSub_ok {p a b : Nat} (hb : b < p) : b ≤ a + p := by omega

end WordField.Generic
