import WordField.Generic.Elem
import WordField.Generic.VecDefs
/-! The vector operations on the generic path, for every base and every tower. -/
namespace WordField.Generic
open Lean.Grind
attribute [local instance] Semiring.natCast

variable {E : Type} [Inhabited E] {R : Type} [CommRing R] {T : Tower E} {φ : E → R}

theorem VecE.canon {t : Nat} {a : Array E} {n : Nat} (h : VecE T t a n) {i : Nat} (hi : i < n) :
    CanonE T.base (T.degree t) a (i * T.degree t) :=
  h.valid.canon (by rw [h.size]; exact row_le _ hi)

theorem VecE.row {t : Nat} {a : Array E} {n : Nat} (h : VecE T t a n) {i : Nat} (hi : i < n) :
    i * T.degree t + T.degree t ≤ a.size := by rw [h.size]; exact row_le _ hi

theorem canonE_extract {B : Base E} {d : Nat} {a : Array E} {i : Nat} (hi : i + d ≤ a.size) (c : CanonE B d a i) :
    AllValid B (a.extract i (i + d)) := fun k hk => by
  rw [size_ext hi] at hk; rw [ext_get hi hk]; exact c k hk

theorem mixed_slices (h : T.Ok φ) {tx ty : Nat} (hx : tx ≤ T.levels.size) (hy : ty ≤ T.levels.size)
    {x y o sc : Array E} {i j : Nat} (hi : i + T.degree tx ≤ x.size) (hj : j + T.degree ty ≤ y.size)
    (ho : o.size = T.degree (max tx ty)) (hs : 4 * T.degree (max tx ty) ≤ sc.size)
    (cx : CanonE T.base (T.degree tx) x i) (cy : CanonE T.base (T.degree ty) y j) :
    ∃ z sc', T.mul_mixed tx (x.extract i (i + T.degree tx)) ty (y.extract j (j + T.degree ty)) o sc = .ok (z, sc') ∧
      z.size = T.degree (max tx ty) ∧ sc'.size = sc.size ∧ CanonE T.base (T.degree (max tx ty)) z ∧
      T.ev φ (max tx ty) z = T.ev φ tx x i * T.ev φ ty y j := by
  obtain ⟨z, sc', a, b, c, d, e⟩ := mul_mixed_ok h hx hy _ _ o sc (size_ext hi) (size_ext hj) ho hs
    (canonE_extract hi cx) (canonE_extract hj cy)
  exact ⟨z, sc', a, b, c, d.canon (by omega), by rw [e, ev_extract h hi, ev_extract h hj]⟩

theorem into_slices (h : T.Ok φ) {t : Nat} (ht : t ≤ T.levels.size)
    {x y o sc : Array E} {i j : Nat} (hi : i + T.degree t ≤ x.size) (hj : j + T.degree t ≤ y.size)
    (ho : o.size = T.degree t) (hs : 4 * T.degree t ≤ sc.size)
    (cx : CanonE T.base (T.degree t) x i) (cy : CanonE T.base (T.degree t) y j) :
    ∃ z sc', T.mul_into true t (x.extract i (i + T.degree t)) (y.extract j (j + T.degree t)) o sc = .ok (z, sc') ∧
      z.size = T.degree t ∧ sc'.size = sc.size ∧ CanonE T.base (T.degree t) z ∧
      T.ev φ t z = T.ev φ t x i * T.ev φ t y j := by
  obtain ⟨z, sc', a, b, c, d, e⟩ := mul_into_ev h true ht _ _ o sc (size_ext hi) (size_ext hj) ho hs
    (canonE_extract hi cx) (canonE_extract hj cy)
  exact ⟨z, sc', a, b, c, d.canon (by omega), by rw [e, ev_extract h hi, ev_extract h hj]⟩

omit [Inhabited E] in
theorem ext_all {a : Array E} {d : Nat} (h : a.size = d) : a.extract 0 (0 + d) = a := by
  rw [Nat.zero_add, ← h]; simp

theorem copyE (dst src : Array E) {off i d : Nat} (h1 : off + d ≤ dst.size) (h2 : i + d ≤ src.size) :
    ∃ z, splice dst off (src.extract i (i + d)) = .ok z ∧ z.size = dst.size ∧
      (∀ c, c < d → z[off + c]! = src[i + c]!) ∧ (∀ j, j < off ∨ off + d ≤ j → z[j]! = dst[j]!) := by
  have hs := size_ext h2
  obtain ⟨z, a, b, c, e⟩ := splice_ok dst off (src.extract i (i + d)) (by omega)
  rw [hs] at c e
  exact ⟨z, a, b, fun k hk => by rw [c k hk, ext_get h2 hk], e⟩

/-- `zipAt f` on elements -/
theorem zipAt_get (f : E → E → E) {r b : Array E} {off d : Nat} (h1 : off + d ≤ r.size) (h2 : d ≤ b.size) :
    ∃ z, Tower.zipAt f r off d b = .ok z ∧ z.size = r.size ∧
      (∀ c, c < d → z[off + c]! = f r[off + c]! b[0 + c]!) ∧ ∀ j, j < off ∨ off + d ≤ j → z[j]! = r[j]! :=
  loop_put d off r (fun c => f r[off + c]! b[0 + c]!)
    (fun c a => do put a (off + c) (f (← idx a (off + c)) (← idx b c))) h1
    (fun c st hc hs hold => by
      rw [idx_ok (by omega), idx_ok (by omega), hold _ (by omega), Nat.zero_add]; rfl)

