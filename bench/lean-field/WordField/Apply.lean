import WordField.Fold
import WordField.Inv
/-! `Shape.new` (what `Word::recognize` builds) and `apply` (add, sub, mul of single elements). -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast

namespace Shape
variable {s : Shape}

/-- The hypotheses `Ok` of all theorems follow from the checks of `recognize` (W:80-113) and from
`c1`, `n2` being decoded, hence canonical, constants. -/
theorem new_ok (K1 K2 : Nat) (p c1 : UInt64) (n2 : Array UInt64)
    (hK : (K1 = 2 ∨ K1 = 3) ∧ (K2 = 1 ∨ K2 = 2)) (lo : 2 ^ 24 < p.toNat) (hi : p.toNat < 2 ^ 31)
    (hc : c1.toNat < p.toNat) (hs : n2.size = K1) (hn : ∀ i, i < K1 → n2[i]!.toNat < p.toNat) :
    (Shape.new K1 K2 p c1 n2).Ok where
  md := Modulus.new_ok p lo hi
  dims := hK
  c1 := hc
  n2_size := hs
  n2_lt := hn
  n2_base := by
    intro hb i h0 hi
    simp only [Shape.new] at hb hi ⊢
    rw [Array.all_eq_true] at hb
    have := hb (i - 1) (by simp; omega)
    rw [getElem!_pos n2 i (by omega)]
    simp only [Array.getElem_extract, beq_iff_eq, show 1 + (i - 1) = i by omega] at this
    exact this

theorem resize_size (a : Array UInt64) (d : Nat) : (resize a d).size = d := by simp [resize]

theorem resize_get {a : Array UInt64} {d i : Nat} (h : i < d) :
    (resize a d)[i]! = if i < a.size then a[i]! else 0 := by
  rw [getElem!_pos _ i (by rw [resize_size]; exact h)]; simp [resize]

