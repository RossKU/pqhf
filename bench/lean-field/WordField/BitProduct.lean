import WordField.Vec
/-! `bit_product`, and helpers shared with `batch_inv` and `fold`. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast

theorem Shape.zeros_size : Shape.zeros.size = 6 := rfl

@[simp] theorem mk_match {α β γ : Type} (a : α) (b : β) (f : α → β → γ) :
    (match (a, b) with | (x, y) => f x y) = f a b := rfl

namespace Shape
variable {s : Shape}

theorem decode_flat_ok (h : s.Ok) {a : Array UInt64} {n t : Nat} (v : s.Vec t a n) :
    s.decode_flat a n = .ok t := by
  rcases decode_flat_spec h a n with ⟨t', e, v'⟩ | ⟨_, e⟩
  · rw [e, deg_inj h v'.lvl v.lvl (Nat.eq_of_mul_eq_mul_left v.pos (v'.size.symm.trans v.size))]
  · exact absurd ⟨t, v⟩ e

/-- `mul` applied to two sub-slices. -/
theorem mul_slices (h : s.Ok) {tx ty : Nat} (hx : tx ≤ s.K2) (hy : ty ≤ s.K2) {x y o : Array UInt64}
    {i j : Nat} (hi : i + s.deg tx ≤ x.size) (hj : j + s.deg ty ≤ y.size)
    (ho : s.deg (max tx ty) ≤ o.size) (cx : s.Canon (s.deg tx) x i) (cy : s.Canon (s.deg ty) y j) :
    ∃ z, s.mul tx (x.extract i (i + s.deg tx)) ty (y.extract j (j + s.deg ty)) o = .ok z ∧
      z.size = o.size ∧ s.Canon (s.deg (max tx ty)) z ∧
      ∀ M : Model s, M.ev (s.deg (max tx ty)) z = M.ev (s.deg tx) x i * M.ev (s.deg ty) y j := by
  obtain ⟨z, a, b, c, -, e⟩ := mul_ok h tx ty hx hy _ _ o (size_ext hi) (size_ext hj) ho
    (canon_extract hi cx) (canon_extract hj cy)
  exact ⟨z, a, b, c, fun M => by rw [e M, M.ev_extract hi, M.ev_extract hj]⟩

/-- `dst[off..off + d].copy_from_slice(&src[i..i + d])` -/
theorem copy_ok (dst src : Array UInt64) {off i d : Nat} (h1 : off + d ≤ dst.size)
    (h2 : i + d ≤ src.size) :
    ∃ z, splice dst off (src.extract i (i + d)) = .ok z ∧ z.size = dst.size ∧
      (∀ c, c < d → z[off + c]! = src[i + c]!) ∧ (∀ j, j < off ∨ off + d ≤ j → z[j]! = dst[j]!) := by
  have hs := size_ext h2
  obtain ⟨z, a, b, c, e⟩ := splice_ok dst off (src.extract i (i + d)) (by omega)
  rw [hs] at c e
  exact ⟨z, a, b, fun k hk => by rw [c k hk, ext_get h2 hk], e⟩

theorem bit_iff (q : UInt64) (k : Nat) (hk : k < 64) :
    (q >>> UInt64.ofNat k) &&& 1 = 1 ↔ q.toNat.testBit k = true := by
  have e : ((q >>> UInt64.ofNat k) &&& 1).toNat = q.toNat / 2 ^ k % 2 := by
    rw [UInt64.toNat_and, UInt64.toNat_shiftRight, UInt64.toNat_ofNat', Nat.mod_eq_of_lt (by omega : k < 2 ^ 64),
      Nat.mod_eq_of_lt hk, Nat.shiftRight_eq_div_pow]
    exact Nat.and_two_pow_sub_one_eq_mod _ 1
  rw [← UInt64.toNat_inj, e, Nat.testBit_eq_decide_div_mod_eq]
  simp

