import WordField.Std
/-! Operand parsing at word level, and `dot`. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast

theorem row_le {r m : Nat} (d : Nat) (h : r < m) : r * d + d ≤ m * d := by
  have := Nat.mul_le_mul_right d (show r + 1 ≤ m from h); rw [Nat.add_mul] at this; omega

theorem row_disj {r r' : Nat} (d : Nat) (h : r ≠ r') {c : Nat} (hc : c < d) :
    r * d + c < r' * d ∨ r' * d + d ≤ r * d + c := by
  rcases Nat.lt_or_gt_of_ne h with h | h
  · have := row_le d h; omega
  · have := row_le d h; omega

/-- A selection of operands by `if` followed by a common continuation. -/
theorem ite_sel {γ δ β : Type} {p : Prop} [Decidable p] {A B : Res γ} {f g : γ → δ} {K : δ → Res β}
    {v : δ} (h : (if p then (do let x ← A; pure (f x)) else (do let x ← B; pure (g x))) = Except.ok v) :
    (if p then (do let x ← A; let y ← pure (f x); K y) else (do let x ← B; let y ← pure (g x); K y))
      = K v := by
  split at h <;> rename_i hp
  · rw [ite_eq_left hp]
    cases A with
    | error e => simp at h
    | ok x => simp at h; simp [h]
  · rw [ite_eq_right hp]
    cases B with
    | error e => simp at h
    | ok x => simp at h; simp [h]

namespace Shape
variable {s : Shape}

/-- `a` holds `count >= 1` canonical elements of level `t`. -/
structure Vec (s : Shape) (t : Nat) (a : Array UInt64) (count : Nat) : Prop where
  lvl : t ≤ s.K2
  pos : 0 < count
  size : a.size = count * s.deg t
  lt : ∀ i, i < a.size → a[i]!.toNat < s.md.p.toNat

theorem Vec.canon {t : Nat} {a : Array UInt64} {n : Nat} (h : s.Vec t a n) {i : Nat} (hi : i < n) :
    s.Canon (s.deg t) a (i * s.deg t) := fun c hc => by
  have := row_le (s.deg t) hi
  exact h.lt _ (by rw [h.size]; omega)

theorem Vec.row {t : Nat} {a : Array UInt64} {n : Nat} (h : s.Vec t a n) {i : Nat} (hi : i < n) :
    i * s.deg t + s.deg t ≤ a.size := by rw [h.size]; exact row_le _ hi

theorem level_spec (h : s.Ok) (w : Nat) :
    (∃ t, s.level w = .ok t ∧ t ≤ s.K2 ∧ w = s.deg t) ∨
    (s.level w = .error .fail ∧ ¬ ∃ t, t ≤ s.K2 ∧ w = s.deg t) := by
  have hd := h.dims
  unfold level
  split
  · rename_i h1; exact .inl ⟨2, rfl, by omega, h1.2⟩
  · rename_i h1
    split
    · rename_i h2; exact .inl ⟨1, rfl, by omega, h2⟩
    · rename_i h2
      split
      · rename_i h3; exact .inl ⟨0, rfl, by omega, h3⟩
      · rename_i h3
        refine .inr ⟨rfl, ?_⟩
        rintro ⟨t, ht, e⟩
        have : t = 0 ∨ t = 1 ∨ t = 2 := by omega
        rcases this with rfl | rfl | rfl
        · exact h3 e
        · exact h2 e
        · exact h1 ⟨by omega, e⟩

