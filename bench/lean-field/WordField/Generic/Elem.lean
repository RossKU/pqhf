import WordField.Generic.Mul
import WordField.Apply
/-! Elements of all levels as elements of the top ring; `mul_mixed`; `apply`. -/
namespace WordField.Generic
open Lean.Grind
attribute [local instance] Semiring.natCast

variable {E : Type} [Inhabited E] {R : Type} [CommRing R] {T : Tower E} {φ : E → R}

theorem Tower.Ok.zz (h : T.Ok φ) : T.base.add T.base.zero T.base.zero = T.base.zero := by
  have z := h.base.zero
  have a := h.base.add _ _ z.1 z.1
  exact h.base.inj _ _ a.1 z.1 (by rw [a.2, z.2]; grind)

theorem Tower.Ok.zs (h : T.Ok φ) : T.base.sub T.base.zero T.base.zero = T.base.zero := by
  have z := h.base.zero
  have a := h.base.sub _ _ z.1 z.1
  exact h.base.inj _ _ a.1 z.1 (by rw [a.2, z.2]; grind)

theorem degree_pos (h : T.Ok φ) {t : Nat} (ht : t ≤ T.levels.size) : 0 < T.degree t := by
  induction t with
  | zero => exact Nat.one_pos
  | succ t ih => exact Nat.mul_pos (by have := h.k t (by omega); omega) (ih (by omega))