theorem resize_ok (h : s.Ok) {t t' : Nat} (ht : t ≤ t') (ht' : t' ≤ s.K2) {a : Array UInt64}
    (v : s.Vec t a 1) : s.Canon (s.deg t') (resize a (s.deg t')) ∧
      ∀ M : Model s, M.ev (s.deg t') (resize a (s.deg t')) = M.ev (s.deg t) a := by
  have sz := v.size
  rw [Nat.one_mul] at sz
  constructor
  · intro c hc
    rw [Nat.zero_add, resize_get hc]
    split
    · rename_i hl; exact v.lt c hl
    · exact h.md.pos
  · intro M
    unfold Model.ev
    rw [M.evF_extend (deg_mono h ht ht') _ fun c a b => by
      rw [Nat.zero_add, resize_get b, ite_eq_right (by omega)]; rfl]
    refine M.evF_congr fun c hc => ?_
    have := deg_mono h ht ht'
    rw [Nat.zero_add, resize_get (by omega), ite_eq_left (by omega)]

def opVal {S : Type} [CommRing S] : Op → S → S → S
  | .add, a, b => a + b
  | .sub, a, b => a - b
  | .mul, a, b => a * b

/-- **`apply`, all inputs.**  Either both operands are canonical elements and the result is their
sum, difference or product, or the call returns an error. -/
theorem apply_spec (h : s.Ok) (op : Op) (a b : Array UInt64) :
    (∃ ta tb z, s.Vec ta a 1 ∧ s.Vec tb b 1 ∧ s.apply op a b = .ok z ∧ z.size = s.deg (max ta tb) ∧
      s.Canon (s.deg (max ta tb)) z ∧ ∀ M : Model s, M.ev (s.deg (max ta tb)) z =
        opVal op (M.ev (s.deg ta) a) (M.ev (s.deg tb) b)) ∨
    (s.apply op a b = .error .fail ∧ ¬ ∃ ta tb, s.Vec ta a 1 ∧ s.Vec tb b 1) := by
  rcases level_spec h a.size with ⟨ta, e1, a1, a2⟩ | ⟨e1, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [apply, e1]; rfl, fun ⟨ta, _, v, _⟩ => hno ⟨ta, v.lvl, by have := v.size; omega⟩⟩
  rcases check_spec (s := s) a with ⟨e2, a3⟩ | ⟨e2, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [apply, e1, e2, ok_bind]; rfl, fun ⟨_, _, v, _⟩ => hno v.lt⟩
  rcases level_spec h b.size with ⟨tb, e3, b1, b2⟩ | ⟨e3, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [apply, e1, e2, e3, ok_bind]; rfl,
      fun ⟨_, tb, _, v⟩ => hno ⟨tb, v.lvl, by have := v.size; omega⟩⟩
  rcases check_spec (s := s) b with ⟨e4, b3⟩ | ⟨e4, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [apply, e1, e2, e3, e4, ok_bind]; rfl, fun ⟨_, _, _, v⟩ => hno v.lt⟩
  left
  have va : s.Vec ta a 1 := ⟨a1, by omega, by omega, a3⟩
  have vb : s.Vec tb b 1 := ⟨b1, by omega, by omega, b3⟩
  have ht : max ta tb ≤ s.K2 := by omega
  obtain ⟨cx, ex⟩ := resize_ok h (Nat.le_max_left ta tb) ht va
  obtain ⟨cy, ey⟩ := resize_ok h (Nat.le_max_right ta tb) ht vb
  have sx := resize_size a (s.deg (max ta tb))
  have sy := resize_size b (s.deg (max ta tb))
  have hD := deg_max h a1 b1
  refine ⟨ta, tb, ?_⟩
  simp only [apply, e1, e2, e3, e4, ok_bind, hD]
  generalize resize a (s.deg (max ta tb)) = x at *
  generalize resize b (s.deg (max ta tb)) = y at *
  have cx' : ∀ c, c < s.deg (max ta tb) → x[c]!.toNat < s.md.p.toNat := fun c hc => by simpa using cx c hc
  have cy' : ∀ c, c < s.deg (max ta tb) → y[c]!.toNat < s.md.p.toNat := fun c hc => by simpa using cy c hc
  cases op with
  | add =>
    obtain ⟨z, h1, h2, h3, -⟩ := loop_put (s.deg (max ta tb)) 0
      (Array.replicate (s.deg (max ta tb)) (0 : UInt64)) (fun i => s.md.add x[i]! y[i]!)
      (fun i o => do put o i (s.md.add (← idx x i) (← idx y i))) (by simp)
      (fun c st hc _ _ => by rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add]; rfl)
    refine ⟨z, va, vb, h1, by simpa using h2, fun c hc => ?_, fun M => ?_⟩
    · rw [h3 c hc]; exact add_lt h (cx' c hc) (cy' c hc)
    · rw [opVal, ← ex M, ← ey M]
      simp only [Model.ev, Model.evF, ← sumN_add]
      apply sumN_congr; intro c hc
      rw [h3 c hc, M.cast_add h (cx' c hc) (cy' c hc), Nat.zero_add]; grind
  | sub =>
    obtain ⟨z, h1, h2, h3, -⟩ := loop_put (s.deg (max ta tb)) 0
      (Array.replicate (s.deg (max ta tb)) (0 : UInt64)) (fun i => s.md.sub x[i]! y[i]!)
      (fun i o => do put o i (s.md.sub (← idx x i) (← idx y i))) (by simp)
      (fun c st hc _ _ => by rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add]; rfl)
    refine ⟨z, va, vb, h1, by simpa using h2, fun c hc => ?_, fun M => ?_⟩
    · rw [h3 c hc]; exact sub_lt h (cx' c hc) (cy' c hc)
    · rw [opVal, ← ex M, ← ey M]
      simp only [Model.ev, Model.evF, ← sumN_sub]
      apply sumN_congr; intro c hc
      rw [h3 c hc, M.cast_sub h (cx' c hc) (cy' c hc), Nat.zero_add]; grind
  | mul =>
    obtain ⟨z, h1, h2, h3, -, h5⟩ := mul_ok h (max ta tb) (max ta tb) ht ht x y
      (Array.replicate (s.deg (max ta tb)) 0) sx sy (by rw [Nat.max_self]; simp) cx cy
    rw [Nat.max_self] at h3 h5
    exact ⟨z, va, vb, h1, by simpa using h2, h3, fun M => by rw [h5 M, ex M, ey M]; rfl⟩

end Shape
end WordField
