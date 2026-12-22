import WordField.BitProduct
/-! `batch_inv`.  Nothing here uses that `p` is prime. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast

namespace Shape
variable {s : Shape}

theorem extract_all {a : Array UInt64} {d : Nat} (h : a.size = d) : a.extract 0 (0 + d) = a := by
  rw [Nat.zero_add, ← h]; simp

/-- The test W:420 accepts exactly the representation of 1. -/
theorem one_check (h : s.Ok) {t : Nat} (ht : t ≤ s.K2) {tmp : Array UInt64} (hz : tmp.size = 6)
    (hc : s.Canon (s.deg t) tmp) :
    (tmp[0]! ≠ 1 ∨ (tmp.extract 1 (1 + (s.deg t - 1))).any (· ≠ 0) = true) ↔
      ¬ ∀ M : Model s, M.ev (s.deg t) tmp = 1 := by
  have d6 := deg_le6 h ht
  have dpos := (deg_le h ht).2
  have hs : 1 + (s.deg t - 1) ≤ tmp.size := by omega
  constructor
  · intro hbad hall
    obtain ⟨M, hM⟩ := exists_faithful h
    have h1 : (Array.replicate 6 (0 : UInt64)).setIfInBounds 0 1 = #[1, 0, 0, 0, 0, 0] := rfl
    have cu : s.Canon (s.deg t) #[1, 0, 0, 0, 0, 0] := fun c hc => by
      have := h.md.lo
      have : c = 0 ∨ c = 1 ∨ c = 2 ∨ c = 3 ∨ c = 4 ∨ c = 5 := by omega
      rcases this with rfl | rfl | rfl | rfl | rfl | rfl <;> simp <;> omega
    have eu : M.ev (s.deg t) #[1, 0, 0, 0, 0, 0] = 1 := by
      unfold Model.ev
      rw [M.evF_extend (d := 1) dpos _ fun c a b => by
        have : c = 1 ∨ c = 2 ∨ c = 3 ∨ c = 4 ∨ c = 5 := by omega
        rcases this with rfl | rfl | rfl | rfl | rfl <;> rfl]
      simp only [Model.evF, sumN, Model.mon]
      simp [Semiring.natCast_one]; grind
    have eq := hM.ext h ht hc cu ((hall M).trans eu.symm)
    simp only [Nat.zero_add] at eq
    rcases hbad with b | b
    · exact b (eq 0 dpos)
    · rw [Array.any_eq_true] at b
      obtain ⟨i, hi, hv⟩ := b
      rw [size_ext hs] at hi
      rw [← getElem!_pos _ i (by rw [size_ext hs]; exact hi), ext_get hs hi, eq (1 + i) (by omega)] at hv
      have : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 := by omega
      rcases this with rfl | rfl | rfl | rfl | rfl <;> simp at hv
  · intro hn
    refine Decidable.byContradiction fun hg => hn fun M => ?_
    rw [_root_.not_or, Decidable.not_not] at hg
    obtain ⟨g0, g1⟩ := hg
    unfold Model.ev
    rw [M.evF_extend (d := 1) dpos _ fun c a b => by
      refine Decidable.byContradiction fun hc0 => g1 ?_
      rw [Array.any_eq_true]
      refine ⟨c - 1, by rw [size_ext hs]; omega, ?_⟩
      rw [← getElem!_pos _ (c - 1) (by rw [size_ext hs]; omega), ext_get hs (by omega),
        show 1 + (c - 1) = c by omega]
      simp only [decide_eq_true_eq]
      intro hz; apply hc0; rw [Nat.zero_add, hz]; rfl]
    simp only [Model.evF, sumN, Model.mon, Nat.zero_add, g0]
    simp [Semiring.natCast_one]; grind