theorem degree_lt (h : T.Ok φ) {t t' : Nat} (hlt : t < t') (ht : t' ≤ T.levels.size) :
    T.degree t < T.degree t' := by
  induction t' with
  | zero => omega
  | succ t' ih =>
    have a := h.k t' (by omega)
    have b := degree_pos h (t := t') (by omega)
    have c : 2 * T.degree t' ≤ T.degree (t' + 1) := Nat.mul_le_mul_right _ a
    by_cases e : t = t'
    · subst e; omega
    · have := ih (by omega) (by omega); omega

theorem degree_mono (h : T.Ok φ) {t t' : Nat} (hle : t ≤ t') (ht : t' ≤ T.levels.size) :
    T.degree t ≤ T.degree t' := by
  by_cases e : t = t'
  · subst e; exact Nat.le_refl _
  · exact Nat.le_of_lt (degree_lt h (by omega) ht)

theorem degree_inj (h : T.Ok φ) {t t' : Nat} (ht : t ≤ T.levels.size) (ht' : t' ≤ T.levels.size)
    (e : T.degree t = T.degree t') : t = t' := by
  rcases Nat.lt_trichotomy t t' with a | a | a
  · have := degree_lt h a ht'; omega
  · exact a
  · have := degree_lt h a ht; omega

omit [Inhabited E] in
theorem degree_dvd {t t' : Nat} (hle : t ≤ t') : T.degree t ∣ T.degree t' := by
  induction t' with
  | zero => rw [show t = 0 by omega]; exact Nat.dvd_refl _
  | succ t' ih =>
    by_cases e : t = t' + 1
    · subst e; exact Nat.dvd_refl _
    · exact Nat.dvd_trans (ih (by omega)) (Nat.dvd_mul_left _ _)

/-- zero beyond the first `d` coefficients -/
def pad (B : Base E) (d : Nat) (f : Nat → E) (c : Nat) : E := if c < d then f c else B.zero

/-- The embedding of level `t` in level `t'` as constants: a multiplicative map `ρ` such that padding
with zeros is `ρ`, and multiplying every level-`t` block of `f` by `l` is multiplying by `ρ l`. -/
theorem embed (h : T.Ok φ) (t t' : Nat) (hle : t ≤ t') (ht : t' ≤ T.levels.size) :
    ∃ ρ : (T.lev φ t).S → (T.lev φ t').S, (∀ a b, ρ (a * b) = ρ a * ρ b) ∧ ρ 1 = 1 ∧
      (∀ f, (T.lev φ t').val (pad T.base (T.degree t) f) = ρ ((T.lev φ t).val f)) ∧
      ∀ (f g : Nat → E) (l : (T.lev φ t).S),
        (∀ i, i * T.degree t + T.degree t ≤ T.degree t' → (T.lev φ t).val (fun c => g (i * T.degree t + c)) =
          (T.lev φ t).val (fun c => f (i * T.degree t + c)) * l) →
        (T.lev φ t').val g = (T.lev φ t').val f * ρ l := by
  induction t' with
  | zero =>
    have e : t = 0 := by omega
    subst e
    refine ⟨id, fun _ _ => rfl, rfl, fun f => ?_, fun f g l hl => ?_⟩
    · exact (Tower.lev_good h 0 (by omega)).congr _ _ fun c hc => by
        have : (T.lev φ 0).d = T.degree 0 := rfl
        simp only [pad, ← this, hc, ite_true]
    · have := hl 0 (by simp)
      simpa using this
  | succ t' ih =>
    by_cases e : t = t' + 1
    · subst e
      have g := Tower.lev_good h (t' + 1) ht
      refine ⟨id, fun _ _ => rfl, rfl, fun f => ?_, fun f g l hl => ?_⟩
      · exact g.congr _ _ fun c hc => by rw [Tower.lev_d] at hc; simp only [pad, hc, ite_true]
      · have := hl 0 (by simp)
        simpa using this
    · obtain ⟨ρ, r1, r2, r3, r4⟩ := ih (by omega) (by omega)
      have g := Tower.lev_good h t' (by omega)
      have hk := h.k t' (by omega)
      have hd : (T.lev φ t').d = T.degree t' := Tower.lev_d t'
      have hle' := degree_mono h (show t ≤ t' by omega) (by omega)
      let ιt : (T.lev φ t').S → Ext (T.lev φ t').S T.levels[t']!.1 (relOf (T.lev φ t') T.levels[t']!.2) := Ext.ι
      refine ⟨fun a => ιt (ρ a), fun a b => ?_, ?_, fun f => ?_, fun f g' l hl => ?_⟩
      · show ιt (ρ (a * b)) = ιt (ρ a) * ιt (ρ b)
        rw [r1]; exact Ext.ι_mul _ _
      · show ιt (ρ 1) = 1
        rw [r2]; exact Ext.ι_one
      · apply Ext.ext; intro i
        show (T.lev φ t').val (fun c => pad T.base (T.degree t) f (i.val * (T.lev φ t').d + c)) =
          ρ ((T.lev φ t).val f) * (if i.val = 0 then 1 else 0)
        split
        · rename_i hi
          rw [← r3, hi]
          have : ∀ x : (T.lev φ t').S, x * 1 = x := Semiring.mul_one
          rw [this]; apply g.congr; intro c _; rw [Nat.zero_mul, Nat.zero_add]
        · rename_i hi
          have : ∀ x : (T.lev φ t').S, x * 0 = 0 := Semiring.mul_zero
          rw [this]; apply g.zero; intro c _
          have := Nat.mul_le_mul_right (T.lev φ t').d (show 1 ≤ i.val by omega)
          simp only [pad]; rw [ite_eq_right (by omega)]
      · let fv : Ext (T.lev φ t').S T.levels[t']!.1 (relOf (T.lev φ t') T.levels[t']!.2) := (T.lev φ (t' + 1)).val f
        show (T.lev φ (t' + 1)).val g' = fv * ιt (ρ l)
        have hc : fv * ιt (ρ l) =
          Ext.smul (ρ l) fv :=
            (CommSemiring.mul_comm _ _).trans (Ext.ι_mul_eq _ _)
        rw [hc]
        apply Ext.ext; intro i
        show (T.lev φ t').val (fun c => g' (i.val * (T.lev φ t').d + c)) =
          ρ l * (T.lev φ t').val (fun c => f (i.val * (T.lev φ t').d + c))
        rw [CommSemiring.mul_comm (ρ l)]
        apply r4; intro j hj
        obtain ⟨q, hq⟩ := degree_dvd (T := T) (show t ≤ t' by omega)
        have key : ∀ c, i.val * (T.lev φ t').d + (j * T.degree t + c) = (i.val * q + j) * T.degree t + c := by
          intro c
          have : i.val * (T.degree t * q) = i.val * q * T.degree t := by ac_rfl
          rw [hd, hq, this, Nat.add_mul]; omega
        have := hl (i.val * q + j) (by
          have k0 := key 0
          have a := Nat.mul_le_mul_right (T.degree t') (show i.val + 1 ≤ T.levels[t']!.1 from i.isLt)
          have b : T.degree (t' + 1) = T.levels[t']!.1 * T.degree t' := rfl
          rw [Nat.add_mul] at a; rw [hd] at k0; omega)
        simp only [← key] at this
        exact this

/-- The value of an element of level `t` in the ring of the top level. -/
def Tower.ev (T : Tower E) (φ : E → R) (t : Nat) (a : Array E) (off : Nat := 0) : (T.lev φ T.levels.size).S :=
  (T.lev φ T.levels.size).val (pad T.base (T.degree t) fun c => a[off + c]!)

/-- `d` valid coefficients from `off` on -/
def CanonE (B : Base E) (d : Nat) (a : Array E) (off : Nat := 0) : Prop :=
  ∀ c, c < d → B.valid a[off + c]! = true

theorem ev_congr (h : T.Ok φ) {t : Nat} {a b : Array E} {i j : Nat}
    (e : ∀ c, c < T.degree t → a[i + c]! = b[j + c]!) : T.ev φ t a i = T.ev φ t b j :=
  (Tower.lev_good h _ (Nat.le_refl _)).congr _ _ fun c _ => by
    simp only [pad]; split
    · rename_i hc; exact e c hc
    · rfl

theorem canonE_congr {B : Base E} {d : Nat} {a b : Array E} {i j : Nat}
    (e : ∀ c, c < d → a[i + c]! = b[j + c]!) (hb : CanonE B d b j) : CanonE B d a i :=
  fun c hc => by rw [e c hc]; exact hb c hc

/-- Padding with zeros does not change the value. -/
theorem ev_extend (h : T.Ok φ) {t t' : Nat} (hle : t ≤ t') (ht : t' ≤ T.levels.size) {a : Array E} {i : Nat}
    (hz : ∀ c, T.degree t ≤ c → c < T.degree t' → a[i + c]! = T.base.zero) : T.ev φ t' a i = T.ev φ t a i :=
  (Tower.lev_good h _ (Nat.le_refl _)).congr _ _ fun c _ => by
    have := degree_mono h hle ht
    simp only [pad]
    by_cases c1 : c < T.degree t
    · rw [ite_eq_left (by omega), ite_eq_left c1]
    · rw [ite_eq_right c1]; split
      · exact hz c (by omega) (by assumption)
      · rfl

theorem ev_add (h : T.Ok φ) {t : Nat} {a b z : Array E} {i j k : Nat} (ca : CanonE T.base (T.degree t) a i)
    (cb : CanonE T.base (T.degree t) b j)
    (e : ∀ c, c < T.degree t → z[k + c]! = T.base.add a[i + c]! b[j + c]!) :
    CanonE T.base (T.degree t) z k ∧ T.ev φ t z k = T.ev φ t a i + T.ev φ t b j := by
  refine ⟨fun c hc => by rw [e c hc]; exact (h.base.add _ _ (ca c hc) (cb c hc)).1, ?_⟩
  apply (Tower.lev_good h _ (Nat.le_refl _)).add; intro c _
  simp only [pad]; split
  · rename_i hc; exact ⟨ca c hc, cb c hc, e c hc⟩
  · exact ⟨h.base.zero.1, h.base.zero.1, h.zz.symm⟩

theorem ev_sub (h : T.Ok φ) {t : Nat} {a b z : Array E} {i j k : Nat} (ca : CanonE T.base (T.degree t) a i)
    (cb : CanonE T.base (T.degree t) b j)
    (e : ∀ c, c < T.degree t → z[k + c]! = T.base.sub a[i + c]! b[j + c]!) :
    CanonE T.base (T.degree t) z k ∧ T.ev φ t z k = T.ev φ t a i - T.ev φ t b j := by
  refine ⟨fun c hc => by rw [e c hc]; exact (h.base.sub _ _ (ca c hc) (cb c hc)).1, ?_⟩
  apply (Tower.lev_good h _ (Nat.le_refl _)).sub; intro c _
  simp only [pad]; split
  · rename_i hc; exact ⟨ca c hc, cb c hc, e c hc⟩
  · exact ⟨h.base.zero.1, h.base.zero.1, h.zs.symm⟩

/-- **Canonical elements with the same value in the quotient ring are equal.** -/
theorem ev_inj (h : T.Ok φ) {t : Nat} (ht : t ≤ T.levels.size) {a b : Array E} {i j : Nat}
    (ca : CanonE T.base (T.degree t) a i) (cb : CanonE T.base (T.degree t) b j)
    (e : T.ev φ t a i = T.ev φ t b j) : ∀ c, c < T.degree t → a[i + c]! = b[j + c]! := by
  intro c hc
  have := (Tower.lev_good h _ (Nat.le_refl _)).inj _ _ (fun c _ => by
    simp only [pad]; split
    · rename_i hc; exact ⟨ca c hc, cb c hc⟩
    · exact ⟨h.base.zero.1, h.base.zero.1⟩) e c (by
      rw [Tower.lev_d]; exact Nat.lt_of_lt_of_le hc (degree_mono h ht (Nat.le_refl _)))
  simpa only [pad, hc, ite_true] using this

theorem ev_zero (h : T.Ok φ) {t : Nat} {a : Array E} {i : Nat}
    (hz : ∀ c, c < T.degree t → a[i + c]! = T.base.zero) : T.ev φ t a i = 0 :=
  (Tower.lev_good h _ (Nat.le_refl _)).zero _ fun c _ => by
    simp only [pad]; split
    · rename_i hc; exact hz c hc
    · rfl

theorem CanonE.all {B : Base E} {d : Nat} {a : Array E} (ha : a.size = d) (h : CanonE B d a) : AllValid B a :=
  fun c hc => by have := h c (by omega); simpa using this
theorem AllValid.canon {B : Base E} {d : Nat} {a : Array E} (h : AllValid B a) {i : Nat} (ha : i + d ≤ a.size) :
    CanonE B d a i := fun c hc => h _ (by omega)

theorem ev_extract (h : T.Ok φ) {t : Nat} {a : Array E} {i : Nat} (hi : i + T.degree t ≤ a.size) :
    T.ev φ t (a.extract i (i + T.degree t)) = T.ev φ t a i :=
  ev_congr h fun c hc => by rw [Nat.zero_add, ext_get hi hc]

/-- `mul_into` in terms of values in the top ring. -/
theorem mul_into_ev (h : T.Ok φ) (short : Bool) {t : Nat} (ht : t ≤ T.levels.size) (x y out scratch : Array E)
    (hx : x.size = T.degree t) (hy : y.size = T.degree t) (ho : out.size = T.degree t)
    (hs : 4 * T.degree t ≤ scratch.size) (vx : AllValid T.base x) (vy : AllValid T.base y) :
    ∃ z sc, T.mul_into short t x y out scratch = .ok (z, sc) ∧ z.size = T.degree t ∧ sc.size = scratch.size ∧
      AllValid T.base z ∧ T.ev φ t z = T.ev φ t x * T.ev φ t y := by
  have hd := Tower.lev_d (T := T) (φ := φ) t
  obtain ⟨z, sc, a, b, c, d, e⟩ := mul_into_ok h short t ht x y out scratch (by omega) (by omega) (by omega)
    (by omega) vx vy
  obtain ⟨ρ, r1, -, r3, -⟩ := embed h t _ ht (Nat.le_refl _)
  refine ⟨z, sc, a, by omega, c, d, ?_⟩
  simp only [Tower.ev]
  rw [r3, r3, r3, ← r1]
  exact congrArg ρ e

/-- `mul_mixed`: operands of any two levels. -/
theorem mul_mixed_ok (h : T.Ok φ) {tx ty : Nat} (hx : tx ≤ T.levels.size) (hy : ty ≤ T.levels.size)
    (x y out scratch : Array E) (sx : x.size = T.degree tx) (sy : y.size = T.degree ty)
    (so : out.size = T.degree (max tx ty)) (hs : 4 * T.degree (max tx ty) ≤ scratch.size)
    (vx : AllValid T.base x) (vy : AllValid T.base y) :
    ∃ z sc, T.mul_mixed tx x ty y out scratch = .ok (z, sc) ∧ z.size = T.degree (max tx ty) ∧
      sc.size = scratch.size ∧ AllValid T.base z ∧
      T.ev φ (max tx ty) z = T.ev φ tx x * T.ev φ ty y := by
  -- the ordered case; the three branches of F:645-658
  have go : ∀ (th : Nat) (x : Array E) (tl : Nat) (l : Array E), tl ≤ th → th ≤ T.levels.size →
      x.size = T.degree th → l.size = T.degree tl → out.size = T.degree th → 4 * T.degree th ≤ scratch.size →
      AllValid T.base x → AllValid T.base l →
      ∃ z sc, (if th = tl then T.mul_into true th x l out scratch
        else if tl = 0 then (do
          let out ← loop (min out.size x.size) out fun c out => do put out c (T.base.mul (← idx x c) (← idx l 0))
          return (out, scratch))
        else
          loop (min (out.size / l.size) (x.size / l.size)) (out, scratch) fun i (out, scratch) => do
            let (o, scratch) ← T.mul_into true tl (← slice x (i * l.size) l.size) l (← slice out (i * l.size) l.size) scratch
            return (← splice out (i * l.size) o, scratch)) = .ok (z, sc) ∧ z.size = T.degree th ∧
        sc.size = scratch.size ∧ AllValid T.base z ∧ T.ev φ th z = T.ev φ th x * T.ev φ tl l := by
    intro th x tl l hle hth sx sl so hs vx vl
    split
    · rename_i e; subst e
      exact mul_into_ev h true hth x l out scratch sx sl so hs vx vl
    · rename_i hne
      have gd := Tower.lev_good h tl (by omega)
      have hdl := Tower.lev_d (T := T) (φ := φ) tl
      have hpos := degree_pos h (show tl ≤ T.levels.size by omega)
      obtain ⟨q, hq⟩ := degree_dvd (T := T) hle
      obtain ⟨ρ1, m1, -, p1, b1⟩ := embed h tl th hle hth
      obtain ⟨ρ2, m2, -, p2, -⟩ := embed h th _ hth (Nat.le_refl _)
      obtain ⟨ρ3, -, -, p3, -⟩ := embed h tl _ (show tl ≤ T.levels.size by omega) (Nat.le_refl _)
      have gt := Tower.lev_good h T.levels.size (Nat.le_refl _)
      -- blockwise products give the product
      have fin : ∀ z : Array E, (∀ i, i < q → (T.lev φ tl).at z (i * T.degree tl) =
          (T.lev φ tl).at x (i * T.degree tl) * (T.lev φ tl).at l) →
          T.ev φ th z = T.ev φ th x * T.ev φ tl l := by
        intro z hz
        have e1 := b1 (fun c => x[c]!) (fun c => z[c]!) ((T.lev φ tl).at l) (by
          intro i hi
          have : i < q := by
            rw [hq] at hi
            refine Nat.lt_of_not_le fun hc => ?_
            have := Nat.mul_le_mul_right (T.degree tl) hc
            rw [Nat.mul_comm q] at this; omega
          exact hz i this)
        have pp : ∀ f : Nat → E, (T.lev φ T.levels.size).val (pad T.base (T.degree tl) f) =
            ρ2 (ρ1 ((T.lev φ tl).val f)) := by
          intro f
          rw [← p1, ← p2]; apply gt.congr; intro c _
          simp only [pad]
          have := degree_mono h hle hth
          by_cases c1 : c < T.degree tl
          · simp only [c1, show c < T.degree th by omega, ite_true]
          · simp only [c1, ite_false, ite_self]
        simp only [Tower.ev, Nat.zero_add]
        rw [p2, p2, pp, e1, m2]
        simp only [Lev.at, Nat.zero_add]
      split
      · rename_i h0
        subst h0
        have d1 : T.degree 0 = 1 := rfl
        rw [d1] at sl
        obtain ⟨z, a, b, c, -⟩ := loop_put (T.degree th) 0 out (fun c => T.base.mul x[c]! l[0]!)
          (fun c out => do put out c (T.base.mul (← idx x c) (← idx l 0))) (by omega)
          (fun c st hc _ _ => by rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add]; rfl)
        simp only [Nat.zero_add] at c
        refine ⟨z, scratch, ?_, by omega, rfl, ?_, fin z fun i hi => ?_⟩
        · rw [so, sx, Nat.min_self, a]; rfl
        · intro i hi; rw [c i (by omega)]; exact (h.base.mul _ _ (vx i (by omega)) (vl 0 (by omega))).1
        · rw [d1, Nat.one_mul] at hq
          show φ _ = φ _ * φ _
          simp only [d1, Nat.mul_one, Nat.add_zero]
          rw [c i (by omega)]; exact (h.base.mul _ _ (vx i (by omega)) (vl 0 (by omega))).2
      · have hqd : T.degree th / T.degree tl = q := by rw [hq]; exact Nat.mul_div_cancel_left _ hpos
        have rowq : ∀ i, i < q → i * T.degree tl + T.degree tl ≤ T.degree th := fun i hi => by
          have := Nat.mul_le_mul_right (T.degree tl) (show i + 1 ≤ q from hi)
          rw [Nat.add_mul, Nat.mul_comm q, ← hq] at this; omega
        simp only [sl, so, sx, hqd, Nat.min_self]
        obtain ⟨⟨z, sc⟩, a, b1, b2, b3, b4⟩ := loop_inv (n := q) (s := (out, scratch))
          (f := fun i (out, scratch) => do
            let (o, scratch) ← T.mul_into true tl (← slice x (i * T.degree tl) (T.degree tl)) l
              (← slice out (i * T.degree tl) (T.degree tl)) scratch
            return (← splice out (i * T.degree tl) o, scratch))
          (fun i st => st.1.size = T.degree th ∧ st.2.size = scratch.size ∧
            (∀ c, c < i * T.degree tl → T.base.valid st.1[c]! = true) ∧
            ∀ j, j < i → (T.lev φ tl).at st.1 (j * T.degree tl) =
              (T.lev φ tl).at x (j * T.degree tl) * (T.lev φ tl).at l)
          ⟨so, rfl, fun c hc => by omega, fun j hj => by omega⟩
          (by
            rintro i ⟨out', sc⟩ hi ⟨c1, c2, c3, c4⟩
            simp only at c1 c2 c3 c4 ⊢
            have rq := rowq i hi
            have s1 : i * T.degree tl + T.degree tl ≤ x.size := by omega
            have s2 : i * T.degree tl + T.degree tl ≤ out'.size := by omega
            have := degree_mono h hle hth
            obtain ⟨o, sc', d1, d2, d3, d4, d5⟩ := mul_into_ok h true tl (by omega) _ l _ sc
              (by rw [size_ext s1, hdl]) (by omega) (by rw [size_ext s2, hdl]) (by omega) (all_extract vx s1) vl
            obtain ⟨out'', f1, f2, f3, f4⟩ := splice_ok out' (i * T.degree tl) o (by omega)
            have ate := at_extract gd (a := x) (i := i * T.degree tl) (by omega)
            rw [hdl] at ate
            refine ⟨(out'', sc'), by simp only [slice_ok s1, slice_ok s2, ok_bind, d1, f1, pure_eq_ok],
              by simp only; omega, by simp only; omega, fun c hc => ?_, fun j hj => ?_⟩
            · simp only at hc ⊢
              rw [Nat.add_mul, Nat.one_mul] at hc
              by_cases hc' : c < i * T.degree tl
              · rw [f4 c (.inl hc')]; exact c3 c hc'
              · have := f3 (c - i * T.degree tl) (by omega)
                rw [show i * T.degree tl + (c - i * T.degree tl) = c by omega] at this
                rw [this]; exact d4 _ (by omega)
            · simp only
              by_cases hji : j = i
              · subst hji
                rw [← ate, ← d5]
                exact gd.at_congr fun c hc => by rw [f3 c (by omega), Nat.zero_add]
              · rw [← c4 j (by omega)]
                exact gd.at_congr fun c hc => f4 _ (.inl (by
                  have := Nat.mul_le_mul_right (T.degree tl) (show j + 1 ≤ i by omega)
                  rw [Nat.add_mul] at this; omega)))
        simp only at b1 b2 b3 b4
        rw [Nat.mul_comm q, ← hq] at b3
        exact ⟨z, sc, a, b1, b2, fun c hc => b3 c (by omega), fin z b4⟩
  unfold Tower.mul_mixed
  split
  · rename_i hle
    rw [Nat.max_eq_left hle] at so hs ⊢
    exact go tx x ty y hle hx sx sy so hs vx vy
  · rename_i hle
    rw [Nat.max_eq_right (by omega)] at so hs ⊢
    obtain ⟨z, sc, a, b, c, d, e⟩ := go ty y tx x (by omega) hy sy sx so hs vy vx
    exact ⟨z, sc, a, b, c, d, by rw [e, CommSemiring.mul_comm]⟩

/-- `a` holds `count >= 1` canonical elements of level `t`. -/
structure VecE (T : Tower E) (t : Nat) (a : Array E) (count : Nat) : Prop where
  lvl : t ≤ T.levels.size
  pos : 0 < count
  size : a.size = count * T.degree t
  valid : AllValid T.base a

omit [Inhabited E] in
theorem level_spec (w : Nat) :
    (∃ t, T.level w = .ok t ∧ t ≤ T.levels.size ∧ w = T.degree t) ∨
    (T.level w = .error .fail ∧ ¬ ∃ t, t ≤ T.levels.size ∧ w = T.degree t) := by
  have key : ∀ n, n ≤ T.levels.size + 1 →
      (∃ t, (List.range n).foldl (fun found t => if T.degree t = w then some t else found) none = some t ∧
        t < n ∧ w = T.degree t) ∨
      ((List.range n).foldl (fun found t => if T.degree t = w then some t else found) none = none ∧
        ¬ ∃ t, t < n ∧ w = T.degree t) := by
    intro n hn
    induction n with
    | zero => exact .inr ⟨rfl, fun ⟨t, ht, _⟩ => by omega⟩
    | succ n ih =>
      rw [List.range_succ, List.foldl_append]
      simp only [List.foldl_cons, List.foldl_nil]
      split
      · rename_i e; exact .inl ⟨n, rfl, by omega, e.symm⟩
      · rename_i e
        rcases ih (by omega) with ⟨t, a, b, c⟩ | ⟨a, b⟩
        · exact .inl ⟨t, a, by omega, c⟩
        · refine .inr ⟨a, fun ⟨t, ht, e'⟩ => ?_⟩
          by_cases htn : t = n
          · subst htn; exact e e'.symm
          · exact b ⟨t, by omega, e'⟩
  unfold Tower.level
  rcases key _ (Nat.le_refl _) with ⟨t, a, b, c⟩ | ⟨a, b⟩
  · exact .inl ⟨t, by rw [a], by omega, c⟩
  · exact .inr ⟨by rw [a], fun ⟨t, ht, e⟩ => b ⟨t, by omega, e⟩⟩

theorem check_spec (a : Array E) :
    (T.check a = .ok () ∧ AllValid T.base a) ∨ (T.check a = .error .fail ∧ ¬ AllValid T.base a) := by
  unfold Tower.check
  split
  · rename_i e
    rw [Array.all_eq_true] at e
    exact .inl ⟨rfl, fun i hi => by rw [getElem!_pos a i hi]; exact e i hi⟩
  · rename_i e
    refine .inr ⟨rfl, fun hv => e ?_⟩
    rw [Array.all_eq_true]
    intro i hi; have := hv i hi; rwa [getElem!_pos a i hi] at this

theorem decode_flat_spec (_h : T.Ok φ) (a : Array E) (n : Nat) :
    (∃ t, T.decode_flat a n = .ok t ∧ VecE T t a n) ∨
    (T.decode_flat a n = .error .fail ∧ ¬ ∃ t, VecE T t a n) := by
  unfold Tower.decode_flat Tower.shape
  split
  · rename_i h1
    refine .inr ⟨rfl, ?_⟩
    rintro ⟨t, v⟩
    rcases h1 with h1 | h1
    · have := v.pos; omega
    · exact h1 (by rw [v.size]; exact Nat.mul_mod_right _ _)
  · rename_i h1
    have hn : 0 < n := by omega
    have he : n * (a.size / n) = a.size := by have := Nat.div_add_mod a.size n; omega
    rcases level_spec (T := T) (a.size / n) with ⟨t, e, b, c⟩ | ⟨e, b⟩
    · rcases check_spec (T := T) a with ⟨f, v⟩ | ⟨f, v⟩
      · exact .inl ⟨t, by simp only [e, f, ok_bind, pure_eq_ok], ⟨b, hn, by rw [← c, he], v⟩⟩
      · exact .inr ⟨by simp only [e, f, ok_bind]; rfl, fun ⟨_, v'⟩ => v v'.valid⟩
    · refine .inr ⟨by simp only [e]; rfl, fun ⟨t, v⟩ => b ⟨t, v.lvl, ?_⟩⟩
      rw [v.size]; exact Nat.mul_div_cancel_left _ hn

theorem decode_flat_ok (h : T.Ok φ) {a : Array E} {n t : Nat} (v : VecE T t a n) : T.decode_flat a n = .ok t := by
  rcases decode_flat_spec h a n with ⟨t', e, v'⟩ | ⟨_, e⟩
  · rw [e, degree_inj h v'.lvl v.lvl (Nat.eq_of_mul_eq_mul_left v.pos (v'.size.symm.trans v.size))]
  · exact absurd ⟨t, v⟩ e

theorem degree_max (h : T.Ok φ) {t t' : Nat} (ht : t ≤ T.levels.size) (ht' : t' ≤ T.levels.size) :
    max (T.degree t) (T.degree t') = T.degree (max t t') := by
  rcases Nat.le_total t t' with a | a
  · rw [Nat.max_eq_right a, Nat.max_eq_right (degree_mono h a ht')]
  · rw [Nat.max_eq_left a, Nat.max_eq_left (degree_mono h a ht)]

theorem resize_size (a : Array E) (d : Nat) : (T.resize a d).size = d := by simp [Tower.resize]

theorem resize_get {a : Array E} {d i : Nat} (h : i < d) :
    (T.resize a d)[i]! = if i < a.size then a[i]! else T.base.zero := by
  rw [getElem!_pos _ i (by rw [resize_size]; exact h)]; simp [Tower.resize]

theorem resize_ok (h : T.Ok φ) {t t' : Nat} (ht : t ≤ t') (ht' : t' ≤ T.levels.size) {a : Array E}
    (v : VecE T t a 1) : AllValid T.base (T.resize a (T.degree t')) ∧
      T.ev φ t' (T.resize a (T.degree t')) = T.ev φ t a := by
  have sz := v.size
  rw [Nat.one_mul] at sz
  have dm := degree_mono h ht ht'
  constructor
  · intro c hc
    rw [resize_size] at hc; rw [resize_get hc]
    split
    · exact v.valid c (by assumption)
    · exact h.base.zero.1
  · rw [ev_extend h ht ht' fun c a b => by rw [Nat.zero_add, resize_get b, ite_eq_right (by omega)]]
    exact ev_congr h fun c hc => by rw [Nat.zero_add, resize_get (by omega), ite_eq_left (by omega)]

/-- **`apply` on the generic path, all inputs, any tower, both versions.**  Either both operands are
canonical elements and the result is canonical and equal to their sum, difference or product in the
iterated quotient ring, or the call returns an error. -/
theorem apply_spec (h : T.Ok φ) (short : Bool) (op : Shape.Op) (a b : Array E) :
    (∃ ta tb z, VecE T ta a 1 ∧ VecE T tb b 1 ∧ T.apply short op a b = .ok z ∧
      VecE T (max ta tb) z 1 ∧
      T.ev φ (max ta tb) z = Shape.opVal op (T.ev φ ta a) (T.ev φ tb b)) ∨
    (T.apply short op a b = .error .fail ∧ ¬ ∃ ta tb, VecE T ta a 1 ∧ VecE T tb b 1) := by
  rcases level_spec (T := T) a.size with ⟨ta, e1, a1, a2⟩ | ⟨e1, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [Tower.apply, e1]; rfl, fun ⟨ta, _, v, _⟩ => hno ⟨ta, v.lvl, by have := v.size; omega⟩⟩
  rcases check_spec (T := T) a with ⟨e2, a3⟩ | ⟨e2, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [Tower.apply, e1, e2, ok_bind]; rfl, fun ⟨_, _, v, _⟩ => hno v.valid⟩
  rcases level_spec (T := T) b.size with ⟨tb, e3, b1, b2⟩ | ⟨e3, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [Tower.apply, e1, e2, e3, ok_bind]; rfl,
      fun ⟨_, tb, _, v⟩ => hno ⟨tb, v.lvl, by have := v.size; omega⟩⟩
  rcases check_spec (T := T) b with ⟨e4, b3⟩ | ⟨e4, hno⟩
  rotate_left
  · exact .inr ⟨by simp only [Tower.apply, e1, e2, e3, e4, ok_bind]; rfl, fun ⟨_, _, _, v⟩ => hno v.valid⟩
  left
  have va : VecE T ta a 1 := ⟨a1, by omega, by omega, a3⟩
  have vb : VecE T tb b 1 := ⟨b1, by omega, by omega, b3⟩
  have ht : max ta tb ≤ T.levels.size := by omega
  obtain ⟨cx, ex⟩ := resize_ok h (Nat.le_max_left ta tb) ht va
  obtain ⟨cy, ey⟩ := resize_ok h (Nat.le_max_right ta tb) ht vb
  have sx := resize_size (T := T) a (T.degree (max ta tb))
  have sy := resize_size (T := T) b (T.degree (max ta tb))
  refine ⟨ta, tb, ?_⟩
  simp only [Tower.apply, e1, e2, e3, e4, ok_bind, degree_max h a1 b1]
  generalize T.resize a (T.degree (max ta tb)) = x at *
  generalize T.resize b (T.degree (max ta tb)) = y at *
  have ccx : CanonE T.base (T.degree (max ta tb)) x := cx.canon (by omega)
  have ccy : CanonE T.base (T.degree (max ta tb)) y := cy.canon (by omega)
  cases op with
  | add =>
    obtain ⟨z, h1, h2, h3, -⟩ := loop_put (T.degree (max ta tb)) 0
      (Array.replicate (T.degree (max ta tb)) T.base.zero) (fun i => T.base.add x[i]! y[i]!)
      (fun i o => do put o i (T.base.add (← idx x i) (← idx y i))) (by simp)
      (fun c st hc _ _ => by rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add]; rfl)
    rw [Array.size_replicate] at h2
    obtain ⟨c1, c2⟩ := ev_add h (z := z) (k := 0) ccx ccy (fun c hc => by rw [h3 c hc, Nat.zero_add])
    exact ⟨z, va, vb, h1, ⟨ht, by omega, by omega, c1.all h2⟩, by rw [Shape.opVal, ← ex, ← ey]; exact c2⟩
  | sub =>
    obtain ⟨z, h1, h2, h3, -⟩ := loop_put (T.degree (max ta tb)) 0
      (Array.replicate (T.degree (max ta tb)) T.base.zero) (fun i => T.base.sub x[i]! y[i]!)
      (fun i o => do put o i (T.base.sub (← idx x i) (← idx y i))) (by simp)
      (fun c st hc _ _ => by rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add]; rfl)
    rw [Array.size_replicate] at h2
    obtain ⟨c1, c2⟩ := ev_sub h (z := z) (k := 0) ccx ccy (fun c hc => by rw [h3 c hc, Nat.zero_add])
    exact ⟨z, va, vb, h1, ⟨ht, by omega, by omega, c1.all h2⟩, by rw [Shape.opVal, ← ex, ← ey]; exact c2⟩
  | mul =>
    obtain ⟨z, sc, h1, h2, -, h4, h5⟩ := mul_into_ev h short ht x y (Array.replicate x.size T.base.zero)
      (Array.replicate (4 * x.size) T.base.zero) sx sy (by simp [sx]) (by simp [sx]) cx cy
    exact ⟨z, va, vb, by simp only [Tower.mul, h1, ok_bind, pure_eq_ok], ⟨ht, by omega, by omega, h4⟩,
      by rw [Shape.opVal, h5, ex, ey]⟩

end WordField.Generic