/-- Loop over output rows of level `t`. -/
theorem loop_rowsE (h : T.Ok φ) {σ : Type} (out : σ → Array E) (I : σ → Prop) (m t : Nat) (s0 : σ)
    (f : Nat → σ → Res σ) (V : Nat → (T.lev φ T.levels.size).S) (hsz : (out s0).size = T.degree t * m) (h0 : I s0)
    (hz : ∀ i, i < T.degree t * m → (out s0)[i]! = T.base.zero)
    (hf : ∀ r st, r < m → (out st).size = T.degree t * m → I st →
      (∀ c, c < T.degree t → (out st)[r * T.degree t + c]! = T.base.zero) → ∃ st', f r st = .ok st' ∧ I st' ∧
      (out st').size = T.degree t * m ∧ CanonE T.base (T.degree t) (out st') (r * T.degree t) ∧
      T.ev φ t (out st') (r * T.degree t) = V r ∧
      ∀ j, j < r * T.degree t ∨ r * T.degree t + T.degree t ≤ j → (out st')[j]! = (out st)[j]!) :
    ∃ z, loop m s0 f = .ok z ∧ (out z).size = T.degree t * m ∧
      ∀ r, r < m → CanonE T.base (T.degree t) (out z) (r * T.degree t) ∧ T.ev φ t (out z) (r * T.degree t) = V r := by
  obtain ⟨z, h1, h2, -, h4, -⟩ := loop_inv (n := m) (s := s0) (f := f)
    (fun i st => (out st).size = T.degree t * m ∧ I st ∧ (∀ r, r < i →
      CanonE T.base (T.degree t) (out st) (r * T.degree t) ∧ T.ev φ t (out st) (r * T.degree t) = V r) ∧
      ∀ j, i * T.degree t ≤ j → j < T.degree t * m → (out st)[j]! = T.base.zero)
    ⟨hsz, h0, fun _ h => by omega, fun j _ hj => hz j hj⟩
    (by
      intro i st hi ⟨a, b, c, z⟩
      have ri := row_le (T.degree t) hi
      rw [Nat.mul_comm m] at ri
      obtain ⟨st', e1, e2, e3, e4, e5, e6⟩ := hf i st hi a b fun c hc => z _ (by omega) (by omega)
      refine ⟨st', e1, e3, e2, fun r hr => ?_, fun j h1 h2 => ?_⟩
      · by_cases hri : r = i
        · subst hri; exact ⟨e4, e5⟩
        · have fr : ∀ c, c < T.degree t → (out st')[r * T.degree t + c]! = (out st)[r * T.degree t + c]! :=
            fun c hc => e6 _ (row_disj _ hri hc)
          obtain ⟨c1, c2⟩ := c r (by omega)
          exact ⟨canonE_congr fr c1, by rw [ev_congr h fr]; exact c2⟩
      · rw [Nat.add_mul] at h1
        rw [e6 j (by omega)]; exact z j (by omega) h2)
  exact ⟨z, h1, h2, h4⟩

theorem ge_max (a b : Nat) : (if a ≥ b then a else b) = max a b := by split <;> omega

section
variable (T φ)
/-- Row `r` of `dot` -/
def dotValE (ta tb : Nat) (a b : Array E) (n r : Nat) : (T.lev φ T.levels.size).S :=
  sumN n fun i => T.ev φ ta a ((r * n + i) * T.degree ta) * T.ev φ tb b (i * T.degree tb)

/-- Row `r` of `bit_product` -/
def bitValE (ti tb : Nat) (init bases : Array E) (q : UInt64) (lo n r : Nat) : (T.lev φ T.levels.size).S :=
  T.ev φ ti init (r * T.degree ti) *
    prodN n fun i => if q.toNat.testBit (lo + i) then T.ev φ tb bases ((r * n + i) * T.degree tb) else 1
end

theorem rn_lt {r m i n : Nat} (hr : r < m) (hi : i < n) : r * n + i < n * m := by
  have := row_le n hr; rw [Nat.mul_comm n m]; omega

/-- Result shape shared by the vector operations: `m` canonical rows of level `t` with values `V`. -/
def Rows (T : Tower E) (φ : E → R) (t m : Nat) (V : Nat → (T.lev φ T.levels.size).S) (z : Array E) : Prop :=
  z.size = T.degree t * m ∧ ∀ r, r < m → CanonE T.base (T.degree t) z (r * T.degree t) ∧
    T.ev φ t z (r * T.degree t) = V r

theorem dot_run_ok (h : T.Ok φ) (packed : Bool) {ta tb n m : Nat} {av bv : Array E}
    (va : VecE T ta av (n * m)) (vb : VecE T tb bv n) :
    ∃ z, T.dot_run packed ta tb av bv n m = .ok z ∧ Rows T φ (max ta tb) m (dotValE T φ ta tb av bv n) z := by
  have ht : max ta tb ≤ T.levels.size := by have := va.lvl; have := vb.lvl; omega
  unfold Tower.dot_run
  simp only [ge_max]
  split
  · rename_i hc
    obtain ⟨rfl, rfl, -⟩ := hc
    have d1 : T.degree 0 = 1 := rfl
    have sa := va.size
    have sb := vb.size
    rw [d1, Nat.mul_one] at sa sb
    have m0 : max 0 0 = 0 := rfl
    rw [m0]
    refine loop_rowsE h (σ := Array E) id (fun _ => True) m 0 _ _ _ (by simp [d1]) trivial
      (fun i hi => get_replicate (by simpa [d1] using hi)) ?_
    intro r out hr hos _ _
    simp only [id, d1, Nat.one_mul, Nat.mul_one] at hos ⊢
    have hR := row_le n hr
    rw [Nat.mul_comm m] at hR
    have hs : r * n + n ≤ av.size := by omega
    obtain ⟨acc, e1, e2, e3⟩ := loop_inv (n := n) (s := T.base.zero)
      (f := fun i acc => do
        return T.base.add acc (T.base.mul (← idx (av.extract (r * n) (r * n + n)) i) (← idx bv i)))
      (fun i acc => T.base.valid acc = true ∧ T.ev φ 0 #[acc] =
        sumN i fun i => T.ev φ 0 av ((r * n + i) * T.degree 0) * T.ev φ 0 bv (i * T.degree 0))
      ⟨h.base.zero.1, ev_zero h fun c hc => by
        have : c = 0 := by rw [d1] at hc; omega
        subst this; rfl⟩
      (by
        intro i acc hi ⟨A, B⟩
        have v1 : T.base.valid av[r * n + i]! = true := va.valid _ (by omega)
        have v2 : T.base.valid bv[i]! = true := vb.valid _ (by omega)
        have mu := h.base.mul _ _ v1 v2
        refine ⟨T.base.add acc (T.base.mul av[r * n + i]! bv[i]!), ?_, (h.base.add _ _ A mu.1).1, ?_⟩
        · rw [idx_ok (by rw [size_ext hs]; exact hi), idx_ok (by omega), ext_get hs hi]; rfl
        · have one : ∀ {a : Array E} {i : Nat}, T.base.valid a[i]! = true → CanonE T.base (T.degree 0) a i :=
            fun hv c hc => by rw [d1] at hc; rw [show c = 0 by omega]; exact hv
          obtain ⟨z, sc, p1, p2, -, p3, p4⟩ := mixed_slices h (Nat.zero_le _) (Nat.zero_le _) (tx := 0) (ty := 0)
            (x := av) (y := bv) (o := #[acc]) (sc := Array.replicate 4 acc) (i := r * n + i) (j := i)
            (by rw [d1]; omega) (by rw [d1]; omega) rfl (by simp [d1]) (one v1) (one v2)
          have pz : z[0]! = T.base.mul av[r * n + i]! bv[i]! := by
            have e1 := ext_get (a := av) (off := r * n + i) (len := 1) (i := 0) (by omega) (by omega)
            have e2 := ext_get (a := bv) (off := i) (len := 1) (i := 0) (by omega) (by omega)
            have s1 := size_ext (a := av) (off := r * n + i) (len := 1) (by omega)
            have s2 := size_ext (a := bv) (off := i) (len := 1) (by omega)
            simp only [Tower.mul_mixed, Tower.mul_into, d1, ge_iff_le, Nat.le_refl, ite_true,
              idx_ok (show 0 < (av.extract (r * n + i) (r * n + i + 1)).size by omega),
              idx_ok (show 0 < (bv.extract i (i + 1)).size by omega), ok_bind, put] at p1
            simp only [List.size_toArray, List.length_cons, List.length_nil, Nat.zero_add, Nat.lt_add_one, ite_true,
              ok_bind, pure_eq_ok, Except.ok.injEq, Prod.mk.injEq] at p1
            rw [← p1.1, set_same _ (by simp), e1, e2]; rfl
          obtain ⟨-, q⟩ := ev_add h (t := 0) (a := #[acc]) (b := z)
            (z := #[T.base.add acc (T.base.mul av[r * n + i]! bv[i]!)]) (i := 0) (j := 0) (k := 0)
            (one (by simpa using A)) p3 (fun c hc => by
              rw [d1] at hc; rw [show c = 0 by omega]; simp only [Nat.zero_add]; rw [pz]; rfl)
          rw [m0] at p4
          rw [q, B, p4]; simp only [sumN, d1, Nat.mul_one])
    simp only [slice_ok hs, ok_bind]
    rw [e1]
    refine ⟨out.setIfInBounds r acc, by simp [put, hos, hr], trivial, by simpa using hos, ?_, ?_, ?_⟩
    · intro c hc; rw [show r + c = r by omega, set_same _ (by omega)]; exact e2
    · rw [dotValE, ← e3]; apply ev_congr h; intro c hc
      rw [d1] at hc; rw [show c = 0 by omega, Nat.add_zero, set_same _ (by omega)]; rfl
    · intro j hj; exact set_other _ (by omega)
  · obtain ⟨⟨out, x1, x2⟩, h1, h2⟩ := loop_rowsE h (σ := Array E × Array E × Array E) (fun st => st.1)
      (fun st => st.2.1.size = T.degree (max ta tb) ∧ st.2.2.size = 4 * T.degree (max ta tb)) m (max ta tb)
      (Array.replicate (T.degree (max ta tb) * m) T.base.zero, Array.replicate (T.degree (max ta tb)) T.base.zero,
        Array.replicate (4 * T.degree (max ta tb)) T.base.zero)
      (fun r st => loop n st fun i (out, prod, scratch) => do
        let x ← slice av ((r * n + i) * T.degree ta) (T.degree ta)
        let y ← slice bv (i * T.degree tb) (T.degree tb)
        let (prod, scratch) ← T.mul_mixed ta x tb y prod scratch
        return (← Tower.zipAt T.base.add out (r * T.degree (max ta tb)) (T.degree (max ta tb)) prod, prod, scratch))
      (dotValE T φ ta tb av bv n) (by simp) ⟨by simp, by simp⟩ (fun i hi => get_replicate hi)
      (by
        rintro r ⟨out, prod, sc⟩ hr hos ⟨b1, b2⟩ hz
        simp only at hos b1 b2 hz
        have hR := row_le (T.degree (max ta tb)) hr
        rw [Nat.mul_comm m] at hR
        obtain ⟨⟨out', prod', sc'⟩, e1, e2, e3, e4, e5, e6, e7⟩ := loop_inv (n := n) (s := (out, prod, sc))
          (f := fun i ((out, prod, scratch) : Array E × Array E × Array E) => do
            let x ← slice av ((r * n + i) * T.degree ta) (T.degree ta)
            let y ← slice bv (i * T.degree tb) (T.degree tb)
            let (prod, scratch) ← T.mul_mixed ta x tb y prod scratch
            return (← Tower.zipAt T.base.add out (r * T.degree (max ta tb)) (T.degree (max ta tb)) prod, prod, scratch))
          (fun i st => st.1.size = T.degree (max ta tb) * m ∧ st.2.1.size = T.degree (max ta tb) ∧
            st.2.2.size = 4 * T.degree (max ta tb) ∧
            CanonE T.base (T.degree (max ta tb)) st.1 (r * T.degree (max ta tb)) ∧
            T.ev φ (max ta tb) st.1 (r * T.degree (max ta tb)) =
              sumN i (fun i => T.ev φ ta av ((r * n + i) * T.degree ta) * T.ev φ tb bv (i * T.degree tb)) ∧
            ∀ j, j < r * T.degree (max ta tb) ∨ r * T.degree (max ta tb) + T.degree (max ta tb) ≤ j → st.1[j]! = out[j]!)
          ⟨hos, b1, b2, fun c hc => by simp only; rw [hz c hc]; exact h.base.zero.1, ev_zero h hz, fun _ _ => rfl⟩
          (by
            rintro i ⟨o, p, s⟩ hi ⟨A, B, C, D, F, G⟩
            simp only at A B C D F G ⊢
            have hrn := rn_lt hr hi
            have r1 := va.row hrn
            have r2 := vb.row hi
            obtain ⟨p', s', q1, q2, q3, q4, q5⟩ := mixed_slices h va.lvl vb.lvl (sc := s) r1 r2 B (by omega) (va.canon hrn)
              (vb.canon hi)
            obtain ⟨o', w1, w2, w3, w4⟩ := zipAt_get T.base.add (r := o) (b := p') (off := r * T.degree (max ta tb))
              (d := T.degree (max ta tb)) (by omega) (by omega)
            obtain ⟨u1, u2⟩ := ev_add h (z := o') D q4 w3
            exact ⟨(o', p', s'), by simp only [slice_ok r1, slice_ok r2, ok_bind, q1, w1, pure_eq_ok],
              by simp only; omega, q2, by simp only; omega, u1, by simp only; rw [u2, F, q5]; rfl,
              fun j hj => by simp only; rw [w4 j hj, G j hj]⟩)
        exact ⟨(out', prod', sc'), e1, ⟨e3, e4⟩, e2, e5, e6, e7⟩)
    refine ⟨out, ?_, h2⟩
    exact congrArg (fun r : Res _ => r.bind fun x => .ok x.1) h1

theorem bit_product_run_ok (h : T.Ok φ) {ti tb n m lo : Nat} {q : UInt64} {iv bv : Array E} (hlo : lo + n ≤ 63)
    (vi : VecE T ti iv m) (vb : VecE T tb bv (n * m)) :
    ∃ z, T.bit_product_run ti tb iv bv q lo n m = .ok z ∧
      Rows T φ (max ti tb) m (bitValE T φ ti tb iv bv q lo n) z := by
  have ht : max ti tb ≤ T.levels.size := by have := vi.lvl; have := vb.lvl; omega
  have dle := degree_mono h (Nat.le_max_left ti tb) ht
  have hm2 : max (max ti tb) tb = max ti tb := by omega
  unfold Tower.bit_product_run
  simp only [ge_max]
  generalize hT : max ti tb = t at *
  obtain ⟨⟨out, x1, x2⟩, h1, h2⟩ := loop_rowsE h (σ := Array E × Array E × Array E) (fun st => st.1)
    (fun st => st.2.1.size = T.degree t ∧ st.2.2.size = 4 * T.degree t) m t
    (Array.replicate (T.degree t * m) T.base.zero, Array.replicate (T.degree t) T.base.zero,
      Array.replicate (4 * T.degree t) T.base.zero)
    (fun r (out, tmp, scratch) => do
      let out ← splice out (r * T.degree t) (← slice iv (r * T.degree ti) (T.degree ti))
      loop n (out, tmp, scratch) fun i (out, tmp, scratch) => do
        if (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1 then
          let (tmp, scratch) ← T.mul_mixed t (← slice out (r * T.degree t) (T.degree t)) tb
            (← slice bv ((r * n + i) * T.degree tb) (T.degree tb)) tmp scratch
          return (← splice out (r * T.degree t) tmp, tmp, scratch)
        else return (out, tmp, scratch))
    (bitValE T φ ti tb iv bv q lo n) (by simp) ⟨by simp, by simp⟩ (fun i hi => get_replicate hi)
    (by
      rintro r ⟨out, tmp, sc⟩ hr hos ⟨b1, b2⟩ hz
      simp only at hos b1 b2 hz ⊢
      have hR := row_le (T.degree t) hr
      rw [Nat.mul_comm m] at hR
      have hi := vi.row hr
      obtain ⟨a2, e2, z2, v2, w2⟩ := copyE out iv (off := r * T.degree t) (i := r * T.degree ti) (d := T.degree ti)
        (by omega) hi
      have C2 : CanonE T.base (T.degree t) a2 (r * T.degree t) := fun c hc => by
        by_cases hcd : c < T.degree ti
        · rw [v2 c hcd]; exact vi.canon hr c hcd
        · rw [w2 _ (by omega), hz c hc]; exact h.base.zero.1
      have E2 : T.ev φ t a2 (r * T.degree t) = T.ev φ ti iv (r * T.degree ti) := by
        rw [ev_extend h (show ti ≤ t by omega) ht fun c h1 h2 => by rw [w2 _ (by omega), hz c h2]]
        exact ev_congr h v2
      obtain ⟨⟨out', tmp', sc'⟩, e1, e2', e3, e4, e5, e6, e7⟩ := loop_inv (n := n) (s := (a2, tmp, sc))
        (f := fun i ((out, tmp, scratch) : Array E × Array E × Array E) => do
          if (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1 then
            let (tmp, scratch) ← T.mul_mixed t (← slice out (r * T.degree t) (T.degree t)) tb
              (← slice bv ((r * n + i) * T.degree tb) (T.degree tb)) tmp scratch
            return (← splice out (r * T.degree t) tmp, tmp, scratch)
          else return (out, tmp, scratch))
        (fun i st => st.1.size = T.degree t * m ∧ st.2.1.size = T.degree t ∧ st.2.2.size = 4 * T.degree t ∧
          CanonE T.base (T.degree t) st.1 (r * T.degree t) ∧
          T.ev φ t st.1 (r * T.degree t) = T.ev φ ti iv (r * T.degree ti) *
            prodN i (fun i => if q.toNat.testBit (lo + i) then T.ev φ tb bv ((r * n + i) * T.degree tb) else 1) ∧
          ∀ j, j < r * T.degree t ∨ r * T.degree t + T.degree t ≤ j → st.1[j]! = out[j]!)
        ⟨by simp only; omega, b1, b2, C2, by rw [E2]; simp only [prodN]; grind,
          fun j hj => by simp only; exact w2 j (by omega)⟩
        (by
          rintro i ⟨o, p, s⟩ hi ⟨A, B, C, D, F, G⟩
          simp only at A B C D F G ⊢
          have hb := Shape.bit_iff q (lo + i) (by omega)
          by_cases hbit : (q >>> UInt64.ofNat (lo + i)) &&& 1 = 1
          · have hrn := rn_lt hr hi
            have rb := vb.row hrn
            have r1 : r * T.degree t + T.degree t ≤ o.size := by omega
            obtain ⟨p', s', q1, q2, q3, q4, q5⟩ := mixed_slices h ht vb.lvl (o := p) (sc := s) r1 rb
              (by rw [hm2]; exact B) (by rw [hm2]; omega) D (vb.canon hrn)
            rw [hm2] at q2 q4 q5
            obtain ⟨o', w1, w2, w3, w4⟩ := splice_ok o (r * T.degree t) p' (by omega)
            rw [q2] at w3 w4
            have w3' : ∀ c, c < T.degree t → o'[r * T.degree t + c]! = p'[0 + c]! :=
              fun c hc => by rw [w3 c hc, Nat.zero_add]
            refine ⟨(o', p', s'), ?_, by simp only; omega, q2, by simp only; omega, canonE_congr w3' q4, ?_,
              fun j hj => by simp only; rw [w4 j hj, G j hj]⟩
            · simp only [hbit, ite_true, slice_ok r1, slice_ok rb, ok_bind, q1, w1, pure_eq_ok]
            · simp only
              rw [ev_congr h w3', q5, F]
              simp only [prodN, hb.1 hbit, ite_true]; grind
          · refine ⟨(o, p, s), ?_, A, B, C, D, ?_, G⟩
            · simp only [hbit, ite_false, pure_eq_ok]
            · simp only
              rw [F]
              have : q.toNat.testBit (lo + i) = false := by
                cases hq : q.toNat.testBit (lo + i)
                · rfl
                · exact absurd (hb.2 hq) hbit
              simp only [prodN, this]; grind)
      refine ⟨(out', tmp', sc'), ?_, ⟨e3, e4⟩, e2', e5, e6, e7⟩
      simp only [slice_ok hi, ok_bind, e2]; exact e1)
  refine ⟨out, ?_, h2⟩
  exact congrArg (fun r : Res _ => r.bind fun x => .ok x.1) h1

/-! ### `batch_inv` -/
variable [DecidableEq E]

omit [DecidableEq E] in
/-- The value 1 is represented by `1, 0, ..., 0`. -/
theorem ev_one (h : T.Ok φ) {t : Nat} (ht : t ≤ T.levels.size) {a : Array E} (h0 : a[0]! = T.base.one)
    (hz : ∀ c, 1 ≤ c → c < T.degree t → a[c]! = T.base.zero) : T.ev φ t a = 1 := by
  obtain ⟨ρ, -, r2, r3, -⟩ := embed h 0 T.levels.size (Nat.zero_le _) (Nat.le_refl _)
  rw [ev_extend h (Nat.zero_le t) ht (a := a) (i := 0) (fun c a b => by rw [Nat.zero_add]; exact hz c a b)]
  unfold Tower.ev
  rw [r3]
  have : (T.lev φ 0).val (fun c => a[0 + c]!) = 1 := by
    show φ a[0 + 0]! = 1
    rw [Nat.add_zero, h0]; exact h.base.one.2
  rw [this, r2]

/-- The test F:713 accepts exactly the representation of 1. -/
theorem one_checkE (h : T.Ok φ) {t : Nat} (ht : t ≤ T.levels.size) {tmp : Array E} (hz : tmp.size = T.degree t)
    (hc : CanonE T.base (T.degree t) tmp) :
    (tmp[0]! ≠ T.base.one ∨ (tmp.extract 1 (1 + (T.degree t - 1))).any (· ≠ T.base.zero) = true) ↔
      T.ev φ t tmp ≠ 1 := by
  have dpos := degree_pos h ht
  have hs : 1 + (T.degree t - 1) ≤ tmp.size := by omega
  constructor
  · intro hbad e
    let u : Array E := (Array.replicate (T.degree t) T.base.zero).setIfInBounds 0 T.base.one
    have u0 : u[0]! = T.base.one := set_same _ (by simpa using dpos)
    have u1 : ∀ c, 1 ≤ c → c < T.degree t → u[c]! = T.base.zero := fun c a b => by
      rw [set_other _ (by omega)]; exact get_replicate b
    have cu : CanonE T.base (T.degree t) u := fun c hc => by
      rw [Nat.zero_add]
      by_cases c0 : c = 0
      · subst c0; rw [u0]; exact h.base.one.1
      · rw [u1 c (by omega) hc]; exact h.base.zero.1
    have eq := ev_inj h ht hc cu (e.trans (ev_one h ht u0 u1).symm)
    simp only [Nat.zero_add] at eq
    rcases hbad with b | b
    · exact b (by rw [eq 0 dpos, u0])
    · rw [Array.any_eq_true] at b
      obtain ⟨i, hi, hv⟩ := b
      rw [size_ext hs] at hi
      rw [← getElem!_pos _ i (by rw [size_ext hs]; exact hi), ext_get hs hi, eq (1 + i) (by omega),
        u1 _ (by omega) (by omega)] at hv
      simp at hv
  · intro hn
    refine Decidable.byContradiction fun hg => hn ?_
    rw [_root_.not_or, Decidable.not_not] at hg
    refine ev_one h ht hg.1 fun c a b => ?_
    refine Decidable.byContradiction fun hc0 => hg.2 ?_
    rw [Array.any_eq_true]
    refine ⟨c - 1, by rw [size_ext hs]; omega, ?_⟩
    rw [← getElem!_pos _ (c - 1) (by rw [size_ext hs]; omega), ext_get hs (by omega),
      show 1 + (c - 1) = c by omega]
    simpa using hc0

theorem batch_inv_run_ok (h : T.Ok φ) {v w : Array E} {n t : Nat} (vv : VecE T t v n) (vw : VecE T t w 1) :
    let P := prodN n fun i => T.ev φ t v (i * T.degree t)
    (∃ z, T.batch_inv_run t v w n = .ok z ∧ z.size = T.degree t * n ∧ P * T.ev φ t w = 1 ∧
      ∀ i, i < n → CanonE T.base (T.degree t) z (i * T.degree t) ∧
        T.ev φ t z (i * T.degree t) * T.ev φ t v (i * T.degree t) = 1) ∨
    (T.batch_inv_run t v w n = .error .fail ∧ P * T.ev φ t w ≠ 1) := by
  intro P
  have ht := vv.lvl
  have hn := vv.pos
  have dpos := degree_pos h ht
  have wsz : w.size = T.degree t := by have := vw.size; omega
  have vsz := vv.size
  have cw : CanonE T.base (T.degree t) w 0 := by have := vw.canon (i := 0) (by omega); simpa using this
  have hv0 : 0 + T.degree t ≤ v.size := by have := vv.row hn; omega
  have cv0 : CanonE T.base (T.degree t) v 0 := by have := vv.canon hn; simpa using this
  have dn : ∀ {i}, i < n → i * T.degree t + T.degree t ≤ T.degree t * n := fun hi => by
    have := row_le (T.degree t) hi; rwa [Nat.mul_comm n] at this
  have dn0 : 0 + T.degree t ≤ T.degree t * n := by have := dn hn; omega
  have key := fun {x y o sc : Array E} {i j : Nat} => into_slices h ht (x := x) (y := y) (o := o) (sc := sc) (i := i) (j := j)
  have hchk := fun {tmp : Array E} => one_checkE h ht (tmp := tmp)
  have fr0 : ∀ {a b : Array E} {i j}, (∀ c, c < T.degree t → a[i + c]! = b[j + c]!) → T.ev φ t a i = T.ev φ t b j :=
    fun e => ev_congr h e
  have vr := fun {i : Nat} (hi : i < n) => vv.row hi
  have vc := fun {i : Nat} (hi : i < n) => vv.canon hi
  unfold Tower.batch_inv_run
  simp only [P]
  generalize T.degree t = d at *
  obtain ⟨pre0, a1, a2, a3, -⟩ := copyE (Array.replicate (d * n) T.base.zero) v (off := 0) (i := 0)
    (d := d) (by simp; omega) hv0
  simp only [Array.size_replicate] at a2
  -- first pass: prefix products
  obtain ⟨⟨pre, sc1⟩, c1, c2, c3, c4⟩ := loop_inv (n := n - 1) (s := (pre0, Array.replicate (4 * d) T.base.zero))
    (f := fun i ((pre, scratch) : Array E × Array E) => do
      let (p, scratch) ← T.mul_into true t (← slice pre (i * d) d) (← slice v ((i + 1) * d) d)
        (← slice pre ((i + 1) * d) d) scratch
      return (← splice pre ((i + 1) * d) p, scratch))
    (fun i st => st.1.size = d * n ∧ st.2.size = 4 * d ∧
      (∀ j, j ≤ i → CanonE T.base d st.1 (j * d) ∧
        T.ev φ t st.1 (j * d) = prodN (j + 1) fun i => T.ev φ t v (i * d)))
    (by
      refine ⟨a2, by simp, fun j hj => ?_⟩
      have : j = 0 := by omega
      subst this
      rw [Nat.zero_mul]
      refine ⟨canonE_congr a3 cv0, ?_⟩
      simp only [prodN]; rw [fr0 a3, Nat.zero_mul]; grind)
    (by
      rintro i ⟨pre, sc⟩ hi ⟨A, B, C⟩
      simp only at A B C ⊢
      have hi' : i + 1 < n := by omega
      have r0 := dn (show i < n by omega)
      have r1 := dn hi'
      have r2 := vr hi'
      obtain ⟨D, F⟩ := C i (Nat.le_refl _)
      obtain ⟨p, sc', p1, p2, p2', p3, p4⟩ := key (x := pre) (y := v) (i := i * d) (j := (i + 1) * d)
        (o := pre.extract ((i + 1) * d) ((i + 1) * d + d)) (sc := sc) (by omega) r2 (size_ext (by omega)) (by omega)
        D (vc hi')
      obtain ⟨pre', q1, q2, q3, q4⟩ := splice_ok pre ((i + 1) * d) p (by omega)
      rw [p2] at q3 q4
      have q3' : ∀ c, c < d → pre'[(i + 1) * d + c]! = p[0 + c]! := fun c hc => by rw [q3 c hc, Nat.zero_add]
      refine ⟨(pre', sc'), ?_, by simp only; omega, by simp only; omega, fun j hj => ?_⟩
      · simp only [slice_ok (show i * d + d ≤ pre.size by omega),
          slice_ok (show (i + 1) * d + d ≤ pre.size by omega), slice_ok r2, ok_bind, p1, q1, pure_eq_ok]
      · by_cases hji : j = i + 1
        · subst hji
          exact ⟨canonE_congr q3' p3, by simp only; rw [fr0 q3', p4, F]; rfl⟩
        · have fr : ∀ c, c < d → pre'[j * d + c]! = pre[j * d + c]! := fun c hc => q4 _ (row_disj d hji hc)
          obtain ⟨g1, g2⟩ := C j (by omega)
          exact ⟨canonE_congr fr g1, by simp only; rw [fr0 fr, g2]⟩)
  simp only at c2 c3 c4
  -- the product check
  have hlast := c4 (n - 1) (Nat.le_refl _)
  rw [show n - 1 + 1 = n by omega] at hlast
  have rl := dn (show n - 1 < n by omega)
  obtain ⟨tmp, sc2, t1, t2, t2', t3, t4⟩ := key (x := pre) (y := w) (i := (n - 1) * d) (j := 0)
    (o := Array.replicate d T.base.zero) (sc := sc1) (by omega) (by omega) (by simp) (by omega) hlast.1 cw
  rw [ext_all wsz] at t1
  have hchk := hchk t2 t3
  rw [t4, hlast.2] at hchk
  have step1 : ∀ {β : Type} (K : Array E × Array E → Res β),
      ((loop (n - 1) (pre0, Array.replicate (4 * d) T.base.zero) fun i ((pre, scratch) : Array E × Array E) => do
        let (p, scratch) ← T.mul_into true t (← slice pre (i * d) d) (← slice v ((i + 1) * d) d)
          (← slice pre ((i + 1) * d) d) scratch
        return (← splice pre ((i + 1) * d) p, scratch)) >>= K) = K (pre, sc1) :=
    fun K => by rw [c1]; rfl
  simp only [slice_ok hv0, ok_bind, a1]
  by_cases hbad : tmp[0]! ≠ T.base.one ∨ (tmp.extract 1 (1 + (d - 1))).any (· ≠ T.base.zero) = true
  · refine .inr ⟨?_, hchk.1 hbad⟩
    refine (step1 _).trans ?_
    simp only [slice_ok (show (n - 1) * d + d ≤ pre.size by omega), ok_bind, t1,
      idx_ok (show 0 < tmp.size by omega), slice_ok (show 1 + (d - 1) ≤ tmp.size by omega)]
    rw [ite_eq_left hbad]; rfl
  · have hone := Classical.byContradiction fun hc => hbad (hchk.2 hc)
    left
    -- second pass
    obtain ⟨⟨out, inv, tmp', sc3⟩, o1, o2, o3, -, -, o5, o6, o7⟩ := loop_inv (n := n - 1)
      (s := (Array.replicate (d * n) T.base.zero, w, tmp, sc2))
      (f := fun k ((out, inv, tmp, scratch) : Array E × Array E × Array E × Array E) => do
        let i := n - 1 - k
        let (o, scratch) ← T.mul_into true t inv (← slice pre ((i - 1) * d) d) (← slice out (i * d) d) scratch
        let out ← splice out (i * d) o
        let (tmp, scratch) ← T.mul_into true t inv (← slice v (i * d) d) tmp scratch
        let inv ← Tower.cloneFrom inv tmp
        return (out, inv, tmp, scratch))
      (fun k st => st.1.size = d * n ∧ st.2.1.size = d ∧ st.2.2.1.size = d ∧ st.2.2.2.size = 4 * d ∧
        (∀ i, n - k ≤ i → i < n → CanonE T.base d st.1 (i * d) ∧
          T.ev φ t st.1 (i * d) * T.ev φ t v (i * d) = 1) ∧
        CanonE T.base d st.2.1 ∧
        T.ev φ t st.2.1 * (prodN (n - k) fun i => T.ev φ t v (i * d)) = 1)
      (by
        refine ⟨by simp, wsz, t2, by simp only; omega, fun i a b => by omega, cw, ?_⟩
        simp only
        rw [Nat.sub_zero, CommSemiring.mul_comm]; exact hone)
      (by
        rintro k ⟨out, inv, tmp, sc⟩ hk ⟨A, B, C, C', D, G, F⟩
        simp only at A B C C' D G F ⊢
        generalize hi : n - 1 - k = i
        have hnk : n - k = i + 1 := by omega
        have hi1 : i < n := by omega
        have r1 := dn hi1
        have r2 := vr hi1
        have r3 := dn (show i - 1 < n by omega)
        obtain ⟨P1, P2⟩ := c4 (i - 1) (by omega)
        rw [show i - 1 + 1 = i by omega] at P2
        obtain ⟨o, sc', p1, p2, p2', p3, p4⟩ := key (x := inv) (y := pre) (i := 0) (j := (i - 1) * d)
          (o := out.extract (i * d) (i * d + d)) (sc := sc) (by omega) (by omega) (size_ext (by omega)) (by omega) G P1
        obtain ⟨tm, sc'', q1, q2, q2', q3, q4⟩ := key (x := inv) (y := v) (i := 0) (j := i * d) (o := tmp) (sc := sc')
          (by omega) r2 C (by omega) G (vc hi1)
        rw [ext_all B] at p1 q1
        obtain ⟨out', w1, w2, w3, w4⟩ := splice_ok out (i * d) o (by omega)
        rw [p2] at w3 w4
        have w3' : ∀ c, c < d → out'[i * d + c]! = o[0 + c]! := fun c hc => by rw [w3 c hc, Nat.zero_add]
        refine ⟨(out', tm, tm, sc''), ?_, by simp only; omega, q2, q2, by simp only; omega,
          fun j hj1 hj2 => ?_, q3, ?_⟩
        · simp only [slice_ok (show i * d + d ≤ out.size by omega),
            slice_ok (show (i - 1) * d + d ≤ pre.size by omega), slice_ok r2, ok_bind, p1, w1, q1,
            Tower.cloneFrom, B, q2, ite_true, pure_eq_ok]
        · by_cases hji : j = i
          · subst hji
            refine ⟨canonE_congr w3' p3, ?_⟩
            rw [hnk] at F
            simp only [prodN] at F ⊢
            rw [fr0 w3', p4, P2]
            grind
          · have fr : ∀ c, c < d → out'[j * d + c]! = out[j * d + c]! := fun c hc => w4 _ (row_disj d hji hc)
            obtain ⟨g1, g2⟩ := D j (by omega) hj2
            exact ⟨canonE_congr fr g1, by simp only; rw [fr0 fr, g2]⟩
        · rw [hnk] at F
          simp only [prodN] at F ⊢
          rw [q4, show n - (k + 1) = i by omega]
          grind)
    simp only at o2 o3 o5 o6 o7
    obtain ⟨z, z1, z2, z3, z4⟩ := splice_ok out 0 inv (by omega)
    rw [o3] at z3 z4
    have z3' : ∀ c, c < d → z[0 + c]! = inv[0 + c]! := fun c hc => by rw [z3 c hc, Nat.zero_add]
    refine ⟨z, ?_, by omega, hone, fun i hi => ?_⟩
    · refine (step1 _).trans ?_
      simp only [slice_ok (show (n - 1) * d + d ≤ pre.size by omega), ok_bind, t1,
        idx_ok (show 0 < tmp.size by omega), slice_ok (show 1 + (d - 1) ≤ tmp.size by omega)]
      rw [ite_eq_right hbad]
      refine (congrArg (fun r : Res (Array E × Array E × Array E × Array E) =>
        r.bind fun x => splice x.1 0 x.2.1) o1).trans ?_
      simp only [ok_bind', z1]
    · by_cases hi0 : i = 0
      · subst hi0
        rw [Nat.zero_mul]
        refine ⟨canonE_congr z3' o6, ?_⟩
        rw [show n - (n - 1) = 0 + 1 by omega] at o7
        simp only [prodN, Nat.zero_mul] at o7
        rw [fr0 z3']; grind
      · have fr : ∀ c, c < d → z[i * d + c]! = out[i * d + c]! := fun c hc =>
          z4 _ (by have := row_disj d hi0 hc; omega)
        obtain ⟨g1, g2⟩ := o5 i (by omega) hi
        exact ⟨canonE_congr fr g1, by rw [fr0 fr, g2]⟩

/-! ### `fold` -/

omit [DecidableEq E] in
theorem fold_round_okE (h : T.Ok φ) {t tt ta N : Nat} (ht : t ≤ T.levels.size) (htt : tt ≤ t) (hta : ta ≤ t)
    {tw a cur p1 p2 sc : Array E} {len off : Nat} (vt : VecE T tt tw (N - 1)) (as : a.size = T.degree ta)
    (ca : CanonE T.base (T.degree ta) a) (hcur : cur.size = T.degree t * N) (hp1 : p1.size = T.degree t)
    (hp2 : p2.size = T.degree t) (hsc : sc.size = 4 * T.degree t) (hlen : 2 * (len / 2) ≤ N)
    (hoff : off + len / 2 ≤ N - 1)
    (cc : ∀ j, j < 2 * (len / 2) → CanonE T.base (T.degree t) cur (j * T.degree t)) :
    ∃ z p1' p2' sc', T.fold_round t tt ta tw a len off (cur, p1, p2, sc) = .ok (z, p1', p2', sc') ∧
      z.size = T.degree t * N ∧ p1'.size = T.degree t ∧ p2'.size = T.degree t ∧ sc'.size = 4 * T.degree t ∧
      ∀ j, j < len / 2 → CanonE T.base (T.degree t) z (j * T.degree t) ∧
        T.ev φ t z (j * T.degree t) =
          T.ev φ t cur (2 * j * T.degree t) + T.ev φ t cur ((2 * j + 1) * T.degree t) +
          (T.ev φ t cur (2 * j * T.degree t) - T.ev φ t cur ((2 * j + 1) * T.degree t)) *
            T.ev φ tt tw ((off + j) * T.degree tt) * T.ev φ ta a := by
  have m1 : max t tt = t := by omega
  have m2 : max t ta = t := by omega
  have k1 := fun {x y o sc : Array E} {i j : Nat} => mixed_slices h ht (show tt ≤ T.levels.size by omega) (x := x) (y := y)
    (o := o) (sc := sc) (i := i) (j := j)
  have k2 := fun {x y o sc : Array E} {i j : Nat} => mixed_slices h ht (show ta ≤ T.levels.size by omega) (x := x) (y := y)
    (o := o) (sc := sc) (i := i) (j := j)
  simp only [m1, m2] at k1 k2
  have fr0 : ∀ {a b : Array E} {i j}, (∀ c, c < T.degree t → a[i + c]! = b[j + c]!) → T.ev φ t a i = T.ev φ t b j :=
    fun e => ev_congr h e
  have evs := fun {a b z : Array E} {i j k : Nat} => ev_sub h (t := t) (a := a) (b := b) (z := z) (i := i) (j := j) (k := k)
  have eva := fun {a b z : Array E} {i j k : Nat} => ev_add h (t := t) (a := a) (b := b) (z := z) (i := i) (j := j) (k := k)
  unfold Tower.fold_round
  generalize T.degree t = d at *
  obtain ⟨⟨z, q1, q2, sc'⟩, h1, h2, h2', h2b, h2c, h3, -⟩ := loop_inv (n := len / 2) (s := (cur, p1, p2, sc))
    (f := fun j ((cur, p1, p2, scratch) : Array E × Array E × Array E × Array E) => do
      let e ← slice cur (2 * j * d) d
      let o ← slice cur ((2 * j + 1) * d) d
      let diff ← Tower.zipAt T.base.sub e 0 d o
      let (p1, scratch) ← T.mul_mixed t diff tt (← slice tw ((off + j) * T.degree tt) (T.degree tt)) p1 scratch
      let (p2, scratch) ← T.mul_mixed t p1 ta a p2 scratch
      let sum ← Tower.zipAt T.base.add e 0 d o
      let sum ← Tower.zipAt T.base.add sum 0 d p2
      return (← splice cur (j * d) sum, p1, p2, scratch))
    (fun j st => st.1.size = d * N ∧ st.2.1.size = d ∧ st.2.2.1.size = d ∧ st.2.2.2.size = 4 * d ∧
      (∀ j', j' < j → CanonE T.base d st.1 (j' * d) ∧
        T.ev φ t st.1 (j' * d) = T.ev φ t cur (2 * j' * d) + T.ev φ t cur ((2 * j' + 1) * d) +
          (T.ev φ t cur (2 * j' * d) - T.ev φ t cur ((2 * j' + 1) * d)) *
            T.ev φ tt tw ((off + j') * T.degree tt) * T.ev φ ta a) ∧
      ∀ i, j * d ≤ i → st.1[i]! = cur[i]!)
    ⟨hcur, hp1, hp2, hsc, fun _ hj => by omega, fun _ _ => rfl⟩
    (by
      rintro j ⟨st, p1, p2, sc⟩ hj ⟨A, A1, A2, A3, B, C⟩
      simp only at A A1 A2 A3 B C ⊢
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
      have s0 : 2 * j * d + d ≤ st.size := by omega
      have s1 : (2 * j + 1) * d + d ≤ st.size := by omega
      have ze := size_ext s0
      have zo := size_ext s1
      have ge : ∀ c, c < d → (st.extract (2 * j * d) (2 * j * d + d))[0 + c]! = cur[2 * j * d + c]! :=
        fun c hc => by rw [Nat.zero_add, ext_get s0 hc, C _ (by omega)]
      have go : ∀ c, c < d → (st.extract ((2 * j + 1) * d) ((2 * j + 1) * d + d))[0 + c]! = cur[(2 * j + 1) * d + c]! :=
        fun c hc => by rw [Nat.zero_add, ext_get s1 hc, C _ (by omega)]
      simp only [slice_ok s0, slice_ok s1, ok_bind, slice_ok rt]
      generalize st.extract (2 * j * d) (2 * j * d + d) = e at *
      generalize st.extract ((2 * j + 1) * d) ((2 * j + 1) * d + d) = o at *
      have ce' := canonE_congr ge ce
      have co' := canonE_congr go co
      have ve := fr0 ge
      have vo := fr0 go
      obtain ⟨diff, d1, d2, d3, -⟩ := zipAt_get T.base.sub (r := e) (b := o) (off := 0) (d := d) (by omega) (by omega)
      obtain ⟨d4, d5⟩ := evs (z := diff) ce' co' d3
      obtain ⟨p1', sc1, e1, e2, e2', e3, e4⟩ := k1 (x := diff) (y := tw) (o := p1) (sc := sc) (i := 0)
        (j := (off + j) * T.degree tt) (by omega) rt A1 (by omega) d4 ct
      obtain ⟨p2', sc2, f1, f2, f2', f3, f4⟩ := k2 (x := p1') (y := a) (o := p2) (sc := sc1) (i := 0) (j := 0)
        (by omega) (by omega) A2 (by omega) e3 ca
      rw [ext_all (by omega)] at e1 f1
      rw [ext_all as] at f1
      obtain ⟨sm, m1, m2, m3, -⟩ := zipAt_get T.base.add (r := e) (b := o) (off := 0) (d := d) (by omega) (by omega)
      obtain ⟨m4, m5⟩ := eva (z := sm) ce' co' m3
      obtain ⟨sm', n1, n2, n3, -⟩ := zipAt_get T.base.add (r := sm) (b := p2') (off := 0) (d := d) (by omega) (by omega)
      obtain ⟨n4, n5⟩ := eva (z := sm') m4 f3 n3
      obtain ⟨st', w1, w2, w3, w4⟩ := splice_ok st (j * d) sm' (by omega)
      rw [show sm'.size = d by omega] at w3 w4
      have w3' : ∀ c, c < d → st'[j * d + c]! = sm'[0 + c]! := fun c hc => by rw [w3 c hc, Nat.zero_add]
      refine ⟨(st', p1', p2', sc2), ?_, by simp only; omega, e2, f2, by simp only; omega, fun j' hj' => ?_,
        fun i hi => ?_⟩
      · simp only [d1, ok_bind, e1, f1, m1, n1, w1, pure_eq_ok]
      · by_cases hjj : j' = j
        · subst hjj
          exact ⟨canonE_congr w3' n4, by simp only; rw [fr0 w3', n5, m5, f4, e4, d5, ve, vo]⟩
        · have fr : ∀ c, c < d → st'[j' * d + c]! = st[j' * d + c]! := fun c hc => w4 _ (row_disj d hjj hc)
          obtain ⟨g1, g2⟩ := B j' (by omega)
          exact ⟨canonE_congr fr g1, by simp only; rw [fr0 fr, g2]⟩
      · rw [Nat.add_mul] at hi
        simp only; rw [w4 i (by omega), C i (by omega)])
  exact ⟨z, q1, q2, sc', h1, h2, h2', h2b, h2c, h3⟩

omit [DecidableEq E] in
theorem fold_while_okE (h : T.Ok φ) {t tt ta N : Nat} (ht : t ≤ T.levels.size) (htt : tt ≤ t) (hta : ta ≤ t)
    {tw : Array E} (vt : VecE T tt tw (N - 1)) (k : Nat) :
    ∀ (a asq cur p1 p2 sc : Array E) (off : Nat), a.size = T.degree ta → CanonE T.base (T.degree ta) a →
      asq.size = T.degree ta → p1.size = T.degree t → p2.size = T.degree t → sc.size = 4 * T.degree t →
      cur.size = T.degree t * N → off + 2 ^ k = N →
      (∀ j, j < 2 ^ k → CanonE T.base (T.degree t) cur (j * T.degree t)) →
      ∃ z, T.fold_while t tt ta tw a asq (2 ^ k) off (cur, p1, p2, sc) = .ok z ∧ z.size = T.degree t * N ∧
        CanonE T.base (T.degree t) z ∧ T.ev φ t z =
          foldVal (fun i => T.ev φ tt tw (i * T.degree tt)) k off (T.ev φ ta a)
            fun j => T.ev φ t cur (j * T.degree t) := by
  induction k with
  | zero =>
    intro a asq cur p1 p2 sc off _ _ _ _ _ _ hc _ cc
    refine ⟨cur, ?_, hc, by have := cc 0 (by simp); simpa using this, by simp [foldVal]⟩
    rw [Tower.fold_while]; simp
  | succ k ih =>
    intro a asq cur p1 p2 sc off as ca hasq hp1 hp2 hsc hc hN cc
    have hp := Nat.two_pow_pos k
    have hhalf : 2 ^ (k + 1) / 2 = 2 ^ k := by rw [Nat.pow_succ]; omega
    have h2 : 2 ^ (k + 1) = 2 * 2 ^ k := by rw [Nat.pow_succ]; omega
    obtain ⟨cur', p1', p2', sc', e1, z1, z2, z3, z4, v1⟩ := fold_round_okE h ht htt hta (len := 2 ^ (k + 1)) (off := off)
      vt as ca hc hp1 hp2 hsc (by omega) (by omega) (by rw [hhalf, ← h2]; exact cc)
    rw [hhalf] at v1
    have dle := degree_mono h hta ht
    rw [Tower.fold_while, dite_eq_left (by omega)]
    simp only [e1, ok_bind, hhalf, foldVal]
    split
    · rename_i hk
      obtain ⟨q, sq, q1, q2, q3, q4, q5⟩ := into_slices h (show ta ≤ T.levels.size by omega) (x := a) (y := a) (o := asq)
        (sc := sc') (i := 0) (j := 0) (by omega) (by omega) hasq (by omega) ca ca
      rw [ext_all as] at q1
      obtain ⟨z, e3, z3, c3, v3⟩ := ih q q cur' p1' p2' sq (off + 2 ^ k) q2 q4 q2 z2 z3 (by omega) z1 (by omega)
        (fun j hj => (v1 j hj).1)
      refine ⟨z, ?_, z3, c3, ?_⟩
      · simp only [q1, ok_bind, Tower.cloneFrom, as, q2, ite_true]; exact e3
      · rw [v3, q5]; exact foldVal_congr _ _ _ _ _ _ fun j hj => (v1 j hj).2
    · rename_i hk
      have k0 : k = 0 := by
        rcases Nat.eq_zero_or_pos k with e | e
        · exact e
        · exact absurd (Nat.one_lt_two_pow (by omega)) hk
      obtain ⟨z, e3, z3, c3, v3⟩ := ih a asq cur' p1' p2' sc' (off + 2 ^ k) as ca hasq z2 z3 z4 z1 (by omega)
        (fun j hj => (v1 j hj).1)
      refine ⟨z, e3, z3, c3, ?_⟩
      subst k0
      rw [v3]; simp only [foldVal]; exact (v1 0 (by simp)).2

omit [DecidableEq E] in
theorem fold_run_ok (h : T.Ok φ) {te tt ta k : Nat} {vv tw a : Array E} (hv : VecE T te vv (2 ^ k))
    (vt : VecE T tt tw (2 ^ k - 1)) (va : VecE T ta a 1) :
    ∃ z, T.fold_run te tt ta vv tw a (2 ^ k) = .ok z ∧ VecE T (max (max te tt) ta) z 1 ∧
      T.ev φ (max (max te tt) ta) z = foldVal (fun i => T.ev φ tt tw (i * T.degree tt)) k 0 (T.ev φ ta a)
        fun j => T.ev φ te vv (j * T.degree te) := by
  have ht : max (max te tt) ta ≤ T.levels.size := by have := hv.lvl; have := vt.lvl; have := va.lvl; omega
  have hte : te ≤ max (max te tt) ta := by omega
  have htt : tt ≤ max (max te tt) ta := by omega
  have hta : ta ≤ max (max te tt) ta := by omega
  unfold Tower.fold_run
  generalize max (max te tt) ta = t at *
  generalize hn : 2 ^ k = n at *
  have dle := degree_mono h hte ht
  have ca : CanonE T.base (T.degree ta) a := by have := va.canon (i := 0) (by omega); simpa using this
  have as := va.size
  obtain ⟨cur, f1, f2, f3, -⟩ := loop_inv (n := n) (s := Array.replicate (T.degree t * n) T.base.zero)
    (f := fun i cur => do splice cur (i * T.degree t) (← slice vv (i * T.degree te) (T.degree te)))
    (fun i st => st.size = T.degree t * n ∧ (∀ j, j < i → CanonE T.base (T.degree t) st (j * T.degree t) ∧
        T.ev φ t st (j * T.degree t) = T.ev φ te vv (j * T.degree te)) ∧
      ∀ i', i * T.degree t ≤ i' → i' < T.degree t * n → st[i']! = T.base.zero)
    ⟨by simp, fun _ hj => by omega, fun i' _ hi' => get_replicate hi'⟩
    (by
      intro i st hi ⟨A, B, C⟩
      have r1 := row_le (T.degree t) hi
      rw [Nat.mul_comm n] at r1
      have r2 := hv.row hi
      obtain ⟨st', q1, q2, q3, q4⟩ := copyE st vv (off := i * T.degree t) (i := i * T.degree te)
        (d := T.degree te) (by omega) r2
      refine ⟨st', by simp only [slice_ok r2, ok_bind, q1], by omega, fun j hj => ?_, fun i' a b => ?_⟩
      · by_cases hji : j = i
        · subst hji
          refine ⟨fun c hc => ?_, ?_⟩
          · by_cases hcd : c < T.degree te
            · rw [q3 c hcd]; exact hv.canon hi c hcd
            · rw [q4 _ (by omega), C _ (by omega) (by omega)]; exact h.base.zero.1
          · rw [ev_extend h hte ht fun c a b => by rw [q4 _ (by omega), C _ (by omega) (by omega)]]
            exact ev_congr h q3
        · have fr : ∀ c, c < T.degree t → st'[j * T.degree t + c]! = st[j * T.degree t + c]! :=
            fun c hc => q4 _ (by have := row_disj (T.degree t) hji hc; omega)
          obtain ⟨g1, g2⟩ := B j (by omega)
          exact ⟨canonE_congr fr g1, by rw [ev_congr h fr, g2]⟩
      · rw [Nat.add_mul] at a
        rw [q4 _ (by omega), C _ (by omega) b])
  obtain ⟨z, w1, w2, w3, w4⟩ := fold_while_okE h ht htt hta (N := n) vt k a (Array.replicate (T.degree ta) T.base.zero)
    cur (Array.replicate (T.degree t) T.base.zero) (Array.replicate (T.degree t) T.base.zero)
    (Array.replicate (4 * T.degree t) T.base.zero) 0 (by omega) ca (by simp) (by simp) (by simp) (by simp) f2 (by omega)
    (fun j hj => (f3 j (by omega)).1)
  have hz : 0 + T.degree t ≤ z.size := by have := row_le (T.degree t) hv.pos; rw [Nat.mul_comm n] at this; omega
  refine ⟨z.extract 0 (0 + T.degree t), ?_, ⟨ht, by omega, by rw [size_ext hz]; omega, canonE_extract hz w3⟩, ?_⟩
  · simp only
    rw [f1]; simp only [ok_bind]
    rw [hn] at w1
    rw [w1]; exact slice_ok hz
  · rw [ev_extract h hz, w4]
    exact foldVal_congr _ _ _ _ _ _ fun j hj => (f3 j (by omega)).2

/-! ### All inputs -/

omit [DecidableEq E] in
/-- **`dot`, all inputs.** -/
theorem dot_spec (h : T.Ok φ) (a b : Array E) (n m : Nat) :
    (∃ ta tb z, VecE T ta a (n * m) ∧ VecE T tb b n ∧ T.dot a b n m = .ok z ∧
      Rows T φ (max ta tb) m (dotValE T φ ta tb a b n) z) ∨
    (T.dot a b n m = .error .fail ∧ ¬ ∃ ta tb, VecE T ta a (n * m) ∧ VecE T tb b n) := by
  rcases decode_flat_spec h a (n * m) with ⟨ta, e, va⟩ | ⟨e, hn⟩
  rotate_left
  · exact .inr ⟨by simp only [Tower.dot, e]; rfl, fun ⟨ta, _, v, _⟩ => hn ⟨ta, v⟩⟩
  rcases decode_flat_spec h b n with ⟨tb, e', vb⟩ | ⟨e', hn⟩
  rotate_left
  · exact .inr ⟨by simp only [Tower.dot, e, e', ok_bind]; rfl, fun ⟨_, tb, _, v⟩ => hn ⟨tb, v⟩⟩
  obtain ⟨z, h1, h2⟩ := dot_run_ok h false va vb
  exact .inl ⟨ta, tb, z, va, vb, by simp only [Tower.dot, e, e', ok_bind, h1], h2⟩

omit [DecidableEq E] in
/-- **`bit_product`, all inputs.** -/
theorem bit_product_spec (h : T.Ok φ) (init bases : Array E) (q : UInt64) (lo n m : Nat) :
    (∃ ti tb z, 0 < n ∧ lo + n ≤ 63 ∧ q.toNat < 2 ^ (lo + n) ∧ VecE T ti init m ∧ VecE T tb bases (n * m) ∧
      T.bit_product init bases q lo n m = .ok z ∧
      Rows T φ (max ti tb) m (bitValE T φ ti tb init bases q lo n) z) ∨
    (T.bit_product init bases q lo n m = .error .fail ∧
      ¬ (0 < n ∧ lo + n ≤ 63 ∧ q.toNat < 2 ^ (lo + n) ∧ ∃ ti tb, VecE T ti init m ∧ VecE T tb bases (n * m))) := by
  by_cases hg : n = 0 ∨ m = 0 ∨ lo + n > 63 ∨ q >>> UInt64.ofNat (lo + n) ≠ 0
  · refine .inr ⟨by simp only [Tower.bit_product, ite_eq_left hg]; rfl, ?_⟩
    rintro ⟨a, b, c, ti, tb, v, -⟩
    have := v.pos
    rcases hg with g | g | g | g
    · omega
    · omega
    · omega
    · rw [Shape.shift_iff q _ (by omega)] at g; omega
  · have a : 0 < n ∧ lo + n ≤ 63 := by omega
    have hq : q.toNat < 2 ^ (lo + n) := Nat.lt_of_not_le fun hc =>
      hg (.inr (.inr (.inr ((Shape.shift_iff q _ (by omega)).2 hc))))
    rcases decode_flat_spec h init m with ⟨ti, e, vi⟩ | ⟨e, hn⟩
    rotate_left
    · refine .inr ⟨by simp only [Tower.bit_product, ite_eq_right hg, e]; rfl, ?_⟩
      rintro ⟨_, _, _, ti, _, v, _⟩; exact hn ⟨ti, v⟩
    rcases decode_flat_spec h bases (n * m) with ⟨tb, e', vb⟩ | ⟨e', hn⟩
    rotate_left
    · refine .inr ⟨by simp only [Tower.bit_product, ite_eq_right hg, e, e', ok_bind]; rfl, ?_⟩
      rintro ⟨_, _, _, _, tb, _, v⟩; exact hn ⟨tb, v⟩
    obtain ⟨z, h1, h2⟩ := bit_product_run_ok h (q := q) a.2 vi vb
    exact .inl ⟨ti, tb, z, a.1, a.2, hq, vi, vb,
      by simp only [Tower.bit_product, ite_eq_right hg, e, e', ok_bind, h1], h2⟩

/-- **`batch_inv`, all inputs, `p` not assumed prime.** -/
theorem batch_inv_spec (h : T.Ok φ) (v w : Array E) (n : Nat) :
    (∃ t z, VecE T t v n ∧ VecE T t w 1 ∧ T.batch_inv v w n = .ok z ∧ z.size = T.degree t * n ∧
      (prodN n fun i => T.ev φ t v (i * T.degree t)) * T.ev φ t w = 1 ∧
      ∀ i, i < n → CanonE T.base (T.degree t) z (i * T.degree t) ∧
        T.ev φ t z (i * T.degree t) * T.ev φ t v (i * T.degree t) = 1) ∨
    (T.batch_inv v w n = .error .fail ∧ ¬ ∃ t, VecE T t v n ∧ VecE T t w 1 ∧
      (prodN n fun i => T.ev φ t v (i * T.degree t)) * T.ev φ t w = 1) := by
  by_cases hv : ∃ t, VecE T t v n ∧ VecE T t w 1
  · obtain ⟨t, vv, vw⟩ := hv
    have hg : ¬ w.size * n ≠ v.size := by rw [vw.size, vv.size, Nat.one_mul, Nat.mul_comm]; simp
    have hrun : T.batch_inv v w n = T.batch_inv_run t v w n := by
      simp only [Tower.batch_inv, ite_eq_right hg, decode_flat_ok h vv, decode_flat_ok h vw, ok_bind]
    rcases batch_inv_run_ok h vv vw with ⟨z, a, b, c, d⟩ | ⟨a, b⟩
    · exact .inl ⟨t, z, vv, vw, hrun.trans a, b, c, d⟩
    · refine .inr ⟨hrun.trans a, ?_⟩
      rintro ⟨t', vv', _, hall⟩
      have : t' = t := degree_inj h vv'.lvl vv.lvl
        (Nat.eq_of_mul_eq_mul_left vv.pos (vv'.size.symm.trans vv.size))
      subst this; exact b hall
  · refine .inr ⟨?_, fun ⟨t, a, b, _⟩ => hv ⟨t, a, b⟩⟩
    by_cases hg : w.size * n ≠ v.size
    · simp only [Tower.batch_inv, ite_eq_left hg]; rfl
    · rcases decode_flat_spec h v n with ⟨t, e, vv⟩ | ⟨e, _⟩
      · rcases decode_flat_spec h w 1 with ⟨t', e', vw⟩ | ⟨e', _⟩
        · exfalso; apply hv
          refine ⟨t, vv, ?_⟩
          have : t' = t := by
            apply degree_inj h vw.lvl vv.lvl
            apply Nat.eq_of_mul_eq_mul_left vv.pos
            have a := vv.size; have b := vw.size
            rw [Nat.one_mul] at b
            rw [← a, ← b, Nat.mul_comm]; exact Decidable.not_not.1 hg
          rwa [this] at vw
        · simp only [Tower.batch_inv, ite_eq_right hg, e, e', ok_bind]; rfl
      · simp only [Tower.batch_inv, ite_eq_right hg, e]; rfl

/-- The well-formed arguments of `fold`. -/
def FoldArgs (T : Tower E) (values twiddles alpha expected : Array E) (pos k te tt ta : Nat) : Prop :=
  0 < k ∧ pos < 2 ^ k ∧ VecE T te values (2 ^ k) ∧ VecE T te expected 1 ∧
    values.extract (pos * T.degree te) (pos * T.degree te + T.degree te) = expected ∧
    VecE T tt twiddles (2 ^ k - 1) ∧ VecE T ta alpha 1

/-- **`fold`, all inputs.** -/
theorem fold_spec (h : T.Ok φ) (values twiddles alpha expected : Array E) (pos : Nat) :
    (∃ k te tt ta z, FoldArgs T values twiddles alpha expected pos k te tt ta ∧
      T.fold values twiddles alpha expected pos = .ok z ∧ VecE T (max (max te tt) ta) z 1 ∧
      T.ev φ (max (max te tt) ta) z =
        foldVal (fun i => T.ev φ tt twiddles (i * T.degree tt)) k 0 (T.ev φ ta alpha)
          fun j => T.ev φ te values (j * T.degree te)) ∨
    (T.fold values twiddles alpha expected pos = .error .fail ∧
      ¬ ∃ k te tt ta, FoldArgs T values twiddles alpha expected pos k te tt ta) := by
  have wf_n : ∀ {k te}, VecE T te values (2 ^ k) → VecE T te expected 1 →
      expected.size = T.degree te ∧ 0 < T.degree te ∧ values.size = 2 ^ k * expected.size ∧
      values.size / expected.size = 2 ^ k := by
    intro k te v e
    have a := v.size; have b := e.size
    rw [Nat.one_mul] at b
    have c := degree_pos h v.lvl
    exact ⟨b, c, by rw [a, b], by rw [a, b]; exact Nat.mul_div_cancel _ c⟩
  generalize hn : (if expected.size = 0 then 0 else values.size / expected.size) = n
  by_cases hg : expected.size = 0 ∨ values.size % expected.size ≠ 0 ∨ n < 2 ∨ ¬ Shape.isPow2 n
  · refine .inr ⟨by simp only [Tower.fold, hn, ite_eq_left hg]; rfl, ?_⟩
    rintro ⟨k, te, tt, ta, hk, _, vv, ve, -⟩
    obtain ⟨a, b, c, d⟩ := wf_n vv ve
    rw [ite_eq_right (by omega), d] at hn
    subst hn
    have hk1 : 1 < 2 ^ k := Nat.one_lt_two_pow (by omega)
    rcases hg with g | g | g | g
    · omega
    · rw [c, Nat.mul_mod_left] at g; exact g rfl
    · omega
    · apply g; simp [Shape.isPow2, Nat.log2_two_pow]
  · have hg' := hg
    simp only [_root_.not_or, Decidable.not_not] at hg'
    obtain ⟨g1, g2, g3, g4⟩ := hg'
    rw [ite_eq_right g1] at hn
    have hsz : values.size = n * expected.size := by
      have := Nat.div_add_mod values.size expected.size
      rw [hn, g2, Nat.mul_comm] at this; omega
    obtain ⟨k, hk⟩ : ∃ k, n = 2 ^ k := by
      simp only [Shape.isPow2, decide_eq_true_eq] at g4; exact ⟨_, g4.2.symm⟩
    have hk0 : 0 < k := by
      rcases Nat.eq_zero_or_pos k with e | e
      · subst e; simp at hk; omega
      · exact e
    have rej : ∀ {P : Prop}, (∀ te tt ta, pos < n → VecE T te values n → VecE T te expected 1 →
        values.extract (pos * T.degree te) (pos * T.degree te + T.degree te) = expected →
        VecE T tt twiddles (n - 1) → VecE T ta alpha 1 → P) →
        (∃ k te tt ta, FoldArgs T values twiddles alpha expected pos k te tt ta) → P := by
      rintro P hP ⟨k', te, tt, ta, _, b, c, d, e, f, g⟩
      have : 2 ^ k' = n := by rw [← hn]; exact (wf_n c d).2.2.2.symm
      rw [this] at b c f
      exact hP te tt ta b c d e f g
    generalize head : T.fold values twiddles alpha expected pos = R
    simp only [Tower.fold, ite_eq_right g1, hn, ite_eq_right hg] at head
    by_cases hpos : pos ≥ n
    · exact .inr ⟨by rw [← head, ite_eq_left hpos]; rfl, rej fun _ _ _ a => by omega⟩
    rw [ite_eq_right hpos] at head
    have hpos : pos < n := by omega
    rcases decode_flat_spec h values n with ⟨te, e, vv⟩ | ⟨e, hno⟩
    rotate_left
    · exact .inr ⟨by rw [← head, e]; rfl, rej fun te _ _ _ v => (hno ⟨te, v⟩).elim⟩
    have hw : expected.size = T.degree te := Nat.eq_of_mul_eq_mul_left vv.pos (hsz.symm.trans vv.size)
    rcases check_spec (T := T) expected with ⟨c, hc⟩ | ⟨c, hno⟩
    rotate_left
    · exact .inr ⟨by rw [← head, e]; simp only [ok_bind, c]; rfl, rej fun _ _ _ _ _ v => (hno v.valid).elim⟩
    have ve : VecE T te expected 1 := ⟨vv.lvl, by omega, by omega, hc⟩
    have rp := vv.row hpos
    simp only [e, c, ok_bind, hw, slice_ok rp] at head
    by_cases hx : values.extract (pos * T.degree te) (pos * T.degree te + T.degree te) ≠ expected
    · refine .inr ⟨by rw [← head, ite_eq_left hx]; rfl, rej fun te' _ _ _ v _ x => ?_⟩
      rw [degree_inj h v.lvl vv.lvl (Nat.eq_of_mul_eq_mul_left vv.pos (v.size.symm.trans vv.size))] at x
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
    simp only [e2, e3, ok_bind] at head
    subst hk
    obtain ⟨z, w1, w2, w3⟩ := fold_run_ok h vv vt va
    exact .inl ⟨k, te, tt, ta, z, ⟨hk0, hpos, vv, ve, hx, vt, va⟩, head.symm.trans w1, w2, w3⟩

end WordField.Generic