theorem shape_spec (h : s.Ok) (len n : Nat) :
    (∃ t, s.shape len n = .ok t ∧ t ≤ s.K2 ∧ 0 < n ∧ len = n * s.deg t) ∨
    (s.shape len n = .error .fail ∧ ¬ ∃ t, t ≤ s.K2 ∧ 0 < n ∧ len = n * s.deg t) := by
  unfold shape
  split
  · rename_i h1
    refine .inr ⟨rfl, ?_⟩
    rintro ⟨t, _, hn, e⟩
    rcases h1 with h1 | h1
    · omega
    · exact h1 (by rw [e]; exact Nat.mul_mod_right _ _)
  · rename_i h1
    have hn : 0 < n := by omega
    have he : n * (len / n) = len := by
      have := Nat.div_add_mod len n; omega
    rcases level_spec h (len / n) with ⟨t, a, b, c⟩ | ⟨a, b⟩
    · exact .inl ⟨t, a, b, hn, by rw [← c, he]⟩
    · refine .inr ⟨a, ?_⟩
      rintro ⟨t, ht, _, e⟩
      exact b ⟨t, ht, by rw [e]; exact Nat.mul_div_cancel_left _ hn⟩

theorem check_spec (a : Array UInt64) :
    (s.check a = .ok () ∧ ∀ i, i < a.size → a[i]!.toNat < s.md.p.toNat) ∨
    (s.check a = .error .fail ∧ ¬ ∀ i, i < a.size → a[i]!.toNat < s.md.p.toNat) := by
  unfold check
  split
  · rename_i h
    rw [Array.any_eq_true] at h
    obtain ⟨i, hi, hv⟩ := h
    refine .inr ⟨rfl, fun hc => ?_⟩
    have := hc i hi
    rw [getElem!_pos a i hi] at this
    simp [UInt64.le_iff_toNat_le] at hv
    omega
  · rename_i h
    refine .inl ⟨rfl, fun i hi => ?_⟩
    rw [getElem!_pos a i hi]
    apply Nat.lt_of_not_le
    intro hc
    apply h
    rw [Array.any_eq_true]
    exact ⟨i, hi, by simpa [UInt64.le_iff_toNat_le] using hc⟩

/-- `shape` followed by the range check accepts exactly the vectors of `n` canonical elements. -/
theorem decode_flat_spec (h : s.Ok) (a : Array UInt64) (n : Nat) :
    (∃ t, s.decode_flat a n = .ok t ∧ s.Vec t a n) ∨
    (s.decode_flat a n = .error .fail ∧ ¬ ∃ t, s.Vec t a n) := by
  unfold decode_flat
  rcases shape_spec h a.size n with ⟨t, e, h1, h2, h3⟩ | ⟨e, hn⟩
  · rcases check_spec (s := s) a with ⟨c, h4⟩ | ⟨c, h4⟩
    · exact .inl ⟨t, by simp [e, c], ⟨h1, h2, h3, h4⟩⟩
    · exact .inr ⟨by simp [e, c], fun ⟨_, hv⟩ => h4 hv.lt⟩
  · exact .inr ⟨by simp [e], fun ⟨t, hv⟩ => hn ⟨t, hv.lvl, hv.pos, hv.size⟩⟩