theorem shift_iff (q : UInt64) (k : Nat) (hk : k < 64) :
    q >>> UInt64.ofNat k ≠ 0 ↔ 2 ^ k ≤ q.toNat := by
  have e : (q >>> UInt64.ofNat k).toNat = q.toNat / 2 ^ k := by
    rw [UInt64.toNat_shiftRight, UInt64.toNat_ofNat', Nat.mod_eq_of_lt (by omega : k < 2 ^ 64),
      Nat.mod_eq_of_lt hk, Nat.shiftRight_eq_div_pow]
  rw [ne_eq, ← UInt64.toNat_inj, e, UInt64.toNat_zero, Nat.div_eq_zero_iff_lt (Nat.two_pow_pos k)]
  omega

/-- The value `bit_product` must return in row `r`. -/
def bitVal (ti tb : Nat) (init bases : Array UInt64) (q : UInt64) (lo n : Nat) (M : Model s) (r : Nat) :
    M.S :=
  M.ev (s.deg ti) init (r * s.deg ti) *
    prodN n fun i => if q.toNat.testBit (lo + i) then M.ev (s.deg tb) bases ((r * n + i) * s.deg tb) else 1

theorem bit_product_run (h : s.Ok) (init bases : Array UInt64) (q : UInt64) (lo n m ti tb : Nat)
    (hg : ¬ (n = 0 ∨ m = 0 ∨ lo + n > 63 ∨ q >>> UInt64.ofNat (lo + n) ≠ 0))
    (vi : s.Vec ti init m) (vb : s.Vec tb bases (n * m)) :
    ∃ z, s.bit_product init bases q lo n m = .ok z ∧ z.size = s.deg (max ti tb) * m ∧
      ∀ r, r < m → s.Canon (s.deg (max ti tb)) z (r * s.deg (max ti tb)) ∧
        ∀ M : Model s, M.ev (s.deg (max ti tb)) z (r * s.deg (max ti tb)) =
          bitVal ti tb init bases q lo n M r := by
  have hmax : max ti tb ≤ s.K2 := by have := vi.lvl; have := vb.lvl; omega
  have d6 := deg_le6 h hmax
  have dle := deg_mono h (Nat.le_max_left ti tb) hmax
  have hm2 : max (max ti tb) tb = max ti tb := by omega
  simp only [bit_product, ite_eq_right hg, decode_flat_ok h vi, decode_flat_ok h vb, ok_bind, pure_eq_ok]
  generalize hT : max ti tb = t at *
  obtain ⟨⟨out, x1, x2⟩, h1, h2, h3⟩ := loop_rows (s := s) (σ := Array UInt64 × Array UInt64 × Array UInt64)
    (fun st => st.1) (fun st => st.2.1.size = 6 ∧ st.2.2.size = 6) m (s.deg t)
    (Array.replicate (s.deg t * m) (0 : UInt64), zeros, zeros)
    (fun r (out, acc, tmp) => do
      let acc ← loop (s.deg t) acc fun c acc => put acc c 0
      let acc ← splice acc 0 (← slice init (r * s.deg ti) (s.deg ti))
      let (acc, tmp) ← loop n (acc, tmp) fun i (acc, tmp) => do
        if (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1 then
          let tmp ← s.mul t (← slice acc 0 (s.deg t)) tb (← slice bases ((r * n + i) * s.deg tb) (s.deg tb)) tmp
          return (← splice acc 0 (← slice tmp 0 (s.deg t)), tmp)
        else return (acc, tmp)
      return (← splice out (r * s.deg t) (← slice acc 0 (s.deg t)), acc, tmp))
    (bitVal ti tb init bases q lo n) (by simp) ⟨rfl, rfl⟩
    (by
      rintro r ⟨out, acc, tmp⟩ hr hos ⟨ha, ht⟩
      simp only at hos ha ht ⊢
      have hR := row_le (s.deg t) hr
      rw [Nat.mul_comm m] at hR
      obtain ⟨a1, e1, z1, v1, -⟩ := loop_put (s.deg t) 0 acc (fun _ => (0 : UInt64))
        (fun c acc => put acc c 0) (by omega) (fun c st _ _ _ => by rw [Nat.zero_add])
      have hi := vi.row hr
      obtain ⟨a2, e2, z2, v2, w2⟩ := copy_ok a1 init (off := 0) (i := r * s.deg ti) (d := s.deg ti)
        (by omega) hi
      have C2 : s.Canon (s.deg t) a2 := fun c hc => by
        by_cases hcd : c < s.deg ti
        · rw [v2 c hcd]; exact vi.canon hr c hcd
        · rw [w2 _ (by omega), v1 c hc]; exact h.md.pos
      have E2 : ∀ M : Model s, M.ev (s.deg t) a2 = M.ev (s.deg ti) init (r * s.deg ti) := fun M => by
        unfold Model.ev
        rw [M.evF_extend dle _ fun c h1 h2 => by rw [w2 _ (by omega), v1 c h2]; rfl]
        exact M.evF_congr fun c hc => by rw [v2 c hc]
      obtain ⟨⟨a3, t3⟩, e3, z3, z3', c3, v3⟩ := loop_inv (n := n) (s := (a2, tmp))
        (f := fun i ((acc, tmp) : Array UInt64 × Array UInt64) => do
          if (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1 then
            let tmp ← s.mul t (← slice acc 0 (s.deg t)) tb (← slice bases ((r * n + i) * s.deg tb) (s.deg tb)) tmp
            return (← splice acc 0 (← slice tmp 0 (s.deg t)), tmp)
          else return (acc, tmp))
        (fun i st => st.1.size = 6 ∧ st.2.size = 6 ∧ s.Canon (s.deg t) st.1 ∧
          ∀ M : Model s, M.ev (s.deg t) st.1 = M.ev (s.deg ti) init (r * s.deg ti) *
            prodN i fun i => if q.toNat.testBit (lo + i) then
              M.ev (s.deg tb) bases ((r * n + i) * s.deg tb) else 1)
        ⟨by simp only; omega, ht, C2, fun M => by rw [E2 M]; simp only [prodN]; grind⟩
        (by
          rintro i ⟨acc, tmp⟩ hi ⟨A, B, C, D⟩
          simp only at A B C D ⊢
          have hb := bit_iff q (lo + i) (by omega)
          by_cases hbit : (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1
          · have hrn : r * n + i < n * m := by have := row_le n hr; rw [Nat.mul_comm n m]; omega
            have rb := vb.row hrn
            obtain ⟨p, p1, p2, p3, p4⟩ := mul_slices h hmax vb.lvl (x := acc) (y := bases) (o := tmp)
              (i := 0) (by omega) rb (by rw [hm2]; omega) C (vb.canon hrn)
            rw [hm2] at p3 p4
            obtain ⟨a', q1, q2, q3, -⟩ := copy_ok acc p (off := 0) (i := 0) (d := s.deg t) (by omega) (by omega)
            refine ⟨(a', p), ?_, by simp only; omega, by simp only; omega, canon_congr q3 p3, fun M => ?_⟩
            · simp only [hbit, ite_true, slice_ok (show 0 + s.deg t ≤ acc.size by omega), slice_ok rb, ok_bind,
                p1, slice_ok (show 0 + s.deg t ≤ p.size by omega), q1, pure_eq_ok]
            · simp only
              rw [M.ev_congr q3, p4 M, D M]
              simp only [prodN, hb.1 hbit, ite_true]; grind
          · refine ⟨(acc, tmp), ?_, A, B, C, fun M => ?_⟩
            · simp only [hbit, ite_false, pure_eq_ok]
            · simp only
              rw [D M]
              have : q.toNat.testBit (lo + i) = false := by
                cases hq : q.toNat.testBit (lo + i)
                · rfl
                · exact absurd (hb.2 hq) hbit
              simp only [prodN, this]; grind)
      simp only at z3 z3' c3 v3
      obtain ⟨o', q1, q2, q3, q4⟩ := copy_ok out a3 (off := r * s.deg t) (i := 0) (d := s.deg t)
        (by omega) (by omega)
      refine ⟨(o', a3, t3), ?_, ⟨z3, z3'⟩, by simp only; omega, canon_congr q3 c3, fun M => ?_, q4⟩
      · simp only [e1, ok_bind, slice_ok hi, e2]
        rw [e3]
        simp only [ok_bind, slice_ok (show 0 + s.deg t ≤ a3.size by omega), q1, pure_eq_ok]
      · simp only
        rw [M.ev_congr q3, v3 M]; rfl)
  refine ⟨out, ?_, h2, h3⟩
  exact congrArg (fun r : Res _ => r.bind fun x => .ok x.1) h1

/-- **`bit_product`, all inputs.**  Either the arguments are accepted and row `r` of the result
is `init_r * prod { base_(r,i) : bit lo + i of q is 1 }`, or the call returns an error. -/
theorem bit_product_spec (h : s.Ok) (init bases : Array UInt64) (q : UInt64) (lo n m : Nat) :
    (∃ ti tb z, 0 < n ∧ lo + n ≤ 63 ∧ q.toNat < 2 ^ (lo + n) ∧
      s.Vec ti init m ∧ s.Vec tb bases (n * m) ∧ s.bit_product init bases q lo n m = .ok z ∧
      z.size = s.deg (max ti tb) * m ∧
      ∀ r, r < m → s.Canon (s.deg (max ti tb)) z (r * s.deg (max ti tb)) ∧
        ∀ M : Model s, M.ev (s.deg (max ti tb)) z (r * s.deg (max ti tb)) =
          bitVal ti tb init bases q lo n M r) ∨
    (s.bit_product init bases q lo n m = .error .fail ∧
      ¬ (0 < n ∧ lo + n ≤ 63 ∧ q.toNat < 2 ^ (lo + n) ∧ ∃ ti tb, s.Vec ti init m ∧ s.Vec tb bases (n * m))) := by
  by_cases hg : n = 0 ∨ m = 0 ∨ lo + n > 63 ∨ q >>> UInt64.ofNat (lo + n) ≠ 0
  · refine .inr ⟨by simp only [bit_product, ite_eq_left hg]; rfl, ?_⟩
    rintro ⟨a, b, c, ti, tb, v, -⟩
    have := v.pos
    rcases hg with g | g | g | g
    · omega
    · omega
    · omega
    · rw [shift_iff q _ (by omega)] at g; omega
  · have hq : 0 < n ∧ lo + n ≤ 63 ∧ q.toNat < 2 ^ (lo + n) := by
      have a : 0 < n ∧ lo + n ≤ 63 := by omega
      refine ⟨a.1, a.2, Nat.lt_of_not_le fun hc => hg ?_⟩
      exact .inr (.inr (.inr ((shift_iff q _ (by omega)).2 hc)))
    rcases decode_flat_spec h init m with ⟨ti, e, vi⟩ | ⟨e, hn⟩
    · rcases decode_flat_spec h bases (n * m) with ⟨tb, e', vb⟩ | ⟨e', hn⟩
      · obtain ⟨z, h1, h2, h3⟩ := bit_product_run h init bases q lo n m ti tb hg vi vb
        exact .inl ⟨ti, tb, z, hq.1, hq.2.1, hq.2.2, vi, vb, h1, h2, h3⟩
      · refine .inr ⟨by simp only [bit_product, ite_eq_right hg, e, e', ok_bind, pure_eq_ok]; rfl, ?_⟩
        rintro ⟨_, _, _, _, tb, _, v⟩; exact hn ⟨tb, v⟩
    · refine .inr ⟨by simp only [bit_product, ite_eq_right hg, e, pure_eq_ok]; rfl, ?_⟩
      rintro ⟨_, _, _, ti, _, v, _⟩; exact hn ⟨ti, v⟩

end Shape
end WordField