/-- Everything `batch_inv` does after parsing. -/
theorem batch_inv_run (h : s.Ok) (v w : Array UInt64) (n t : Nat) (vv : s.Vec t v n) (vw : s.Vec t w 1) :
    (∃ z, s.batch_inv v w n = .ok z ∧ z.size = s.deg t * n ∧
      (∀ M : Model s, (prodN n fun i => M.ev (s.deg t) v (i * s.deg t)) * M.ev (s.deg t) w = 1) ∧
      ∀ i, i < n → s.Canon (s.deg t) z (i * s.deg t) ∧
        ∀ M : Model s, M.ev (s.deg t) z (i * s.deg t) * M.ev (s.deg t) v (i * s.deg t) = 1) ∨
    (s.batch_inv v w n = .error .fail ∧
      ¬ ∀ M : Model s, (prodN n fun i => M.ev (s.deg t) v (i * s.deg t)) * M.ev (s.deg t) w = 1) := by
  have ht := vv.lvl
  have d6 := deg_le6 h ht
  have hn := vv.pos
  have wsz : w.size = s.deg t := by have := vw.size; omega
  have vsz := vv.size
  have cw : s.Canon (s.deg t) w 0 := by have := vw.canon (i := 0) (by omega); simpa using this
  have hg : ¬ w.size * n ≠ v.size := by rw [wsz, vsz, Nat.mul_comm]; simp
  have mm : max t t = t := Nat.max_self t
  have hv0 : 0 + s.deg t ≤ v.size := by have := vv.row hn; omega
  have cv0 : s.Canon (s.deg t) v 0 := by have := vv.canon hn; simpa using this
  have dn : ∀ {i}, i < n → i * s.deg t + s.deg t ≤ s.deg t * n := fun hi => by
    have := row_le (s.deg t) hi; rwa [Nat.mul_comm n] at this
  have dn0 : 0 + s.deg t ≤ s.deg t * n := by have := dn hn; omega
  simp only [batch_inv, ite_eq_right hg, decode_flat_ok h vv, decode_flat_ok h vw, ok_bind, pure_eq_ok]
  generalize hd : s.deg t = d at *
  obtain ⟨pre0, a1, a2, a3, -⟩ := copy_ok (Array.replicate (d * n) (0 : UInt64)) v (off := 0) (i := 0)
    (d := d) (by simp; omega) hv0
  obtain ⟨prev0, b1, b2, b3, -⟩ := copy_ok zeros v (off := 0) (i := 0) (d := d) (by rw [zeros_size]; omega) hv0
  rw [zeros_size] at b2
  simp only [Array.size_replicate] at a2
  -- first pass: prefix products
  obtain ⟨⟨pre, prev⟩, c1, c2, c3, c4, c5, c6⟩ := loop_inv (n := n - 1) (s := (pre0, prev0))
    (f := fun i ((pre, prev) : Array UInt64 × Array UInt64) => do
      let p ← slice pre ((i + 1) * d) d
      let p ← s.mul t (← slice prev 0 d) t (← slice v ((i + 1) * d) d) p
      return (← splice pre ((i + 1) * d) p, ← splice prev 0 p))
    (fun i st => st.1.size = d * n ∧ st.2.size = 6 ∧
      (∀ j, j ≤ i → s.Canon d st.1 (j * d) ∧
        ∀ M : Model s, M.ev d st.1 (j * d) = prodN (j + 1) fun i => M.ev d v (i * d)) ∧
      s.Canon d st.2 ∧ ∀ M : Model s, M.ev d st.2 = prodN (i + 1) fun i => M.ev d v (i * d))
    (by
      refine ⟨a2, b2, fun j hj => ?_, canon_congr b3 cv0, fun M => ?_⟩
      · have : j = 0 := by omega
        subst this
        rw [Nat.zero_mul]
        refine ⟨canon_congr a3 cv0, fun M => ?_⟩
        simp only [prodN]; rw [M.ev_congr a3, Nat.zero_mul]; grind
      · simp only [prodN]; rw [M.ev_congr b3, Nat.zero_mul]; grind)
    (by
      rintro i ⟨pre, prev⟩ hi ⟨A, B, C, D, E⟩
      simp only at A B C D E ⊢
      have hi' : i + 1 < n := by omega
      have r1 := dn hi'
      have r2 := vv.row hi'
      rw [hd] at r2
      have cv := vv.canon hi'
      rw [hd] at cv
      have key := mul_slices h ht ht (x := prev) (y := v) (o := pre.extract ((i + 1) * d) ((i + 1) * d + d))
        (i := 0) (j := (i + 1) * d)
      rw [mm, hd] at key
      obtain ⟨p, p1, p2, p3, p4⟩ := key (by omega) r2 (by rw [size_ext (by omega)]; exact Nat.le_refl _) D cv
      rw [size_ext (by omega)] at p2
      obtain ⟨pre', q1, q2, q3, q4⟩ := splice_ok pre ((i + 1) * d) p (by omega)
      obtain ⟨prev', u1, u2, u3, -⟩ := splice_ok prev 0 p (by omega)
      rw [p2] at q3 q4 u3
      have q3' : ∀ c, c < d → pre'[(i + 1) * d + c]! = p[0 + c]! := fun c hc => by rw [q3 c hc, Nat.zero_add]
      have u3' : ∀ c, c < d → prev'[0 + c]! = p[0 + c]! := fun c hc => by rw [u3 c hc, Nat.zero_add]
      have val : ∀ M : Model s, M.ev d p = prodN (i + 1 + 1) fun i => M.ev d v (i * d) := fun M => by
        rw [p4 M, E M]; rfl
      refine ⟨(pre', prev'), ?_, by simp only; omega, by simp only; omega, fun j hj => ?_,
        canon_congr u3' p3, fun M => ?_⟩
      · simp only [slice_ok (show (i + 1) * d + d ≤ pre.size by omega),
          slice_ok (show 0 + d ≤ prev.size by omega), slice_ok r2, ok_bind, p1, q1, u1, pure_eq_ok]
      · by_cases hji : j = i + 1
        · subst hji
          exact ⟨canon_congr q3' p3, fun M => by simp only; rw [M.ev_congr q3', val M]⟩
        · have fr : ∀ c, c < d → pre'[j * d + c]! = pre[j * d + c]! := fun c hc => q4 _ (row_disj d hji hc)
          obtain ⟨g1, g2⟩ := C j (by omega)
          exact ⟨canon_congr fr g1, fun M => by simp only; rw [M.ev_congr fr, g2 M]⟩
      · simp only; rw [M.ev_congr u3', val M])
  simp only at c2 c3 c4 c5 c6
  have L1 := c1
  -- the product check
  have hlast := c4 (n - 1) (Nat.le_refl _)
  rw [show n - 1 + 1 = n by omega] at hlast
  have rl := dn (show n - 1 < n by omega)
  have key := mul_slices h ht ht (x := pre) (y := w) (o := zeros) (i := (n - 1) * d) (j := 0)
  rw [mm, hd, extract_all wsz] at key
  obtain ⟨tmp, t1, t2, t3, t4⟩ := key (by omega) (by omega) (by rw [zeros_size]; exact d6) hlast.1 cw
  rw [zeros_size] at t2
  have hchk := one_check h ht t2 (by rw [hd]; exact t3)
  rw [hd] at hchk
  have ev_iff : (∀ M : Model s, M.ev d tmp = 1) ↔
      ∀ M : Model s, (prodN n fun i => M.ev d v (i * d)) * M.ev d w = 1 :=
    forall_congr' fun M => by rw [t4 M, hlast.2 M]
  rw [ev_iff] at hchk
  have step1 : ∀ {β : Type} (K : Array UInt64 × Array UInt64 → Res β),
      ((loop (n - 1) (pre0, prev0) fun i ((pre, prev) : Array UInt64 × Array UInt64) => do
        let p ← slice pre ((i + 1) * d) d
        let p ← s.mul t (← slice prev 0 d) t (← slice v ((i + 1) * d) d) p
        return (← splice pre ((i + 1) * d) p, ← splice prev 0 p)) >>= K) = K (pre, prev) :=
    fun K => by rw [L1]; rfl
  simp only [slice_ok hv0, ok_bind, a1, b1]
  by_cases hbad : tmp[0]! ≠ 1 ∨ (tmp.extract 1 (1 + (d - 1))).any (· ≠ 0) = true
  · refine .inr ⟨?_, hchk.1 hbad⟩
    refine (step1 _).trans ?_
    simp only [slice_ok (show (n - 1) * d + d ≤ pre.size by omega), ok_bind, t1,
      idx_ok (show 0 < tmp.size by omega), slice_ok (show 1 + (d - 1) ≤ tmp.size by omega)]
    rw [ite_eq_left hbad]; rfl
  · have hone : ∀ M : Model s, (prodN n fun i => M.ev d v (i * d)) * M.ev d w = 1 :=
      Classical.byContradiction fun hc => hbad (hchk.2 hc)
    left
    -- second pass
    obtain ⟨inv0, i1, i2, i3, -⟩ := splice_ok zeros 0 w (by rw [wsz, zeros_size]; omega)
    rw [zeros_size] at i2
    rw [wsz] at i3
    have i3' : ∀ c, c < d → inv0[0 + c]! = w[0 + c]! := fun c hc => by rw [i3 c hc, Nat.zero_add]
    obtain ⟨⟨out, inv, tmp'⟩, o1, o2, o3, o4, o5, o6, o7⟩ := loop_inv (n := n - 1)
      (s := (Array.replicate (d * n) (0 : UInt64), inv0, tmp))
      (f := fun k ((out, inv, tmp) : Array UInt64 × Array UInt64 × Array UInt64) => do
        let i := n - 1 - k
        let o ← slice out (i * d) d
        let o ← s.mul t (← slice inv 0 d) t (← slice pre ((i - 1) * d) d) o
        let out ← splice out (i * d) o
        let tmp ← s.mul t (← slice inv 0 d) t (← slice v (i * d) d) tmp
        let inv ← splice inv 0 (← slice tmp 0 d)
        return (out, inv, tmp))
      (fun k st => st.1.size = d * n ∧ st.2.1.size = 6 ∧ st.2.2.size = 6 ∧
        (∀ i, n - k ≤ i → i < n → s.Canon d st.1 (i * d) ∧
          ∀ M : Model s, M.ev d st.1 (i * d) * M.ev d v (i * d) = 1) ∧
        s.Canon d st.2.1 ∧
        ∀ M : Model s, M.ev d st.2.1 * (prodN (n - k) fun i => M.ev d v (i * d)) = 1)
      (by
        refine ⟨by simp, i2, t2, fun i a b => by omega, canon_congr i3' cw, fun M => ?_⟩
        simp only
        rw [M.ev_congr i3', Nat.sub_zero, CommSemiring.mul_comm]; exact hone M)
      (by
        rintro k ⟨out, inv, tmp⟩ hk ⟨A, B, C, D, E, F⟩
        simp only at A B C D E F ⊢
        generalize hi : n - 1 - k = i
        have hnk : n - k = i + 1 := by omega
        have hi1 : i < n := by omega
        have r1 := dn hi1
        have r2 := vv.row hi1
        rw [hd] at r2
        have cv := vv.canon hi1
        rw [hd] at cv
        have r3 := dn (show i - 1 < n by omega)
        obtain ⟨P1, P2⟩ := c4 (i - 1) (by omega)
        rw [show i - 1 + 1 = i by omega] at P2
        have key1 := mul_slices h ht ht (x := inv) (y := pre) (o := out.extract (i * d) (i * d + d))
          (i := 0) (j := (i - 1) * d)
        have key2 := mul_slices h ht ht (x := inv) (y := v) (o := tmp) (i := 0) (j := i * d)
        rw [mm, hd] at key1 key2
        obtain ⟨o, p1, p2, p3, p4⟩ := key1 (by omega) (by omega)
          (by rw [size_ext (by omega)]; exact Nat.le_refl _) E P1
        rw [size_ext (by omega)] at p2
        obtain ⟨tm, q1, q2, q3, q4⟩ := key2 (by omega) r2 (by omega) E cv
        obtain ⟨out', w1, w2, w3, w4⟩ := splice_ok out (i * d) o (by omega)
        rw [p2] at w3 w4
        obtain ⟨inv', x1, x2, x3, -⟩ := copy_ok inv tm (off := 0) (i := 0) (d := d) (by omega) (by omega)
        have w3' : ∀ c, c < d → out'[i * d + c]! = o[0 + c]! := fun c hc => by rw [w3 c hc, Nat.zero_add]
        refine ⟨(out', inv', tm), ?_, by simp only; omega, by simp only; omega, by simp only; omega,
          fun j hj1 hj2 => ?_, canon_congr x3 q3, fun M => ?_⟩
        · simp only [slice_ok (show i * d + d ≤ out.size by omega), slice_ok (show 0 + d ≤ inv.size by omega),
            slice_ok (show (i - 1) * d + d ≤ pre.size by omega), slice_ok r2, ok_bind, p1, w1, q1,
            slice_ok (show 0 + d ≤ tm.size by omega), x1, pure_eq_ok]
        · by_cases hji : j = i
          · subst hji
            refine ⟨canon_congr w3' p3, fun M => ?_⟩
            have F := F M
            rw [hnk] at F
            simp only [prodN] at F ⊢
            rw [M.ev_congr w3', p4 M, P2 M]
            grind
          · have fr : ∀ c, c < d → out'[j * d + c]! = out[j * d + c]! := fun c hc => w4 _ (row_disj d hji hc)
            obtain ⟨g1, g2⟩ := D j (by omega) hj2
            exact ⟨canon_congr fr g1, fun M => by simp only; rw [M.ev_congr fr, g2 M]⟩
        · have F := F M
          rw [hnk] at F
          simp only [prodN] at F ⊢
          rw [M.ev_congr x3, q4 M, show n - (k + 1) = i by omega]
          grind)
    simp only at o2 o3 o4 o5 o6 o7
    obtain ⟨z, z1, z2, z3, z4⟩ := copy_ok out inv (off := 0) (i := 0) (d := d) (by omega) (by omega)
    refine ⟨z, ?_, by omega, hone, fun i hi => ?_⟩
    · refine (step1 _).trans ?_
      simp only [slice_ok (show (n - 1) * d + d ≤ pre.size by omega), ok_bind, t1,
        idx_ok (show 0 < tmp.size by omega), slice_ok (show 1 + (d - 1) ≤ tmp.size by omega)]
      rw [ite_eq_right hbad]
      simp only [i1, ok_bind]
      refine (congrArg (fun r : Res (Array UInt64 × Array UInt64 × Array UInt64) =>
        r.bind fun x => (slice x.2.1 0 d).bind fun y => splice x.1 0 y) o1).trans ?_
      simp only [ok_bind', slice_ok (show 0 + d ≤ inv.size by omega), z1]
    · by_cases hi0 : i = 0
      · subst hi0
        rw [Nat.zero_mul]
        refine ⟨canon_congr z3 o6, fun M => ?_⟩
        have := o7 M
        rw [show n - (n - 1) = 0 + 1 by omega] at this
        simp only [prodN, Nat.zero_mul] at this
        rw [M.ev_congr z3]; grind
      · have fr : ∀ c, c < d → z[i * d + c]! = out[i * d + c]! := fun c hc =>
          z4 _ (by have := row_disj d hi0 hc; omega)
        obtain ⟨g1, g2⟩ := o5 i (by omega) hi
        exact ⟨canon_congr fr g1, fun M => by rw [M.ev_congr fr, g2 M]⟩

/-- **`batch_inv`, all inputs, `p` not assumed prime.**  Either `v` holds `n` canonical elements,
`w` one element of the same level with `(v_0 ... v_(n-1)) * w = 1`, and result `i` is an inverse
of `v_i`; or the call returns an error. -/
theorem batch_inv_spec (h : s.Ok) (v w : Array UInt64) (n : Nat) :
    (∃ t z, s.Vec t v n ∧ s.Vec t w 1 ∧ s.batch_inv v w n = .ok z ∧ z.size = s.deg t * n ∧
      (∀ M : Model s, (prodN n fun i => M.ev (s.deg t) v (i * s.deg t)) * M.ev (s.deg t) w = 1) ∧
      ∀ i, i < n → s.Canon (s.deg t) z (i * s.deg t) ∧
        ∀ M : Model s, M.ev (s.deg t) z (i * s.deg t) * M.ev (s.deg t) v (i * s.deg t) = 1) ∨
    (s.batch_inv v w n = .error .fail ∧
      ¬ ∃ t, s.Vec t v n ∧ s.Vec t w 1 ∧
        ∀ M : Model s, (prodN n fun i => M.ev (s.deg t) v (i * s.deg t)) * M.ev (s.deg t) w = 1) := by
  by_cases hv : ∃ t, s.Vec t v n ∧ s.Vec t w 1
  · obtain ⟨t, vv, vw⟩ := hv
    rcases batch_inv_run h v w n t vv vw with ⟨z, a, b, c, d⟩ | ⟨a, b⟩
    · exact .inl ⟨t, z, vv, vw, a, b, c, d⟩
    · refine .inr ⟨a, ?_⟩
      rintro ⟨t', vv', _, hall⟩
      have : t' = t := deg_inj h vv'.lvl vv.lvl
        (Nat.eq_of_mul_eq_mul_left vv.pos (vv'.size.symm.trans vv.size))
      subst this; exact b hall
  · refine .inr ⟨?_, fun ⟨t, a, b, _⟩ => hv ⟨t, a, b⟩⟩
    by_cases hg : w.size * n ≠ v.size
    · simp only [batch_inv, ite_eq_left hg]; rfl
    · rcases decode_flat_spec h v n with ⟨t, e, vv⟩ | ⟨e, _⟩
      · rcases decode_flat_spec h w 1 with ⟨t', e', vw⟩ | ⟨e', _⟩
        · exfalso; apply hv
          refine ⟨t, vv, ?_⟩
          have : t' = t := by
            apply deg_inj h vw.lvl vv.lvl
            apply Nat.eq_of_mul_eq_mul_left vv.pos
            have a := vv.size; have b := vw.size
            rw [Nat.one_mul] at b
            rw [← a, ← b, Nat.mul_comm]; exact Decidable.not_not.1 hg
          rwa [this] at vw
        · simp only [batch_inv, ite_eq_right hg, e, e', ok_bind, pure_eq_ok]; rfl
      · simp only [batch_inv, ite_eq_right hg, e, pure_eq_ok]; rfl

end Shape
end WordField