theorem deg_inj (h : s.Ok) {t t' : Nat} (ht : t ≤ s.K2) (ht' : t' ≤ s.K2) (e : s.deg t = s.deg t') :
    t = t' := by
  rcases h.dims with ⟨h1 | h1, h2 | h2⟩ <;> rw [h2] at ht ht' <;>
    (have a : t = 0 ∨ t = 1 ∨ t = 2 := by omega) <;>
    (have b : t' = 0 ∨ t' = 1 ∨ t' = 2 := by omega) <;>
    rcases a with rfl | rfl | rfl <;> rcases b with rfl | rfl | rfl <;>
    simp [deg, h1, h2] at e <;> omega

theorem deg_mono (h : s.Ok) {t t' : Nat} (ht : t ≤ t') (ht' : t' ≤ s.K2) : s.deg t ≤ s.deg t' := by
  rcases h.dims with ⟨h1 | h1, h2 | h2⟩ <;> rw [h2] at ht' <;>
    (have a : t = 0 ∨ t = 1 ∨ t = 2 := by omega) <;>
    (have b : t' = 0 ∨ t' = 1 ∨ t' = 2 := by omega) <;>
    rcases a with rfl | rfl | rfl <;> rcases b with rfl | rfl | rfl <;>
    simp [deg, h1, h2] <;> omega

theorem deg_max (h : s.Ok) {t t' : Nat} (ht : t ≤ s.K2) (ht' : t' ≤ s.K2) :
    max (s.deg t) (s.deg t') = s.deg (max t t') := by
  rcases Nat.le_total t t' with a | a
  · rw [Nat.max_eq_right a, Nat.max_eq_right (deg_mono h a ht')]
  · rw [Nat.max_eq_left a, Nat.max_eq_left (deg_mono h a ht)]

theorem deg_le6 (h : s.Ok) {t : Nat} (ht : t ≤ s.K2) : s.deg t ≤ 6 := by
  have := (deg_le h ht).1
  rcases h.dims with ⟨h1 | h1, h2 | h2⟩ <;> rw [h1, h2] at this <;> omega

/-- Loop over output rows of width `d`.  `I` is an invariant of the rest of the state. -/
theorem loop_rows {σ : Type} (out : σ → Array UInt64) (I : σ → Prop) (m d : Nat) (s0 : σ)
    (f : Nat → σ → Res σ) (V : (M : Model s) → Nat → M.S) (hsz : (out s0).size = d * m) (h0 : I s0)
    (hf : ∀ r st, r < m → (out st).size = d * m → I st → ∃ st', f r st = .ok st' ∧ I st' ∧
      (out st').size = d * m ∧ s.Canon d (out st') (r * d) ∧
      (∀ M : Model s, M.ev d (out st') (r * d) = V M r) ∧
      ∀ j, j < r * d ∨ r * d + d ≤ j → (out st')[j]! = (out st)[j]!) :
    ∃ z, loop m s0 f = .ok z ∧ (out z).size = d * m ∧
      ∀ r, r < m → s.Canon d (out z) (r * d) ∧ ∀ M : Model s, M.ev d (out z) (r * d) = V M r := by
  obtain ⟨z, h1, h2, -, h4⟩ := loop_inv (n := m) (s := s0) (f := f)
    (fun i st => (out st).size = d * m ∧ I st ∧ ∀ r, r < i → s.Canon d (out st) (r * d) ∧
      ∀ M : Model s, M.ev d (out st) (r * d) = V M r)
    ⟨hsz, h0, fun _ h => by omega⟩
    (by
      intro i st hi ⟨a, b, c⟩
      obtain ⟨st', e1, e2, e3, e4, e5, e6⟩ := hf i st hi a b
      refine ⟨st', e1, e3, e2, fun r hr => ?_⟩
      by_cases hri : r = i
      · subst hri; exact ⟨e4, e5⟩
      · have fr : ∀ c, c < d → (out st')[r * d + c]! = (out st)[r * d + c]! :=
          fun c hc => e6 _ (row_disj d hri hc)
        obtain ⟨c1, c2⟩ := c r (by omega)
        exact ⟨canon_congr fr c1, fun M => by rw [M.ev_congr fr]; exact c2 M⟩)
  exact ⟨z, h1, h2, h4⟩

theorem u128_add {a : BitVec 128} {x : UInt64} (h : a.toNat + x.toNat < 2 ^ 128) :
    (a + u128 x).toNat = a.toNat + x.toNat := by
  rw [BitVec.toNat_add, u128_toNat, Nat.mod_eq_of_lt h]

/-- Lazy `u128` accumulation (W:368-379): `n` products of a level-`tw` element by a base-field
scalar, reduced once.  No overflow for `n < 2^66`. -/
theorem dot_scalar_row (h : s.Ok) (d n : Nat) (hd : d ≤ 6) (hd0 : 0 < d) (hn : n < 2 ^ 66)
    (wide narrow : Array UInt64)
    (hw : wide.size = n * d) (hna : narrow.size = n)
    (cw : ∀ i, i < wide.size → wide[i]!.toNat < s.md.p.toNat)
    (cn : ∀ i, i < n → narrow[i]!.toNat < s.md.p.toNat) :
    ∃ acc : Array (BitVec 128),
      loop (min (wide.size / d) narrow.size) (Array.replicate MAX_DEGREE (0 : BitVec 128)) (fun i acc => do
          let w ← slice wide (i * d) d
          let x ← idx narrow i
          loop (min MAX_DEGREE w.size) acc fun c acc => do
            put acc c ((← idx acc c) + u128 ((← idx w c) * x))) = .ok acc ∧
      acc.size = 6 ∧ ∀ M : Model s, M.evF d (fun c => acc[c]!.toNat) =
        sumN n fun i => M.ev d wide (i * d) * M.ev 1 narrow i := by
  have hp := h.md.hi
  rw [hw, Nat.mul_div_cancel _ hd0, hna, Nat.min_self]
  obtain ⟨acc, h1, h2, -, h4⟩ := loop_inv (n := n) (s := Array.replicate MAX_DEGREE (0 : BitVec 128))
    (f := fun i acc => do
          let w ← slice wide (i * d) d
          let x ← idx narrow i
          loop (min MAX_DEGREE w.size) acc fun c acc => do
            put acc c ((← idx acc c) + u128 ((← idx w c) * x)))
    (fun i acc => acc.size = 6 ∧ (∀ c, c < d → acc[c]!.toNat ≤ i * 2 ^ 62) ∧
      ∀ M : Model s, M.evF d (fun c => acc[c]!.toNat) =
        sumN i fun i => M.ev d wide (i * d) * M.ev 1 narrow i)
    ⟨by simp [MAX_DEGREE], fun c hc => by rw [get_replicate (by simp [MAX_DEGREE]; omega)]; simp,
      fun M => by
        rw [M.evF_congr (g := fun _ => 0) fun c hc => by
          rw [get_replicate (by simp [MAX_DEGREE]; omega)]; simp]
        exact M.evF_zero d⟩
    (by
      intro i acc hi ⟨a, b, c⟩
      have hrow := row_le d hi
      have wsz : (wide.extract (i * d) (i * d + d)).size = d := size_ext (by omega)
      have wv : ∀ c, c < d → (wide.extract (i * d) (i * d + d))[c]! = wide[i * d + c]! :=
        fun c hc => ext_get (by omega) hc
      have pr : ∀ c, c < d → (wide[i * d + c]! * narrow[i]!).toNat = wide[i * d + c]!.toNat * narrow[i]!.toNat ∧
          wide[i * d + c]!.toNat * narrow[i]!.toNat < 2 ^ 62 :=
        fun c hc => mul_nat hp (cw _ (by omega)) (cn i hi)
      obtain ⟨acc', e1, e2, e3, -⟩ := loop_put d 0 acc
        (fun c => acc[c]! + u128 (wide[i * d + c]! * narrow[i]!))
        (fun c acc => do put acc c ((← idx acc c) + u128 ((← idx (wide.extract (i * d) (i * d + d)) c) * narrow[i]!)))
        (by omega)
        (fun c st hc hs hold => by
          rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add, hold c (by omega)]
          simp only [ok_bind]; rw [wv c hc])
      have val : ∀ c, c < d → acc'[c]!.toNat = acc[c]!.toNat + wide[i * d + c]!.toNat * narrow[i]!.toNat := by
        intro c hc
        have e := e3 c hc
        have p := pr c hc
        have q := b c hc
        rw [Nat.zero_add] at e
        rw [e, u128_add (by rw [p.1]; omega), p.1]
      refine ⟨acc', ?_, by omega, ?_, ?_⟩
      · simp only [slice_ok (show i * d + d ≤ wide.size by omega), idx_ok (show i < narrow.size by omega),
          ok_bind, wsz]
        rw [show min MAX_DEGREE d = d by simp [MAX_DEGREE]; omega]
        exact e1
      · intro c hc; rw [val c hc]; have := pr c hc; have := b c hc; omega
      · intro M
        rw [M.evF_congr val, M.evF_add, M.evF_mul, c M]
        simp only [sumN, M.ev1]
        rfl)
  exact ⟨acc, h1, h2, h4⟩

/-- The value `dot` must return in row `r`. -/
def dotVal (ta tb : Nat) (a b : Array UInt64) (n : Nat) (M : Model s) (r : Nat) : M.S :=
  sumN n fun i => M.ev (s.deg ta) a ((r * n + i) * s.deg ta) * M.ev (s.deg tb) b (i * s.deg tb)

/-- `dot` on well-formed operands. -/
theorem dot_run (h : s.Ok) (a b : Array UInt64) (n m ta tb : Nat) (hn : n ≤ 2 ^ 33)
    (va : s.Vec ta a (n * m)) (vb : s.Vec tb b n) :
    ∃ z, s.dot a b n m = .ok z ∧ z.size = s.deg (max ta tb) * m ∧
      ∀ r, r < m → s.Canon (s.deg (max ta tb)) z (r * s.deg (max ta tb)) ∧
        ∀ M : Model s, M.ev (s.deg (max ta tb)) z (r * s.deg (max ta tb)) = dotVal ta tb a b n M r := by
  have hp := h.md.hi
  have e1 : s.shape a.size (n * m) = .ok ta := by
    rcases shape_spec h a.size (n * m) with ⟨t, e, h1, h2, h3⟩ | ⟨_, e⟩
    · rw [e, deg_inj h h1 va.lvl (Nat.eq_of_mul_eq_mul_left h2 (h3.symm.trans va.size))]
    · exact absurd ⟨ta, va.lvl, va.pos, va.size⟩ e
  have e2 : s.shape b.size n = .ok tb := by
    rcases shape_spec h b.size n with ⟨t, e, h1, h2, h3⟩ | ⟨_, e⟩
    · rw [e, deg_inj h h1 vb.lvl (Nat.eq_of_mul_eq_mul_left h2 (h3.symm.trans vb.size))]
    · exact absurd ⟨tb, vb.lvl, vb.pos, vb.size⟩ e
  have e3 : s.check a = .ok () := by
    rcases check_spec (s := s) a with ⟨e, _⟩ | ⟨_, e⟩
    · exact e
    · exact absurd va.lt e
  have e4 : s.check b = .ok () := by
    rcases check_spec (s := s) b with ⟨e, _⟩ | ⟨_, e⟩
    · exact e
    · exact absurd vb.lt e
  have hmax : max ta tb ≤ s.K2 := by have := va.lvl; have := vb.lvl; omega
  have hD := deg_max h va.lvl vb.lvl
  have d6 := deg_le6 h hmax
  have dpos := (deg_le h hmax).2
  have dapos := (deg_le h va.lvl).2
  have dbpos := (deg_le h vb.lvl).2
  have asz := va.size
  have bsz := vb.size
  have rowa : ∀ r, r < m → r * n * s.deg ta + n * s.deg ta ≤ a.size := fun r hr => by
    have := Nat.mul_le_mul_right (s.deg ta) (row_le n hr)
    rw [asz, Nat.mul_comm n m]; rw [Nat.add_mul] at this; exact this
  simp only [dot, e1, e2, e3, e4, ok_bind, hD]
  have osz : (Array.replicate (s.deg (max ta tb) * m) (0 : UInt64)).size = s.deg (max ta tb) * m := by simp
  rw [osz, Nat.mul_div_cancel_left m dpos]
  split
  · rename_i h0
    apply loop_rows (s := s) id (fun _ => True) m (s.deg (max ta tb)) _ _ (dotVal ta tb a b n) osz trivial
    intro r out hr hos _
    have hR := row_le (s.deg (max ta tb)) hr
    rw [Nat.mul_comm m] at hR
    simp only [id] at hos ⊢
    -- both orders of operands reduce to `dot_scalar_row`
    obtain ⟨wide, narrow, wd, esel, hwd, hw, hna, cw, cn, val⟩ : ∃ wide narrow : Array UInt64, ∃ wd,
        (if tb = 0 then (do pure (← slice a (r * n * s.deg ta) (n * s.deg ta), b, s.deg ta))
          else (do pure (b, ← slice a (r * n) n, s.deg tb)) : Res _) = .ok (wide, narrow, wd) ∧
        wd = s.deg (max ta tb) ∧ wide.size = n * wd ∧ narrow.size = n ∧
        (∀ i, i < wide.size → wide[i]!.toNat < s.md.p.toNat) ∧
        (∀ i, i < n → narrow[i]!.toNat < s.md.p.toNat) ∧
        ∀ M : Model s, (sumN n fun i => M.ev wd wide (i * wd) * M.ev 1 narrow i) = dotVal ta tb a b n M r := by
      by_cases hb : tb = 0
      · subst hb
        have hs := rowa r hr
        refine ⟨a.extract (r * n * s.deg ta) (r * n * s.deg ta + n * s.deg ta), b, s.deg ta,
          by simp [slice_ok hs], by simp, size_ext hs, by simpa [deg] using bsz, ?_, ?_, ?_⟩
        · intro i hi
          rw [size_ext hs] at hi
          rw [ext_get hs hi]; exact va.lt _ (by omega)
        · intro i hi; exact vb.lt i (by rw [bsz]; simpa [deg] using hi)
        · intro M
          apply sumN_congr; intro i hi
          have := row_le (s.deg ta) hi
          rw [deg_zero, Nat.mul_one]
          congr 1
          apply M.ev_congr; intro c hc
          rw [ext_get hs (by omega)]
          congr 1; rw [Nat.add_mul]; omega
      · have ha : ta = 0 := by omega
        subst ha
        have hs := rowa r hr
        rw [deg_zero, Nat.mul_one, Nat.mul_one] at hs
        refine ⟨b, a.extract (r * n) (r * n + n), s.deg tb,
          by simp [hb, slice_ok hs], by simp, bsz, size_ext hs, vb.lt, ?_, ?_⟩
        · intro i hi; rw [ext_get hs hi]; exact va.lt _ (by omega)
        · intro M
          apply sumN_congr; intro i hi
          rw [deg_zero, Nat.mul_one, CommSemiring.mul_comm]
          congr 1
          apply M.ev_congr; intro c hc
          rw [show i + c = i by omega, ext_get hs hi]; congr 1; omega
    subst hwd
    obtain ⟨acc, l1, l2, l3⟩ := dot_scalar_row h (s.deg (max ta tb)) n d6 dpos (by omega) wide narrow hw hna cw cn
    obtain ⟨z, z1, z2, z3, z4⟩ := loop_put (s.deg (max ta tb)) (r * s.deg (max ta tb)) out
      (fun c => s.md.red_wide acc[c]!)
      (fun c out => do put out (r * s.deg (max ta tb) + c) (s.md.red_wide (← idx acc c))) (by omega)
      (fun c st hc _ _ => by rw [idx_ok (by omega)]; rfl)
    refine ⟨z, ?_, trivial, by omega, ?_, ?_, z4⟩
    · refine (ite_sel esel).trans ?_
      simp only [ok_bind, l1]
      rw [show min (s.deg (max ta tb)) acc.size = s.deg (max ta tb) by omega]
      exact z1
    · intro c hc; rw [z3 c hc, Modulus.red_wide_spec h.md]; exact Nat.mod_lt _ h.md.pos
    · intro M
      rw [← val M, ← l3 M, ← M.evF_mod]
      exact M.evF_congr fun c hc => by rw [z3 c hc, Modulus.red_wide_spec h.md]
  · rename_i h0
    apply loop_rows (s := s) id (fun _ => True) m (s.deg (max ta tb)) _ _ (dotVal ta tb a b n) osz trivial
    intro r out hr hos _
    have hR := row_le (s.deg (max ta tb)) hr
    rw [Nat.mul_comm m] at hR
    simp only [id] at hos ⊢
    have hs := rowa r hr
    -- W:389-395, `u64` accumulation of canonical products
    obtain ⟨acc, l1, l2, -, l3⟩ := loop_inv (n := n) (s := Array.replicate MAX_DEGREE (0 : UInt64))
      (f := fun i acc => do
          let prod ← s.mul ta (← slice (a.extract (r * n * s.deg ta) (r * n * s.deg ta + n * s.deg ta)) (i * s.deg ta) (s.deg ta))
            tb (← slice b (i * s.deg tb) (s.deg tb)) (Array.replicate MAX_DEGREE 0)
          loop (min MAX_DEGREE (s.deg (max ta tb))) acc fun c acc => do
            put acc c ((← idx acc c) + (← idx prod c)))
      (fun i acc => acc.size = 6 ∧ (∀ c, c < s.deg (max ta tb) → acc[c]!.toNat ≤ i * (s.md.p.toNat - 1)) ∧
        ∀ M : Model s, M.evF (s.deg (max ta tb)) (fun c => acc[c]!.toNat) =
          sumN i fun i => M.ev (s.deg ta) a ((r * n + i) * s.deg ta) * M.ev (s.deg tb) b (i * s.deg tb))
      ⟨by simp [MAX_DEGREE], fun c hc => by rw [get_replicate (by simp [MAX_DEGREE]; omega)]; simp,
        fun M => by
          rw [M.evF_congr (g := fun _ => 0) fun c hc => by
            rw [get_replicate (by simp [MAX_DEGREE]; omega)]; simp]
          exact M.evF_zero _⟩
      (by
        intro i acc hi ⟨A, B, C⟩
        have ra := row_le (s.deg ta) hi
        have rb := vb.row hi
        have xs : i * s.deg ta + s.deg ta ≤ (a.extract (r * n * s.deg ta) (r * n * s.deg ta + n * s.deg ta)).size := by
          rw [size_ext hs]; exact ra
        have xv : ∀ c, c < s.deg ta → (a.extract (r * n * s.deg ta) (r * n * s.deg ta + n * s.deg ta))[i * s.deg ta + c]!
            = a[(r * n + i) * s.deg ta + c]! := fun c hc => by
          rw [ext_get hs (by omega)]; congr 1; rw [Nat.add_mul]; omega
        have hrn : r * n + i < n * m := by have := row_le n hr; rw [Nat.mul_comm n m]; omega
        obtain ⟨pr, p1, p2, p3, -, p5⟩ := mul_ok h ta tb va.lvl vb.lvl
          ((a.extract (r * n * s.deg ta) (r * n * s.deg ta + n * s.deg ta)).extract (i * s.deg ta) (i * s.deg ta + s.deg ta))
          (b.extract (i * s.deg tb) (i * s.deg tb + s.deg tb)) (Array.replicate MAX_DEGREE 0)
          (size_ext xs) (size_ext rb) (by simp [MAX_DEGREE]; omega)
          (canon_extract xs (canon_congr xv (va.canon hrn))) (canon_extract rb (vb.canon hi))
        have p2 : pr.size = 6 := by simpa [MAX_DEGREE] using p2
        obtain ⟨acc', q1, q2, q3, -⟩ := loop_put (s.deg (max ta tb)) 0 acc (fun c => acc[c]! + pr[c]!)
          (fun c acc => do put acc c ((← idx acc c) + (← idx pr c))) (by omega)
          (fun c st hc hst hold => by
            rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add, hold c (by omega)]; rfl)
        have bound : (i + 1) * (s.md.p.toNat - 1) ≤ 2 ^ 33 * 2 ^ 31 := Nat.mul_le_mul (by omega) (by omega)
        have bound' : (i + 1) * (s.md.p.toNat - 1) < 2 ^ 64 := by
          have : (i + 1) * (s.md.p.toNat - 1) ≤ 2 ^ 33 * (2 ^ 31 - 1) := Nat.mul_le_mul (by omega) (by omega)
          omega
        rw [Nat.add_mul, Nat.one_mul] at bound'
        have val : ∀ c, c < s.deg (max ta tb) → acc'[c]!.toNat = acc[c]!.toNat + pr[c]!.toNat := by
          intro c hc
          have e := q3 c hc
          have := B c hc
          have := p3 c hc
          rw [Nat.zero_add] at e this
          rw [e, add_nat (by omega)]
        refine ⟨acc', ?_, by omega, ?_, ?_⟩
        · simp only [slice_ok xs, slice_ok rb, ok_bind, p1]
          rw [show min MAX_DEGREE (s.deg (max ta tb)) = s.deg (max ta tb) by simp [MAX_DEGREE]; omega]
          exact q1
        · intro c hc
          have := B c hc
          have := p3 c hc
          rw [Nat.zero_add] at this
          rw [val c hc, Nat.add_mul, Nat.one_mul]; omega
        · intro M
          have e := p5 M
          rw [M.ev_extract xs, M.ev_extract rb, M.ev_congr xv] at e
          rw [M.evF_congr val, M.evF_add, C M]
          simp only [sumN]
          rw [← e]
          congr 1
          exact M.evF_congr fun c _ => by rw [Nat.zero_add])
    obtain ⟨z, z1, z2, z3, z4⟩ := loop_put (s.deg (max ta tb)) (r * s.deg (max ta tb)) out
      (fun c => s.md.red acc[c]!)
      (fun c out => do put out (r * s.deg (max ta tb) + c) (s.md.red (← idx acc c))) (by omega)
      (fun c st hc _ _ => by rw [idx_ok (by omega)]; rfl)
    refine ⟨z, ?_, trivial, by omega, ?_, ?_, z4⟩
    · rw [slice_ok hs]
      simp only [ok_bind, size_ext hs, bsz]
      rw [Nat.mul_div_cancel _ dapos, Nat.mul_div_cancel _ dbpos, Nat.min_self, l1]
      simp only [ok_bind]
      rw [show min (s.deg (max ta tb)) acc.size = s.deg (max ta tb) by omega]
      exact z1
    · intro c hc; rw [z3 c hc]; exact Modulus.red_lt h.md _
    · intro M
      rw [dotVal, ← l3 M, ← M.evF_mod]
      exact M.evF_congr fun c hc => by rw [z3 c hc, Modulus.red_spec h.md]

/-- **`dot`, all inputs with `n <= 2^33`.**  Either the operands are `n * m` and `n` canonical
elements of two levels and the result is the `m` inner products, or the call returns an error.
It never panics. -/
theorem dot_spec (h : s.Ok) (a b : Array UInt64) (n m : Nat) (hn : n ≤ 2 ^ 33) :
    (∃ ta tb z, s.Vec ta a (n * m) ∧ s.Vec tb b n ∧ s.dot a b n m = .ok z ∧
      z.size = s.deg (max ta tb) * m ∧
      ∀ r, r < m → s.Canon (s.deg (max ta tb)) z (r * s.deg (max ta tb)) ∧
        ∀ M : Model s, M.ev (s.deg (max ta tb)) z (r * s.deg (max ta tb)) = dotVal ta tb a b n M r) ∨
    (s.dot a b n m = .error .fail ∧ ¬ ∃ ta tb, s.Vec ta a (n * m) ∧ s.Vec tb b n) := by
  by_cases hv : ∃ ta tb, s.Vec ta a (n * m) ∧ s.Vec tb b n
  · obtain ⟨ta, tb, va, vb⟩ := hv
    obtain ⟨z, h1, h2, h3⟩ := dot_run h a b n m ta tb hn va vb
    exact .inl ⟨ta, tb, z, va, vb, h1, h2, h3⟩
  · refine .inr ⟨?_, hv⟩
    rcases shape_spec h a.size (n * m) with ⟨ta, e, h1, h2, h3⟩ | ⟨e, _⟩
    · rcases check_spec (s := s) a with ⟨c, h4⟩ | ⟨c, _⟩
      · rcases shape_spec h b.size n with ⟨tb, e', h1', h2', h3'⟩ | ⟨e', _⟩
        · rcases check_spec (s := s) b with ⟨c', h4'⟩ | ⟨c', _⟩
          · exact absurd ⟨ta, tb, ⟨h1, h2, h3, h4⟩, ⟨h1', h2', h3', h4'⟩⟩ hv
          · simp [dot, e, c, e', c']
        · simp [dot, e, c, e']
      · simp [dot, e, c]
    · simp [dot, e]

end Shape
end WordField
