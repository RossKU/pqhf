import WordField.BatchInv
/-! `fold` and `apply`. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast

/-- The fold of `2^k` values: each round replaces the pair `(e, o)` at `2j, 2j+1` by
`e + o + (e - o) * tw(off + j) * alpha` and squares `alpha`. -/
def foldVal {S : Type} [CommRing S] (tw : Nat → S) : Nat → Nat → S → (Nat → S) → S
  | 0, _, _, v => v 0
  | k + 1, off, α, v => foldVal tw k (off + 2 ^ k) (α * α) fun j =>
      v (2 * j) + v (2 * j + 1) + (v (2 * j) - v (2 * j + 1)) * tw (off + j) * α

theorem foldVal_congr {S : Type} [CommRing S] (tw : Nat → S) (k off : Nat) (α : S) (v v' : Nat → S)
    (h : ∀ j, j < 2 ^ k → v j = v' j) : foldVal tw k off α v = foldVal tw k off α v' := by
  induction k generalizing off α v v' with
  | zero => exact h 0 (by simp)
  | succ k ih =>
    simp only [foldVal]
    apply ih; intro j hj
    rw [Nat.pow_succ] at h
    rw [h (2 * j) (by omega), h (2 * j + 1) (by omega)]

namespace Shape
variable {s : Shape}

theorem fold_round_ok (h : s.Ok) {t tt ta N : Nat} (ht : t ≤ s.K2) (htt : tt ≤ t) (hta : ta ≤ t)
    {tv a cur : Array UInt64} {len off : Nat} (vt : s.Vec tt tv (N - 1)) (as : a.size = s.deg ta)
    (ca : s.Canon (s.deg ta) a) (hcur : cur.size = s.deg t * N) (hlen : 2 * (len / 2) ≤ N)
    (hoff : off + len / 2 ≤ N - 1)
    (cc : ∀ j, j < 2 * (len / 2) → s.Canon (s.deg t) cur (j * s.deg t)) :
    ∃ z, s.fold_round t tt ta tv a len off cur = .ok z ∧ z.size = s.deg t * N ∧
      ∀ j, j < len / 2 → s.Canon (s.deg t) z (j * s.deg t) ∧ ∀ M : Model s,
        M.ev (s.deg t) z (j * s.deg t) =
          M.ev (s.deg t) cur (2 * j * s.deg t) + M.ev (s.deg t) cur ((2 * j + 1) * s.deg t) +
          (M.ev (s.deg t) cur (2 * j * s.deg t) - M.ev (s.deg t) cur ((2 * j + 1) * s.deg t)) *
            M.ev (s.deg tt) tv ((off + j) * s.deg tt) * M.ev (s.deg ta) a := by
  have d6 := deg_le6 h ht
  have m1 : max t tt = t := by omega
  have m2 : max t ta = t := by omega
  unfold fold_round
  generalize hd : s.deg t = d at *
  obtain ⟨z, h1, h2, h3, -⟩ := loop_inv (n := len / 2) (s := cur)
    (f := fun j cur => do
      let diff ← loop d zeros fun k diff => do
        put diff k (s.md.sub (← idx cur (2 * j * d + k)) (← idx cur ((2 * j + 1) * d + k)))
      let p1 ← s.mul t (← slice diff 0 d) tt (← slice tv ((off + j) * s.deg tt) (s.deg tt)) zeros
      let p2 ← s.mul t (← slice p1 0 d) ta a zeros
      loop d cur fun k cur => do
        let v := s.md.add (s.md.add (← idx cur (2 * j * d + k)) (← idx cur ((2 * j + 1) * d + k)))
          (← idx p2 k)
        put cur (j * d + k) v)
    (fun j st => st.size = d * N ∧ (∀ j', j' < j → s.Canon d st (j' * d) ∧ ∀ M : Model s,
        M.ev d st (j' * d) = M.ev d cur (2 * j' * d) + M.ev d cur ((2 * j' + 1) * d) +
          (M.ev d cur (2 * j' * d) - M.ev d cur ((2 * j' + 1) * d)) *
            M.ev (s.deg tt) tv ((off + j') * s.deg tt) * M.ev (s.deg ta) a) ∧
      ∀ i, j * d ≤ i → st[i]! = cur[i]!)
    ⟨hcur, fun _ hj => by omega, fun _ _ => rfl⟩
    (by
      intro j st hj ⟨A, B, C⟩
      have r0 : 2 * j * d + d ≤ d * N := by
        have := row_le d (show 2 * j < N by omega); rwa [Nat.mul_comm N] at this
      have r1 : (2 * j + 1) * d + d ≤ d * N := by
        have := row_le d (show 2 * j + 1 < N by omega); rwa [Nat.mul_comm N] at this
      have g0 : j * d ≤ 2 * j * d := Nat.mul_le_mul_right d (by omega)
      have g1 : j * d ≤ (2 * j + 1) * d := Nat.mul_le_mul_right d (by omega)
      have ce := cc (2 * j) (by omega)
      have co := cc (2 * j + 1) (by omega)
      have rt := vt.row (show off + j < N - 1 by omega)
      have ct := vt.canon (show off + j < N - 1 by omega)
      obtain ⟨diff, e1, z1, v1, -⟩ := loop_put d 0 zeros
        (fun k => s.md.sub cur[2 * j * d + k]! cur[(2 * j + 1) * d + k]!)
        (fun k diff => do
          put diff k (s.md.sub (← idx st (2 * j * d + k)) (← idx st ((2 * j + 1) * d + k))))
        (by rw [zeros_size]; omega)
        (fun c _ hc _ _ => by
          rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add, C _ (by omega), C _ (by omega)]; rfl)
      rw [zeros_size] at z1
      have cd : s.Canon d diff := fun c hc => by rw [v1 c hc]; exact sub_lt h (ce c hc) (co c hc)
      have ed : ∀ M : Model s, M.ev d diff = M.ev d cur (2 * j * d) - M.ev d cur ((2 * j + 1) * d) := by
        intro M
        simp only [Model.ev, Model.evF, ← sumN_sub]
        apply sumN_congr; intro c hc
        rw [v1 c hc, M.cast_sub h (ce c hc) (co c hc)]; grind
      have k1 := mul_slices h ht (show tt ≤ s.K2 by omega) (x := diff) (y := tv) (o := zeros) (i := 0)
        (j := (off + j) * s.deg tt)
      have k2 := fun p1 : Array UInt64 => mul_slices h ht (show ta ≤ s.K2 by omega) (x := p1) (y := a)
        (o := zeros) (i := 0) (j := 0)
      rw [m1, hd] at k1
      rw [m2, hd, extract_all as] at k2
      obtain ⟨p1, e2, z2, c2, v2⟩ := k1 (by omega) rt (by rw [zeros_size]; exact d6) cd ct
      rw [zeros_size] at z2
      obtain ⟨p2, e3, z3, c3, v3⟩ := k2 p1 (by omega) (by omega) (by rw [zeros_size]; exact d6) c2 ca
      rw [zeros_size] at z3
      obtain ⟨st', e4, z4, v4, w4⟩ := loop_put d (j * d) st
        (fun k => s.md.add (s.md.add cur[2 * j * d + k]! cur[(2 * j + 1) * d + k]!) p2[k]!)
        (fun k st => do
          let v := s.md.add (s.md.add (← idx st (2 * j * d + k)) (← idx st ((2 * j + 1) * d + k)))
            (← idx p2 k)
          put st (j * d + k) v)
        (by omega)
        (fun c st' hc hs hold => by
          rw [idx_ok (by omega), idx_ok (by omega), idx_ok (by omega), hold _ (by omega),
            hold _ (by omega), C _ (by omega), C _ (by omega)]; rfl)
      have c3' : ∀ c, c < d → p2[c]!.toNat < s.md.p.toNat := fun c hc => by simpa using c3 c hc
      refine ⟨st', ?_, by omega, fun j' hj' => ?_, fun i hi => ?_⟩
      · simp only [e1, ok_bind, slice_ok (show 0 + d ≤ diff.size by omega), slice_ok rt, e2,
          slice_ok (show 0 + d ≤ p1.size by omega), e3]
        exact e4
      · by_cases hjj : j' = j
        · subst hjj
          refine ⟨fun c hc => by rw [v4 c hc]; exact add_lt h (add_lt h (ce c hc) (co c hc)) (c3' c hc),
            fun M => ?_⟩
          have V3 := v3 M
          rw [v2 M, ed M] at V3
          rw [← V3]
          simp only [Model.ev, Model.evF, ← sumN_add]
          apply sumN_congr; intro c hc
          rw [v4 c hc, M.cast_add h (add_lt h (ce c hc) (co c hc)) (c3' c hc),
            M.cast_add h (ce c hc) (co c hc), Nat.zero_add]; grind
        · have fr : ∀ c, c < d → st'[j' * d + c]! = st[j' * d + c]! := fun c hc => w4 _ (row_disj d hjj hc)
          obtain ⟨g1, g2⟩ := B j' (by omega)
          exact ⟨canon_congr fr g1, fun M => by rw [M.ev_congr fr, g2 M]⟩
      · rw [Nat.add_mul] at hi
        rw [w4 i (by omega), C i (by omega)])
  exact ⟨z, h1, h2, h3⟩

theorem fold_while_ok (h : s.Ok) {t tt ta N : Nat} (ht : t ≤ s.K2) (htt : tt ≤ t) (hta : ta ≤ t)
    {tv : Array UInt64} (vt : s.Vec tt tv (N - 1)) (k : Nat) :
    ∀ (a cur : Array UInt64) (off : Nat), a.size = s.deg ta → s.Canon (s.deg ta) a →
      cur.size = s.deg t * N → off + 2 ^ k = N →
      (∀ j, j < 2 ^ k → s.Canon (s.deg t) cur (j * s.deg t)) →
      ∃ z, s.fold_while t tt ta tv a (2 ^ k) off cur = .ok z ∧ z.size = s.deg t * N ∧
        s.Canon (s.deg t) z ∧ ∀ M : Model s, M.ev (s.deg t) z =
          foldVal (fun i => M.ev (s.deg tt) tv (i * s.deg tt)) k off (M.ev (s.deg ta) a)
            fun j => M.ev (s.deg t) cur (j * s.deg t) := by
  induction k with
  | zero =>
    intro a cur off _ _ hc _ cc
    refine ⟨cur, ?_, hc, by have := cc 0 (by simp); simpa using this, fun M => by simp [foldVal]⟩
    rw [fold_while]; simp
  | succ k ih =>
    intro a cur off as ca hc hN cc
    have hp := Nat.two_pow_pos k
    have hhalf : 2 ^ (k + 1) / 2 = 2 ^ k := by rw [Nat.pow_succ]; omega
    have h2 : 2 ^ (k + 1) = 2 * 2 ^ k := by rw [Nat.pow_succ]; omega
    obtain ⟨cur', e1, z1, v1⟩ := fold_round_ok h ht htt hta (len := 2 ^ (k + 1)) (off := off) vt as ca hc
      (by omega) (by omega) (by rw [hhalf, ← h2]; exact cc)
    rw [hhalf] at v1
    -- the squaring W:522-525
    obtain ⟨a', e2, as', ca', va'⟩ : ∃ a', (if 2 ^ k > 1 then do
          let asq ← s.mul ta a ta a zeros
          slice asq 0 (s.deg ta)
        else pure a : Res (Array UInt64)) = .ok a' ∧ a'.size = s.deg ta ∧ s.Canon (s.deg ta) a' ∧
        (0 < k → ∀ M : Model s, M.ev (s.deg ta) a' = M.ev (s.deg ta) a * M.ev (s.deg ta) a) := by
      split
      · have ha := deg_le6 h (show ta ≤ s.K2 by omega)
        have key := mul_slices h (show ta ≤ s.K2 by omega) (show ta ≤ s.K2 by omega) (x := a) (y := a)
          (o := zeros) (i := 0) (j := 0)
        rw [Nat.max_self, extract_all as] at key
        obtain ⟨q, q1, q2, q3, q4⟩ := key (by omega) (by omega) (by rw [zeros_size]; exact ha) ca ca
        rw [zeros_size] at q2
        have hs : 0 + s.deg ta ≤ q.size := by omega
        exact ⟨_, by simp only [q1, ok_bind, slice_ok hs], size_ext hs, canon_extract hs q3,
          fun _ M => by rw [M.ev_extract hs, q4 M]⟩
      · rename_i hk
        refine ⟨a, rfl, as, ca, fun hk0 => absurd ?_ hk⟩
        exact Nat.one_lt_two_pow (by omega)
    obtain ⟨z, e3, z3, c3, v3⟩ := ih a' cur' (off + 2 ^ k) as' ca' z1 (by omega) (fun j hj => (v1 j hj).1)
    refine ⟨z, ?_, z3, c3, fun M => ?_⟩
    · rw [fold_while, dite_eq_left (by omega)]
      simp only [e1, ok_bind, hhalf]
      split at e2
      · rename_i hk
        rw [ite_eq_left hk, ← bind_assoc, e2]; exact e3
      · rename_i hk
        rw [ite_eq_right hk]; simp only [pure_eq_ok, Except.ok.injEq] at e2; subst e2; exact e3
    · rw [v3 M]
      simp only [foldVal]
      have E : (∀ j, j < 2 ^ k → M.ev (s.deg t) cur' (j * s.deg t) = _) := fun j hj => (v1 j hj).2 M
      cases k with
      | zero => simp only [foldVal]; exact E 0 (by simp)
      | succ k' => rw [va' (by omega) M]; exact foldVal_congr _ _ _ _ _ _ E

/-- **`fold`, all inputs.**  Either the arguments are well formed (`2^k` values with `k >= 1`,
`2^k - 1` twiddles, one `alpha`, the value at `pos` equals `expected`) and the result is the folded
value, or the call returns an error. -/
theorem fold_spec (h : s.Ok) (values twiddles alpha expected : Array UInt64) (pos : Nat) :
    (∃ k te tt ta z, 0 < k ∧ pos < 2 ^ k ∧ s.Vec te values (2 ^ k) ∧ s.Vec te expected 1 ∧
      values.extract (pos * s.deg te) (pos * s.deg te + s.deg te) = expected ∧
      s.Vec tt twiddles (2 ^ k - 1) ∧ s.Vec ta alpha 1 ∧
      s.fold values twiddles alpha expected pos = .ok z ∧ z.size = s.deg (max (max te tt) ta) ∧
      s.Canon (s.deg (max (max te tt) ta)) z ∧
      ∀ M : Model s, M.ev (s.deg (max (max te tt) ta)) z =
        foldVal (fun i => M.ev (s.deg tt) twiddles (i * s.deg tt)) k 0 (M.ev (s.deg ta) alpha)
          fun j => M.ev (s.deg te) values (j * s.deg te)) ∨
    (s.fold values twiddles alpha expected pos = .error .fail ∧
      ¬ ∃ k te tt ta, 0 < k ∧ pos < 2 ^ k ∧ s.Vec te values (2 ^ k) ∧ s.Vec te expected 1 ∧
        values.extract (pos * s.deg te) (pos * s.deg te + s.deg te) = expected ∧
        s.Vec tt twiddles (2 ^ k - 1) ∧ s.Vec ta alpha 1) := by
  -- a well-formed call determines `n = 2^k`
  have wf_n : ∀ {k te}, s.Vec te values (2 ^ k) → s.Vec te expected 1 →
      expected.size = s.deg te ∧ 0 < s.deg te ∧ values.size = 2 ^ k * expected.size ∧
      values.size / expected.size = 2 ^ k := by
    intro k te v e
    have a := v.size; have b := e.size
    rw [Nat.one_mul] at b
    have c := (deg_le h v.lvl).2
    exact ⟨b, c, by rw [a, b], by rw [a, b]; exact Nat.mul_div_cancel _ c⟩
  generalize hn : (if expected.size = 0 then 0 else values.size / expected.size) = n
  by_cases hg : expected.size = 0 ∨ values.size % expected.size ≠ 0 ∨ n < 2 ∨ ¬ isPow2 n
  · refine .inr ⟨by simp only [fold, hn, ite_eq_left hg]; rfl, ?_⟩
    rintro ⟨k, te, tt, ta, hk, _, vv, ve, -⟩
    obtain ⟨a, b, c, d⟩ := wf_n vv ve
    rw [ite_eq_right (by omega), d] at hn
    subst hn
    have hk1 : 1 < 2 ^ k := Nat.one_lt_two_pow (by omega)
    rcases hg with g | g | g | g
    · omega
    · rw [c, Nat.mul_mod_left] at g; exact g rfl
    · omega
    · apply g; simp [isPow2, Nat.log2_two_pow]
  · simp only [_root_.not_or, Decidable.not_not] at hg
    obtain ⟨g1, g2, g3, g4⟩ := hg
    have hg : ¬ (expected.size = 0 ∨ values.size % expected.size ≠ 0 ∨ n < 2 ∨ ¬ isPow2 n) := by
      simp only [_root_.not_or, Decidable.not_not]; exact ⟨g1, g2, g3, g4⟩
    rw [ite_eq_right g1] at hn
    have hsz : values.size = n * expected.size := by
      have := Nat.div_add_mod values.size expected.size
      rw [hn, g2, Nat.mul_comm] at this; omega
    obtain ⟨k, hk⟩ : ∃ k, n = 2 ^ k := by
      simp only [isPow2, decide_eq_true_eq] at g4; exact ⟨_, g4.2.symm⟩
    have hk0 : 0 < k := by
      rcases Nat.eq_zero_or_pos k with e | e
      · subst e; simp at hk; omega
      · exact e
    -- all rejections share this argument
    have rej : ∀ {P : Prop}, (∀ te tt ta, pos < n → s.Vec te values n → s.Vec te expected 1 →
        values.extract (pos * s.deg te) (pos * s.deg te + s.deg te) = expected →
        s.Vec tt twiddles (n - 1) → s.Vec ta alpha 1 → P) →
        (∃ k te tt ta, 0 < k ∧ pos < 2 ^ k ∧ s.Vec te values (2 ^ k) ∧ s.Vec te expected 1 ∧
          values.extract (pos * s.deg te) (pos * s.deg te + s.deg te) = expected ∧
          s.Vec tt twiddles (2 ^ k - 1) ∧ s.Vec ta alpha 1) → P := by
      rintro P hP ⟨k', te, tt, ta, _, b, c, d, e, f, g⟩
      have : 2 ^ k' = n := by rw [← hn]; exact (wf_n c d).2.2.2.symm
      rw [this] at b c f
      exact hP te tt ta b c d e f g
    generalize head : s.fold values twiddles alpha expected pos = R
    simp only [fold, ite_eq_right g1, hn, ite_eq_right hg] at head
    by_cases hpos : pos ≥ n
    · exact .inr ⟨by rw [← head, ite_eq_left hpos]; rfl, rej fun _ _ _ a => by omega⟩
    rw [ite_eq_right hpos] at head
    have hpos : pos < n := by omega
    rcases decode_flat_spec h values n with ⟨te, e, vv⟩ | ⟨e, hno⟩
    rotate_left
    · exact .inr ⟨by rw [← head, e]; rfl, rej fun te _ _ _ v => (hno ⟨te, v⟩).elim⟩
    have hw : expected.size = s.deg te := Nat.eq_of_mul_eq_mul_left vv.pos (hsz.symm.trans vv.size)
    rcases check_spec (s := s) expected with ⟨c, hc⟩ | ⟨c, hno⟩
    rotate_left
    · exact .inr ⟨by rw [← head, e]; simp only [ok_bind, c]; rfl, rej fun _ _ _ _ _ v => (hno v.lt).elim⟩
    have ve : s.Vec te expected 1 := ⟨vv.lvl, by omega, by omega, hc⟩
    have rp := vv.row hpos
    simp only [e, c, ok_bind, hw, slice_ok rp] at head
    by_cases hx : values.extract (pos * s.deg te) (pos * s.deg te + s.deg te) ≠ expected
    · refine .inr ⟨by rw [← head, ite_eq_left hx]; rfl, rej fun te' _ _ _ v _ x => ?_⟩
      rw [deg_inj h v.lvl vv.lvl (Nat.eq_of_mul_eq_mul_left vv.pos (v.size.symm.trans vv.size))] at x
      exact absurd x hx
    rw [ite_eq_right hx] at head
    have hx := Decidable.not_not.1 hx
    rcases decode_flat_spec h twiddles (n - 1) with ⟨tt, e2, vt⟩ | ⟨e2, hno⟩
    rotate_left
    · exact .inr ⟨by rw [← head, e2]; rfl, rej fun _ tt _ _ _ _ _ v => (hno ⟨tt, v⟩).elim⟩
    rcases decode_flat_spec h alpha 1 with ⟨ta, e3, va⟩ | ⟨e3, hno⟩
    rotate_left
    · exact .inr ⟨by rw [← head, e2]; simp only [ok_bind, e3]; rfl,
        rej fun _ _ ta _ _ _ _ _ v => (hno ⟨ta, v⟩).elim⟩
    left
    simp only [e2, e3, ok_bind] at head
    have ht : max (max te tt) ta ≤ s.K2 := by have := vv.lvl; have := vt.lvl; have := va.lvl; omega
    have hte : te ≤ max (max te tt) ta := by omega
    have htt : tt ≤ max (max te tt) ta := by omega
    have hta : ta ≤ max (max te tt) ta := by omega
    generalize ht' : max (max te tt) ta = t at *
    have dle := deg_mono h hte ht
    have ca : s.Canon (s.deg ta) alpha := by have := va.canon (i := 0) (by omega); simpa using this
    -- W:499-502, embedding of the values
    obtain ⟨cur, f1, f2, f3, -⟩ := loop_inv (n := n) (s := Array.replicate (s.deg t * n) (0 : UInt64))
      (f := fun i cur => do splice cur (i * s.deg t) (← slice values (i * s.deg te) (s.deg te)))
      (fun i st => st.size = s.deg t * n ∧ (∀ j, j < i → s.Canon (s.deg t) st (j * s.deg t) ∧
          ∀ M : Model s, M.ev (s.deg t) st (j * s.deg t) = M.ev (s.deg te) values (j * s.deg te)) ∧
        ∀ i', i * s.deg t ≤ i' → i' < s.deg t * n → st[i']! = 0)
      ⟨by simp, fun _ hj => by omega, fun i' _ hi' => get_replicate hi'⟩
      (by
        intro i st hi ⟨A, B, C⟩
        have r1 := row_le (s.deg t) hi
        rw [Nat.mul_comm n] at r1
        have r2 := vv.row hi
        obtain ⟨st', q1, q2, q3, q4⟩ := copy_ok st values (off := i * s.deg t) (i := i * s.deg te)
          (d := s.deg te) (by omega) r2
        refine ⟨st', by simp only [slice_ok r2, ok_bind, q1], by omega, fun j hj => ?_, fun i' a b => ?_⟩
        · by_cases hji : j = i
          · subst hji
            refine ⟨fun c hc => ?_, fun M => ?_⟩
            · by_cases hcd : c < s.deg te
              · rw [q3 c hcd]; exact vv.canon hi c hcd
              · rw [q4 _ (by omega), C _ (by omega) (by omega)]; exact h.md.pos
            · unfold Model.ev
              rw [M.evF_extend dle _ fun c a b => by rw [q4 _ (by omega), C _ (by omega) (by omega)]; rfl]
              exact M.evF_congr fun c hc => by rw [q3 c hc]
          · have fr : ∀ c, c < s.deg t → st'[j * s.deg t + c]! = st[j * s.deg t + c]! :=
              fun c hc => q4 _ (by have := row_disj (s.deg t) hji hc; omega)
            obtain ⟨g1, g2⟩ := B j (by omega)
            exact ⟨canon_congr fr g1, fun M => by rw [M.ev_congr fr, g2 M]⟩
        · rw [Nat.add_mul] at a
          rw [q4 _ (by omega), C _ (by omega) b])
    obtain ⟨z, w1, w2, w3, w4⟩ := fold_while_ok h ht htt hta (N := n) vt k alpha cur 0
      (by have := va.size; omega) ca f2 (by omega) (fun j hj => (f3 j (by omega)).1)
    have hz : 0 + s.deg t ≤ z.size := by have := row_le (s.deg t) vv.pos; rw [Nat.mul_comm n] at this; omega
    have res : R = .ok (z.extract 0 (0 + s.deg t)) ∧ ∀ M : Model s,
        M.ev (s.deg t) (z.extract 0 (0 + s.deg t)) =
          foldVal (fun i => M.ev (s.deg tt) twiddles (i * s.deg tt)) k 0 (M.ev (s.deg ta) alpha)
            fun j => M.ev (s.deg te) values (j * s.deg te) := by
      refine ⟨?_, fun M => ?_⟩
      · rw [← head, f1]
        simp only [ok_bind]
        rw [hk, w1]; exact slice_ok hz
      · rw [M.ev_extract hz, w4 M]
        exact foldVal_congr _ _ _ _ _ _ fun j hj => (f3 j (by omega)).2 M
    have rs := size_ext hz
    have rc := canon_extract hz w3
    subst ht'
    exact ⟨k, te, tt, ta, _, hk0, by omega, hk ▸ vv, ve, hx, hk ▸ vt, va, res.1, rs, rc, res.2⟩

end Shape
end WordField
