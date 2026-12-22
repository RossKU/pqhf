import WordField.Generic.Bytes
/-!
The 31-bit speedup refines the generic path: for every tower that `Word::recognize` accepts and for
all inputs, valid or not, both return the same result.
-/
namespace WordField
open Lean.Grind Generic
open Shape (Model)
attribute [local instance] Semiring.natCast

/-- W:85-89, the closure `binomial` -/
def binomial (terms : Array (Nat × Array UInt64)) : Option (Option (Array UInt64)) :=
  if terms.size = 0 then some none
  else if terms.size = 1 ∧ terms[0]!.1 = 0 then some (some terms[0]!.2)
  else none

/-- W:80-114, `Word::recognize`; the variant `S21`, ... is given by `K1`, `K2` of the shape -/
def recognize (p : UInt64) (T : Tower UInt64) : Option Shape :=
  if ¬ (16777216 < p ∧ p < 2147483648) ∨ widthOf p.toNat ≠ 4 then none
  else if T.levels.size = 0 then none
  else
    let k1 := T.levels[0]!.1
    match binomial T.levels[0]!.2 with
    | none => none
    | some o1 =>
      let c1 := (o1.getD (Array.replicate 1 0))[0]!
      if T.levels.size = 1 then
        if k1 = 2 ∨ k1 = 3 then some (Shape.new k1 1 p c1 (Array.replicate k1 0)) else none
      else
        match binomial T.levels[1]!.2 with
        | none => none
        | some o2 =>
          let k2 := T.levels[1]!.1
          let n2 := o2.getD (Array.replicate k1 0)
          if T.levels.size > 2 then none
          else if (k1 = 2 ∨ k1 = 3) ∧ (k2 = 1 ∨ k2 = 2) then some (Shape.new k1 k2 p c1 n2) else none

/-- The interpretation of a base element. -/
abbrev phi (p : UInt64) [NeZero p.toNat] : UInt64 → Fin p.toNat := fun x => ((x.toNat : Nat) : Fin p.toNat)

section
variable {p : UInt64} [NeZero p.toNat] {T : Tower UInt64}

theorem ι_nat {S : Type} [CommRing S] {k : Nat} {c : Nat → S} (n : Nat) :
    (Ext.ι (n : S) : Ext S k c) = ((n : Nat) : Ext S k c) := by
  induction n with
  | zero => rw [Semiring.natCast_zero, Semiring.natCast_zero]; exact Ext.ι_zero
  | succ n ih =>
    rw [Semiring.natCast_succ, Semiring.natCast_succ, Ext.ι_add, ih, Ext.ι_one]

/-- A recognized level polynomial is a constant. -/
theorem binomial_rel {L : Lev UInt64} (g : L.Good T.base) (hz : T.base.zero = 0) {k : Nat} (hk : 0 < k)
    {terms : Array (Nat × Array UInt64)} {o : Option (Array UInt64)} (hb : binomial terms = some o) :
    (Ext.X : Ext L.S k (relOf L terms)) ^ k = Ext.ι (L.at (o.getD (Array.replicate L.d 0))) := by
  unfold binomial at hb
  split at hb
  · rename_i h0
    simp only [Option.some.injEq] at hb; subst hb
    rw [rel_sum L k hk terms fun l hl => by omega, h0]
    simp only [sumN, Option.getD_none]
    have : L.at (Array.replicate L.d (0 : UInt64)) = 0 := g.zero _ fun c hc => by
      rw [Nat.zero_add, get_replicate hc, hz]
    rw [this]; exact Ext.ι_zero.symm
  · split at hb
    · rename_i h1
      simp only [Option.some.injEq] at hb; subst hb
      rw [rel_sum L k hk terms fun l hl => by rw [show l = 0 by omega, h1.2]; exact hk, h1.1]
      simp only [sumN, Option.getD_some, h1.2]; grind
    · simp at hb

theorem binomial_canon {t : Nat} (h : T.Ok (phi p)) (hb0 : T.base = smallP p) (ht : t < T.levels.size)
    {o : Option (Array UInt64)} (hb : binomial T.levels[t]!.2 = some o) :
    (o.getD (Array.replicate (T.degree t) 0)).size = T.degree t ∧
    ∀ c, c < T.degree t → (o.getD (Array.replicate (T.degree t) 0))[c]!.toNat < p.toNat := by
  have hp : 0 < p.toNat := Nat.pos_of_ne_zero (NeZero.ne _)
  unfold binomial at hb
  split at hb
  · simp only [Option.some.injEq] at hb; subst hb
    exact ⟨by simp, fun c hc => by rw [Option.getD_none, get_replicate hc]; exact hp⟩
  · split at hb
    · rename_i h1
      simp only [Option.some.injEq] at hb; subst hb
      obtain ⟨-, a, b⟩ := h.terms t ht 0 (by omega)
      refine ⟨a, fun c hc => ?_⟩
      have := b c hc
      rw [hb0] at this
      simpa [smallP, UInt64.lt_iff_toNat_lt] using this
    · simp at hb

/-- What links a recognized tower with its shape: the ring of level `N` (the top level) satisfies the
relations of `Shape.Model`, and values are polynomials in the same basis. -/
structure Link (p : UInt64) [NeZero p.toNat] (T : Tower UInt64) (s : Shape) (N : Nat) : Prop where
  sok : s.Ok
  md : s.md.p = p
  lvls : N = s.K2
  deg : ∀ t, t ≤ s.K2 → T.degree t = s.deg t
  hp : ((p.toNat : Nat) : (T.lev (phi p) N).S) = 0
  XY : ∃ X Y : (T.lev (phi p) N).S, X ^ s.K1 = ((s.c1.toNat : Nat) : (T.lev (phi p) N).S) ∧
    (s.K2 = 2 → Y ^ 2 = sumN s.K1 fun i => ((s.n2[i]!.toNat : Nat) : (T.lev (phi p) N).S) * X ^ i) ∧
    ∀ f : Nat → UInt64, (T.lev (phi p) N).val f =
      sumN (s.K1 * s.K2) fun c => (((f c).toNat : Nat) : (T.lev (phi p) N).S) * (X ^ (c % s.K1) * Y ^ (c / s.K1))

theorem cast_p : ((p.toNat : Nat) : Fin p.toNat) = 0 := (IsCharP.natCast_eq_zero_iff _ _).2 (Nat.mod_self _)

theorem sum_split {S : Type} [CommRing S] (k : Nat) (hk : 0 < k) (g : Nat → S) (X Y : S) :
    sumN (k * 2) (fun c => g c * (X ^ (c % k) * Y ^ (c / k))) =
      sumN k (fun c => g c * X ^ c) + sumN k (fun c => g (k + c) * X ^ c) * Y := by
  have tail : ∀ m, m ≤ k → sumN (k + m) (fun c => g c * (X ^ (c % k) * Y ^ (c / k))) =
      sumN k (fun c => g c * X ^ c) + sumN m (fun c => g (k + c) * X ^ c) * Y := by
    intro m hm
    induction m with
    | zero =>
      simp only [Nat.add_zero, sumN]
      rw [sumN_congr (g := fun c => g c * X ^ c) fun c hc => by
        rw [Nat.mod_eq_of_lt hc, Nat.div_eq_of_lt hc]; grind]
      grind
    | succ m ih =>
      rw [show k + (m + 1) = k + m + 1 by omega]
      simp only [sumN]
      rw [ih (by omega), show (k + m) % k = m by rw [Nat.add_mod_left]; exact Nat.mod_eq_of_lt (by omega),
        show (k + m) / k = 1 by rw [Nat.add_div_left _ hk, Nat.div_eq_of_lt (by omega)]]
      grind
  rw [show k * 2 = k + k by omega]; exact tail k (Nat.le_refl _)

theorem two_terms {S : Type} [CommRing S] (g : Nat → S) (Y : S) :
    sumN 2 (fun i => g i * Y ^ i) = g 0 + g 1 * Y := by simp only [sumN]; grind

theorem sumN_n {S : Type} [CommRing S] {n m : Nat} (e : n = m) (f : Nat → S) : sumN n f = sumN m f := by rw [e]

/-- **Every tower accepted by `recognize` is linked to its shape.** -/
theorem recognize_link (h : T.Ok (phi p)) (hb : T.base = smallP p) {s : Shape} (hr : recognize p T = some s) :
    Link p T s T.levels.size := by
  have z0 : T.base.zero = 0 := by rw [hb]; rfl
  unfold recognize at hr
  split at hr
  · simp at hr
  rename_i hrange
  rw [_root_.not_or, Decidable.not_not] at hrange
  obtain ⟨⟨lo, hi⟩, -⟩ := hrange
  have lo : 2 ^ 24 < p.toNat := by simpa [UInt64.lt_iff_toNat_lt] using lo
  have hi : p.toNat < 2 ^ 31 := by simpa [UInt64.lt_iff_toNat_lt] using hi
  split at hr
  · simp at hr
  rename_i hsz
  simp only at hr
  split at hr
  · simp at hr
  rename_i o1 ho1
  -- level 1
  have g0 := Tower.lev_good h 0 (by omega)
  have k1 := h.k 0 (by omega)
  have b1 := binomial_canon h hb (t := 0) (by omega) ho1
  have d0 : T.degree 0 = 1 := rfl
  rw [d0] at b1
  have r1 := binomial_rel (T := T) g0 z0 (k := T.levels[0]!.1) (by omega) ho1
  have ld0 : (T.lev (phi p) 0).d = 1 := rfl
  rw [ld0] at r1
  have at0 : ∀ a : Array UInt64, (T.lev (phi p) 0).at a = ((a[0]!.toNat : Nat) : Fin p.toNat) := fun a => rfl
  rw [at0] at r1
  have c1lt := b1.2 0 (by omega)
  generalize (o1.getD (Array.replicate 1 0))[0]! = c1 at *
  have d1 : T.degree 1 = T.levels[0]!.1 := by simp [Tower.degree]
  obtain ⟨hp1, X, hX, v1⟩ : ((p.toNat : Nat) : (T.lev (phi p) 1).S) = 0 ∧ ∃ X : (T.lev (phi p) 1).S,
      X ^ T.levels[0]!.1 = ((c1.toNat : Nat) : (T.lev (phi p) 1).S) ∧
      ∀ f : Nat → UInt64, (T.lev (phi p) 1).val f =
        sumN T.levels[0]!.1 fun i => (((f i).toNat : Nat) : (T.lev (phi p) 1).S) * X ^ i := by
    let S0 := (T.lev (phi p) 0).S
    let A := Ext S0 T.levels[0]!.1 (relOf (T.lev (phi p) 0) T.levels[0]!.2)
    refine ⟨?_, (Ext.X : A), ?_, fun f => ?_⟩
    · have e : ((p.toNat : Nat) : S0) = 0 := cast_p
      have : ((p.toNat : Nat) : A) = 0 := by rw [← ι_nat, e]; exact Ext.ι_zero
      exact this
    · exact r1.trans (ι_nat (S := S0) _)
    · refine (Ext.eq_poly (R := S0) _).trans (sumN_congr fun i hi => ?_)
      have e : (Ext.at' ((T.lev (phi p) 1).val f : A) i) = (((f i).toNat : Nat) : S0) := by
        simp only [Ext.at', hi, dite_true]
        show (((f (i * 1 + 0)).toNat : Nat) : Fin p.toNat) = _
        rw [Nat.mul_one, Nat.add_zero]; rfl
      have : (Ext.ι (Ext.at' ((T.lev (phi p) 1).val f : A) i) : A) = (((f i).toNat : Nat) : A) := by
        rw [e]; exact ι_nat _
      exact congrArg (fun z : A => z * (Ext.X : A) ^ i) this
  split at hr
  · -- one level
    rename_i hs1
    split at hr
    · rename_i hk
      simp only [Option.some.injEq] at hr
      subst hr
      refine ⟨Shape.new_ok _ _ p c1 _ ⟨hk, .inl rfl⟩ lo hi c1lt (by simp)
          (fun i hi => by rw [get_replicate hi]; show 0 < _; omega), rfl, hs1, ?_, by rw [hs1]; exact hp1, ?_⟩
      · intro t ht
        have : t = 0 ∨ t = 1 := by simp only [Shape.new] at ht; omega
        rcases this with rfl | rfl
        · rfl
        · exact d1
      · rw [hs1]
        refine ⟨X, 0, hX, fun h => by simp [Shape.new] at h, fun f => ?_⟩
        rw [v1]
        simp only [Shape.new, Nat.mul_one]
        apply sumN_congr; intro i hi
        rw [Nat.mod_eq_of_lt hi, Nat.div_eq_of_lt hi]; grind
    · simp at hr
  · rename_i hs1
    split at hr
    · simp at hr
    rename_i o2 ho2
    split at hr
    · simp at hr
    rename_i hs2
    split at hr
    · rename_i hk
      simp only [Option.some.injEq] at hr
      subst hr
      have hs2 : T.levels.size = 2 := by omega
      have k2 := h.k 1 (by omega)
      have hk2 : T.levels[1]!.1 = 2 := by omega
      have g1 := Tower.lev_good h 1 (by omega)
      have b2 := binomial_canon h hb (t := 1) (by omega) ho2
      have ld1 : (T.lev (phi p) 1).d = T.degree 1 := Tower.lev_d 1
      have r2 := binomial_rel (T := T) g1 z0 (k := T.levels[1]!.1) (by omega) ho2
      rw [ld1, d1] at r2
      rw [d1] at b2
      generalize o2.getD (Array.replicate T.levels[0]!.1 0) = n2 at *
      have an : (T.lev (phi p) 1).at n2 =
          sumN T.levels[0]!.1 fun i => ((n2[i]!.toNat : Nat) : (T.lev (phi p) 1).S) * X ^ i := by
        simp only [Lev.at, v1, Nat.zero_add]
      rw [an] at r2
      let S1 := (T.lev (phi p) 1).S
      let A := Ext S1 T.levels[1]!.1 (relOf (T.lev (phi p) 1) T.levels[1]!.2)
      have ιpow : ∀ (x : S1) (n : Nat), (Ext.ι (x ^ n) : A) = (Ext.ι x : A) ^ n := by
        intro x n
        induction n with
        | zero => rw [Semiring.pow_zero, Semiring.pow_zero]; exact Ext.ι_one
        | succ n ih => rw [Semiring.pow_succ, Semiring.pow_succ, Ext.ι_mul, ih]
      have ιsum : ∀ (n : Nat) (a : Nat → UInt64), (Ext.ι (sumN n fun i => (((a i).toNat : Nat) : S1) * X ^ i) : A) =
          sumN n fun i => (((a i).toNat : Nat) : A) * (Ext.ι X : A) ^ i := by
        intro n a
        induction n with
        | zero => exact Ext.ι_zero
        | succ n ih => simp only [sumN]; rw [Ext.ι_add, ih, Ext.ι_mul, ιpow, ι_nat]
      refine ⟨Shape.new_ok _ _ p c1 _ hk lo hi c1lt b2.1 b2.2, rfl, by rw [hs2]; exact hk2.symm, ?_, ?_, ?_⟩
      · intro t ht
        have : t = 0 ∨ t = 1 ∨ t = 2 := by simp only [Shape.new] at ht; omega
        rcases this with rfl | rfl | rfl
        · rfl
        · exact d1
        · show T.levels[1]!.1 * T.degree 1 = T.levels[0]!.1 * T.levels[1]!.1
          rw [d1, Nat.mul_comm]
      · rw [hs2]
        have : ((p.toNat : Nat) : A) = 0 := by rw [← ι_nat, hp1]; exact Ext.ι_zero
        exact this
      · rw [hs2]
        have hX' : (Ext.ι X : A) ^ T.levels[0]!.1 = ((c1.toNat : Nat) : A) := by rw [← ιpow, hX, ι_nat]
        have hY' : (Ext.X : A) ^ 2 = sumN T.levels[0]!.1 fun i => ((n2[i]!.toNat : Nat) : A) * (Ext.ι X : A) ^ i := by
          rw [← ιsum]
          have := r2
          rw [show (Ext.X : A) ^ 2 = (Ext.X : A) ^ T.levels[1]!.1 by rw [hk2]]
          exact this
        refine ⟨(Ext.ι X : A), (Ext.X : A), hX', fun _ => hY', fun f => ?_⟩
        have v2 : ((T.lev (phi p) 2).val f : A) = sumN 2 fun i =>
            (sumN T.levels[0]!.1 fun c => (((f (i * T.levels[0]!.1 + c)).toNat : Nat) : A) * (Ext.ι X : A) ^ c) *
              (Ext.X : A) ^ i := by
          refine (Ext.eq_poly (R := S1) _).trans ((sumN_n hk2 _).trans ?_)
          apply sumN_congr; intro i hi
          have hi' : i < T.levels[1]!.1 := by omega
          congr 1
          rw [← ιsum _ fun c => f (i * T.levels[0]!.1 + c)]
          congr 1
          simp only [Ext.at', hi', dite_true]
          show (T.lev (phi p) 1).val (fun c => f (i * (T.lev (phi p) 1).d + c)) = _
          rw [v1, ld1, d1]
        refine Eq.trans v2 ?_
        show _ = sumN (T.levels[0]!.1 * T.levels[1]!.1) fun c => (((f c).toNat : Nat) : A) *
          ((Ext.ι X : A) ^ (c % T.levels[0]!.1) * (Ext.X : A) ^ (c / T.levels[0]!.1))
        rw [sumN_n (show T.levels[0]!.1 * T.levels[1]!.1 = T.levels[0]!.1 * 2 by rw [hk2]), sum_split _ (by omega)]
        refine (two_terms (fun i => sumN T.levels[0]!.1 fun c =>
          (((f (i * T.levels[0]!.1 + c)).toNat : Nat) : A) * (Ext.ι X : A) ^ c) (Ext.X : A)).trans ?_
        simp only [Nat.zero_mul, Nat.zero_add, Nat.one_mul]
    · simp at hr

end

/-! ### Transport of values along the link -/

structure IsHom {A B : Type} [CommRing A] [CommRing B] (ψ : A → B) : Prop where
  zero : ψ 0 = 0
  one : ψ 1 = 1
  add : ∀ a b, ψ (a + b) = ψ a + ψ b
  sub : ∀ a b, ψ (a - b) = ψ a - ψ b
  mul : ∀ a b, ψ (a * b) = ψ a * ψ b

section hom
variable {A B : Type} [CommRing A] [CommRing B] {ψ : A → B}

theorem IsHom.sumN (h : IsHom ψ) (n : Nat) (f : Nat → A) : ψ (sumN n f) = WordField.sumN n fun i => ψ (f i) := by
  induction n with
  | zero => exact h.zero
  | succ n ih => simp only [WordField.sumN]; rw [h.add, ih]

theorem IsHom.prodN (h : IsHom ψ) (n : Nat) (f : Nat → A) : ψ (prodN n f) = WordField.prodN n fun i => ψ (f i) := by
  induction n with
  | zero => exact h.one
  | succ n ih => simp only [WordField.prodN]; rw [h.mul, ih]

theorem IsHom.foldVal (h : IsHom ψ) (tw : Nat → A) (k off : Nat) (α : A) (v : Nat → A) :
    ψ (foldVal tw k off α v) = WordField.foldVal (fun i => ψ (tw i)) k off (ψ α) fun j => ψ (v j) := by
  induction k generalizing off α v with
  | zero => rfl
  | succ k ih => simp only [WordField.foldVal]; rw [ih]; simp only [h.add, h.sub, h.mul]
end hom

section
variable {p : UInt64} [NeZero p.toNat] {T : Tower UInt64} {s : Shape}

/-- The top ring of the tower as a model of the shape, with equal values of all operands. -/
theorem link_model (L : Link p T s T.levels.size) (h : T.Ok (phi p)) (hb : T.base = smallP p) :
    ∃ (M : Model s) (ψ : M.S → (T.lev (phi p) T.levels.size).S), IsHom ψ ∧ (∀ x y, ψ x = ψ y → x = y) ∧ M.Faithful ∧
      ∀ t, t ≤ s.K2 → ∀ a i, ψ (M.ev (s.deg t) a i) = T.ev (phi p) t a i := by
  obtain ⟨X, Y, hX, hY, hv⟩ := L.XY
  let M : Model s := { S := (T.lev (phi p) T.levels.size).S, X := X, Y := Y, hp := by rw [L.md]; exact L.hp,
                       hX := hX, hY := hY }
  have val : ∀ f : Nat → UInt64, (T.lev (phi p) T.levels.size).val f = M.evF (s.K1 * s.K2) fun c => (f c).toNat := hv
  refine ⟨M, id, ⟨rfl, rfl, fun _ _ => rfl, fun _ _ => rfl, fun _ _ => rfl⟩, fun _ _ e => e, ?_, ?_⟩
  · intro f g e c hc
    have hp0 : 0 < p.toNat := Nat.pos_of_ne_zero (NeZero.ne _)
    have hpl := p.toNat_lt
    have red : ∀ f : Nat → Nat, ∀ c, (UInt64.ofNat (f c % p.toNat)).toNat = f c % s.md.p.toNat := fun f c => by
      have := Nat.mod_lt (f c) hp0
      rw [UInt64.toNat_ofNat', Nat.mod_eq_of_lt (by omega), L.md]
    have e' : (T.lev (phi p) T.levels.size).val (fun c => UInt64.ofNat (f c % p.toNat)) =
        (T.lev (phi p) T.levels.size).val (fun c => UInt64.ofNat (g c % p.toNat)) := by
      rw [val, val]; simp only [red]; rw [M.evF_mod, M.evF_mod]; exact e
    have vd : ∀ f : Nat → Nat, ∀ c, T.base.valid (UInt64.ofNat (f c % p.toNat)) = true := fun f c => by
      rw [hb]; simp only [smallP, decide_eq_true_eq, UInt64.lt_iff_toNat_lt, red, L.md]; exact Nat.mod_lt _ hp0
    have := (Tower.lev_good h _ (Nat.le_refl _)).inj _ _ (fun c _ => ⟨vd f c, vd g c⟩) e' c (by
      rw [Tower.lev_d, L.deg _ (by rw [L.lvls]; exact Nat.le_refl _), L.lvls]
      rcases L.sok.dims.2 with h2 | h2
      · rw [h2] at hc ⊢; simpa [Shape.deg] using hc
      · rw [h2] at hc ⊢; simpa [Shape.deg, h2] using hc)
    rw [← red f c, ← red g c, this]
  · intro t ht a i
    show M.ev (s.deg t) a i = _
    unfold Tower.ev Model.ev
    rw [val, L.deg t ht]
    rw [M.evF_extend (Shape.deg_le L.sok ht).1 _ fun c h1 _ => by
      simp only [pad, show ¬ c < s.deg t by omega, ite_false]; rw [hb]; rfl]
    exact M.evF_congr fun c hc => by simp only [pad, hc, ite_true]

omit [NeZero p.toNat] in
theorem valid_iff (hb : T.base = smallP p) (v : UInt64) : T.base.valid v = true ↔ v.toNat < p.toNat := by
  rw [hb]; simp [smallP, UInt64.lt_iff_toNat_lt]

theorem vec_iff (L : Link p T s T.levels.size) (hb : T.base = smallP p) (t : Nat) (a : Array UInt64) (n : Nat) :
    s.Vec t a n ↔ VecE T t a n := by
  constructor
  · rintro ⟨h1, h2, h3, h4⟩
    exact ⟨by rw [L.lvls]; exact h1, h2, by rw [L.deg t h1]; exact h3,
      fun c hc => (valid_iff hb _).2 (by rw [← L.md]; exact h4 c hc)⟩
  · rintro ⟨h1, h2, h3, h4⟩
    rw [L.lvls] at h1
    exact ⟨h1, h2, by rw [← L.deg t h1]; exact h3,
      fun c hc => by rw [L.md]; exact (valid_iff hb _).1 (h4 c hc)⟩

theorem vec_lvl (h : T.Ok (phi p)) {t t' n : Nat} {a : Array UInt64} (v : VecE T t a n) (v' : VecE T t' a n) :
    t' = t := degree_inj h v'.lvl v.lvl (Nat.eq_of_mul_eq_mul_left v.pos (v'.size.symm.trans v.size))

/-- Results with the same canonical rows are equal arrays. -/
theorem rows_eq (h : T.Ok (phi p)) {t m : Nat} (ht : t ≤ T.levels.size) {z z' : Array UInt64}
    (hz : z.size = T.degree t * m) (hz' : z'.size = T.degree t * m)
    (hr : ∀ r, r < m → CanonE T.base (T.degree t) z (r * T.degree t) ∧ CanonE T.base (T.degree t) z' (r * T.degree t) ∧
      T.ev (phi p) t z (r * T.degree t) = T.ev (phi p) t z' (r * T.degree t)) : z = z' := by
  have dpos := degree_pos h ht
  apply Array.ext (by omega)
  intro i h1 h2
  have hi : i / T.degree t < m := Nat.div_lt_of_lt_mul (by omega)
  obtain ⟨a, b, c⟩ := hr _ hi
  have := ev_inj h ht a b c (i % T.degree t) (Nat.mod_lt _ dpos)
  rwa [Nat.mul_comm, Nat.div_add_mod, getElem!_pos z i h1, getElem!_pos z' i h2] at this

theorem canon_iff (L : Link p T s T.levels.size) (hb : T.base = smallP p) {d : Nat} {a : Array UInt64} {i : Nat} :
    s.Canon d a i ↔ CanonE T.base d a i := by
  unfold Shape.Canon CanonE
  simp only [valid_iff hb, L.md]

/-- **The generic path of PR #5 returns what #1195 returns** for add, sub and mul: every modulus
`2 <= p < 2^64`, every tower, all inputs.  (#1195: base `small1195`, `mul_into` without the shortcut.) -/
theorem apply_eq_1195 (h2 : 2 ≤ p.toNat) (h : T.Ok (phi p)) (hb : T.base = smallP p) (op : Shape.Op)
    (a b : Array UInt64) :
    T.apply true op a b = Tower.apply { T with base := small1195 p } false op a b := by
  have vEq : (small1195 p).valid = T.base.valid := by rw [hb]; rfl
  have h' : Tower.Ok { T with base := small1195 p } (phi p) :=
    ⟨small1195_ok p h2, h.k, fun t ht l hl => by
      obtain ⟨a, b, c⟩ := h.terms t ht l hl
      have dg : Tower.degree { T with base := small1195 p } t = T.degree t := by
        clear a b c hl ht; induction t with
        | zero => rfl
        | succ t ih => simp only [Tower.degree, ih]
      exact ⟨a, by rw [dg]; exact b, fun c' hc => by rw [dg] at hc; show (small1195 p).valid _ = true; rw [vEq]; exact c c' hc⟩⟩
  have dg : ∀ t, Tower.degree { T with base := small1195 p } t = T.degree t := fun t => by
    induction t with
    | zero => rfl
    | succ t ih => simp only [Tower.degree, ih]
  have lv : ∀ t, Tower.lev { T with base := small1195 p } (phi p) t = T.lev (phi p) t := fun t => by
    induction t with
    | zero => rfl
    | succ t ih =>
      let F := fun L : Lev UInt64 =>
        ({ S := Ext L.S T.levels[t]!.1 (relOf L T.levels[t]!.2)
           d := T.levels[t]!.1 * L.d
           val := fun f => ⟨fun i => L.val fun c => f (i.val * L.d + c)⟩ } : Lev UInt64)
      exact congrArg F ih
  have vec : ∀ t a n, VecE { T with base := small1195 p } t a n ↔ VecE T t a n := fun t a n =>
    ⟨fun ⟨x, y, z, w⟩ => ⟨x, y, by rw [← dg]; exact z, fun c hc => by rw [← vEq]; exact w c hc⟩,
     fun ⟨x, y, z, w⟩ => ⟨x, y, by rw [dg]; exact z, fun c hc => by
      show (small1195 p).valid _ = true; rw [vEq]; exact w c hc⟩⟩
  rcases Generic.apply_spec h true op a b with ⟨ta, tb, z, va, vb, e, vz, zv⟩ | ⟨e, hno⟩
  · rcases Generic.apply_spec h' false op a b with ⟨ta', tb', z', va', vb', e', vz', zv'⟩ | ⟨-, hno⟩
    rotate_left
    · exact absurd ⟨ta, tb, (vec _ _ _).2 va, (vec _ _ _).2 vb⟩ hno
    have h1 := vec_lvl h va ((vec _ _ _).1 va')
    have h2 := vec_lvl h vb ((vec _ _ _).1 vb')
    subst h1 h2
    have vz' := (vec _ _ _).1 vz'
    rw [e, e']
    congr 1
    -- both values, in the ring of `T`
    have key : ∀ t (a : Array UInt64), HEq (Tower.ev { T with base := small1195 p } (phi p) t a) (T.ev (phi p) t a) := by
      intro t a
      unfold Tower.ev
      simp only [dg]
      have : (small1195 p).zero = T.base.zero := by rw [hb]; rfl
      have pd : pad (small1195 p) (T.degree t) = pad T.base (T.degree t) := by
        funext f c; simp only [pad, this]
      show HEq ((Tower.lev { T with base := small1195 p } (phi p) T.levels.size).val (pad (small1195 p) _ _)) _
      rw [pd, lv]
    apply rows_eq h (m := 1) vz.lvl (by have := vz.size; omega) (by have := vz'.size; omega)
    intro r hr
    rw [show r = 0 by omega, Nat.zero_mul]
    refine ⟨by have := vz.canon (i := 0) (by omega); simpa using this,
      by have := vz'.canon (i := 0) (by omega); simpa using this, ?_⟩
    rw [zv]
    have k1 := key ta' a
    have k2 := key tb' b
    have k3 := key (max ta' tb') z'
    revert zv' k1 k2 k3
    generalize Tower.ev { T with base := small1195 p } (phi p) ta' a = x1
    generalize Tower.ev { T with base := small1195 p } (phi p) tb' b = x2
    generalize Tower.ev { T with base := small1195 p } (phi p) (max ta' tb') z' = x3
    revert x1 x2 x3
    show ∀ (x1 x2 x3 : (Tower.lev { T with base := small1195 p } (phi p) T.levels.size).S),
      x3 = Shape.opVal op x1 x2 → HEq x1 _ → HEq x2 _ → HEq x3 _ → _
    rw [lv]
    intro x1 x2 x3 e k1 k2 k3
    rw [← eq_of_heq k1, ← eq_of_heq k2, ← eq_of_heq k3, e]
  · rcases Generic.apply_spec h' false op a b with ⟨ta', tb', z', va', vb', e', -, -⟩ | ⟨e', -⟩
    · exact absurd ⟨ta', tb', (vec _ _ _).1 va', (vec _ _ _).1 vb'⟩ hno
    · rw [e, e']

/-- The hypotheses of the refinement theorems: `T` was built by `Tower::new` over `SmallP` (see
`define_small_ok`), and `recognize` accepted it. -/
structure Setup (p : UInt64) [NeZero p.toNat] (T : Tower UInt64) (s : Shape) : Prop where
  ok : T.Ok (phi p)
  base : T.base = smallP p
  recog : recognize p T = some s

theorem Setup.link (S : Setup p T s) : Link p T s T.levels.size := recognize_link S.ok S.base S.recog

/-- **Add, sub, mul: the speedup returns what the generic path returns, for all inputs.** -/
theorem apply_refines (S : Setup p T s) (op : Shape.Op) (a b : Array UInt64) :
    s.apply op a b = T.apply true op a b := by
  have L := S.link
  obtain ⟨M, ψ, hψ, -, -, hev⟩ := link_model L S.ok S.base
  rcases Shape.apply_spec L.sok op a b with ⟨ta, tb, z, va, vb, e, zs, zc, zv⟩ | ⟨e, hno⟩
  · have va := (vec_iff L S.base _ _ _).1 va
    have vb := (vec_iff L S.base _ _ _).1 vb
    rcases Generic.apply_spec S.ok true op a b with ⟨ta', tb', z', va', vb', e', vz', zv'⟩ | ⟨-, hno⟩
    rotate_left
    · exact absurd ⟨ta, tb, va, vb⟩ hno
    have h1 := vec_lvl S.ok va va'
    have h2 := vec_lvl S.ok vb vb'
    subst h1 h2
    have lt := vz'.lvl
    have lt' : max ta' tb' ≤ s.K2 := by rw [← L.lvls]; exact lt
    have l1 : ta' ≤ s.K2 := by omega
    have l2 : tb' ≤ s.K2 := by omega
    rw [e, e']
    congr 1
    have zv := congrArg ψ (zv M)
    rw [← L.deg _ lt'] at zs zc
    apply rows_eq S.ok (m := 1) lt (by omega) (by have := vz'.size; omega)
    intro r hr
    rw [show r = 0 by omega, Nat.zero_mul]
    refine ⟨(canon_iff L S.base).1 zc, by have := vz'.canon (i := 0) (by omega); simpa using this, ?_⟩
    rw [zv', ← hev _ lt', zv, ← hev _ l1, ← hev _ l2]
    cases op <;> simp only [Shape.opVal, hψ.add, hψ.sub, hψ.mul]
  · rcases Generic.apply_spec S.ok true op a b with ⟨ta', tb', z', va', vb', e', -, -⟩ | ⟨e', -⟩
    · exact absurd ⟨ta', tb', (vec_iff L S.base _ _ _).2 va', (vec_iff L S.base _ _ _).2 vb'⟩ hno
    · rw [e, e']

/-- **`dot`.**  `n <= 2^33` bounds the lazy sums; an operand of a script has at most 250000 words. -/
theorem dot_refines (S : Setup p T s) (a b : Array UInt64) (n m : Nat) (hn : n ≤ 2 ^ 33) :
    s.dot a b n m = T.dot a b n m := by
  have L := S.link
  obtain ⟨M, ψ, hψ, -, -, hev⟩ := link_model L S.ok S.base
  rcases Shape.dot_spec L.sok a b n m hn with ⟨ta, tb, z, va, vb, e, zs, zr⟩ | ⟨e, hno⟩
  · have va := (vec_iff L S.base _ _ _).1 va
    have vb := (vec_iff L S.base _ _ _).1 vb
    rcases Generic.dot_spec S.ok a b n m with ⟨ta', tb', z', va', vb', e', zs', zr'⟩ | ⟨-, hno⟩
    rotate_left
    · exact absurd ⟨ta, tb, va, vb⟩ hno
    have h1 := vec_lvl S.ok va va'
    have h2 := vec_lvl S.ok vb vb'
    subst h1 h2
    have l1 := va.lvl
    have l2 := vb.lvl
    have lt : max ta' tb' ≤ T.levels.size := by omega
    have lt' : max ta' tb' ≤ s.K2 := by rw [← L.lvls]; exact lt
    rw [L.lvls] at l1 l2
    rw [e, e']
    congr 1
    rw [← L.deg _ lt'] at zs zr
    refine rows_eq S.ok lt zs zs' fun r hr => ?_
    obtain ⟨c1, c2⟩ := zr r hr
    obtain ⟨c1', c2'⟩ := zr' r hr
    refine ⟨(canon_iff L S.base).1 c1, c1', ?_⟩
    have c2 := congrArg ψ (c2 M)
    rw [L.deg _ lt', hev _ lt', ← L.deg _ lt'] at c2
    rw [c2, c2', Shape.dotVal, hψ.sumN, dotValE]
    apply sumN_congr; intro i _
    rw [hψ.mul, hev _ l1, hev _ l2, L.deg _ l1, L.deg _ l2]
  · rcases Generic.dot_spec S.ok a b n m with ⟨ta', tb', z', va', vb', e', -⟩ | ⟨e', -⟩
    · exact absurd ⟨ta', tb', (vec_iff L S.base _ _ _).2 va', (vec_iff L S.base _ _ _).2 vb'⟩ hno
    · rw [e, e']

/-- **`bit_product`.** -/
theorem bit_product_refines (S : Setup p T s) (init bases : Array UInt64) (q : UInt64) (lo n m : Nat) :
    s.bit_product init bases q lo n m = T.bit_product init bases q lo n m := by
  have L := S.link
  obtain ⟨M, ψ, hψ, -, -, hev⟩ := link_model L S.ok S.base
  rcases Shape.bit_product_spec L.sok init bases q lo n m with ⟨ta, tb, z, g1, g2, g3, va, vb, e, zs, zr⟩ | ⟨e, hno⟩
  · have va := (vec_iff L S.base _ _ _).1 va
    have vb := (vec_iff L S.base _ _ _).1 vb
    rcases Generic.bit_product_spec S.ok init bases q lo n m with
      ⟨ta', tb', z', -, -, -, va', vb', e', zs', zr'⟩ | ⟨-, hno⟩
    rotate_left
    · exact absurd ⟨g1, g2, g3, ta, tb, va, vb⟩ hno
    have h1 := vec_lvl S.ok va va'
    have h2 := vec_lvl S.ok vb vb'
    subst h1 h2
    have l1 := va.lvl
    have l2 := vb.lvl
    have lt : max ta' tb' ≤ T.levels.size := by omega
    have lt' : max ta' tb' ≤ s.K2 := by rw [← L.lvls]; exact lt
    rw [L.lvls] at l1 l2
    rw [e, e']
    congr 1
    rw [← L.deg _ lt'] at zs zr
    refine rows_eq S.ok lt zs zs' fun r hr => ?_
    obtain ⟨c1, c2⟩ := zr r hr
    obtain ⟨c1', c2'⟩ := zr' r hr
    refine ⟨(canon_iff L S.base).1 c1, c1', ?_⟩
    have c2 := congrArg ψ (c2 M)
    rw [L.deg _ lt', hev _ lt', ← L.deg _ lt'] at c2
    rw [c2, c2', Shape.bitVal, hψ.mul, hψ.prodN, bitValE, hev _ l1, L.deg _ l1]
    congr 1
    apply prodN_congr; intro i _
    split
    · rw [hev _ l2, L.deg _ l2]
    · exact hψ.one
  · rcases Generic.bit_product_spec S.ok init bases q lo n m with
      ⟨ta', tb', z', g1, g2, g3, va', vb', e', -⟩ | ⟨e', -⟩
    · exact absurd ⟨g1, g2, g3, ta', tb', (vec_iff L S.base _ _ _).2 va', (vec_iff L S.base _ _ _).2 vb'⟩ hno
    · rw [e, e']

/-- **`fold`.** -/
theorem fold_refines (S : Setup p T s) (values twiddles alpha expected : Array UInt64) (pos : Nat) :
    s.fold values twiddles alpha expected pos = T.fold values twiddles alpha expected pos := by
  have L := S.link
  obtain ⟨M, ψ, hψ, -, -, hev⟩ := link_model L S.ok S.base
  have conv : ∀ {t a n}, s.Vec t a n → VecE T t a n := fun v => (vec_iff L S.base _ _ _).1 v
  have conv' : ∀ {t a n}, VecE T t a n → s.Vec t a n := fun v => (vec_iff L S.base _ _ _).2 v
  rcases Shape.fold_spec L.sok values twiddles alpha expected pos with
    ⟨k, te, tt, ta, z, k0, hpos, vv, ve, hx, vt, va, e, zs, zc, zv⟩ | ⟨e, hno⟩
  · have args : FoldArgs T values twiddles alpha expected pos k te tt ta :=
      ⟨k0, hpos, conv vv, conv ve, by rw [L.deg _ vv.lvl]; exact hx, conv vt, conv va⟩
    rcases Generic.fold_spec S.ok values twiddles alpha expected pos with
      ⟨k', te', tt', ta', z', ⟨-, -, vv', ve', -, vt', va'⟩, e', vz', zv'⟩ | ⟨-, hno⟩
    rotate_left
    · exact absurd ⟨k, te, tt, ta, args⟩ hno
    have h1 := vec_lvl S.ok (conv ve) ve'
    subst h1
    have hk : k' = k := by
      have a := vv'.size; have b := (conv vv).size
      have := Nat.eq_of_mul_eq_mul_right (degree_pos S.ok vv'.lvl) (a.symm.trans b)
      exact (Nat.pow_right_inj (by omega)).1 this
    subst hk
    have h2 := vec_lvl S.ok (conv vt) vt'
    have h3 := vec_lvl S.ok (conv va) va'
    subst h2 h3
    have lt := vz'.lvl
    have lt' : max (max te' tt') ta' ≤ s.K2 := by rw [← L.lvls]; exact lt
    have l1 : te' ≤ s.K2 := by omega
    have l2 : tt' ≤ s.K2 := by omega
    have l3 : ta' ≤ s.K2 := by omega
    rw [e, e']
    congr 1
    have zv := congrArg ψ (zv M)
    rw [← L.deg _ lt'] at zs zc
    apply rows_eq S.ok (m := 1) lt (by omega) (by have := vz'.size; omega)
    intro r hr
    rw [show r = 0 by omega, Nat.zero_mul]
    refine ⟨(canon_iff L S.base).1 zc, by have := vz'.canon (i := 0) (by omega); simpa using this, ?_⟩
    rw [zv', ← hev _ lt', zv, hψ.foldVal]
    simp only [hev _ l1, hev _ l2, hev _ l3, L.deg _ l1, L.deg _ l2]
  · rcases Generic.fold_spec S.ok values twiddles alpha expected pos with
      ⟨k', te', tt', ta', z', ⟨k0, hpos, vv', ve', hx, vt', va'⟩, e', -⟩ | ⟨e', -⟩
    · refine absurd ⟨k', te', tt', ta', k0, hpos, conv' vv', conv' ve', ?_, conv' vt', conv' va'⟩ hno
      rw [← L.deg _ (conv' vv').lvl]; exact hx
    · rw [e, e']

/-- An identity `product * w = 1` in a faithful model holds in every model. -/
theorem prod_one (h : s.Ok) {t n : Nat} {v w : Array UInt64} (vv : s.Vec t v n) (vw : s.Vec t w 1) {M0 : Model s}
    (hM : M0.Faithful) (h1 : (prodN n fun i => M0.ev (s.deg t) v (i * s.deg t)) * M0.ev (s.deg t) w = 1) :
    ∀ M : Model s, (prodN n fun i => M.ev (s.deg t) v (i * s.deg t)) * M.ev (s.deg t) w = 1 := by
  have ht := vv.lvl
  have d6 := Shape.deg_le6 h ht
  have dpos := (Shape.deg_le h ht).2
  let u : Array UInt64 := #[1, 0, 0, 0, 0, 0]
  have cu : s.Canon (s.deg t) u := fun c hc => by
    have := h.md.lo
    have : c = 0 ∨ c = 1 ∨ c = 2 ∨ c = 3 ∨ c = 4 ∨ c = 5 := by omega
    rcases this with rfl | rfl | rfl | rfl | rfl | rfl <;> simp [u] <;> omega
  have eu : ∀ M : Model s, M.ev (s.deg t) u = 1 := fun M => by
    unfold Model.ev
    rw [M.evF_extend (d := 1) dpos _ fun c a b => by
      have : c = 1 ∨ c = 2 ∨ c = 3 ∨ c = 4 ∨ c = 5 := by omega
      rcases this with rfl | rfl | rfl | rfl | rfl <;> rfl]
    simp only [Model.evF, sumN, Model.mon, u]
    simp [Semiring.natCast_one]; grind
  have step : ∀ (x y : Array UInt64) (j : Nat), x.size = 6 → j + s.deg t ≤ y.size → s.Canon (s.deg t) x →
      s.Canon (s.deg t) y j → ∃ z : Array UInt64, z.size = 6 ∧ s.Canon (s.deg t) z ∧
        ∀ M : Model s, M.ev (s.deg t) z = M.ev (s.deg t) x * M.ev (s.deg t) y j := by
    intro x y j hx hy cx cy
    obtain ⟨z, -, b, c, e⟩ := Shape.mul_slices h ht ht (o := Shape.zeros) (i := 0) (by omega) hy
      (by rw [Shape.zeros_size, Nat.max_self]; exact d6) cx cy
    rw [Nat.max_self] at c e
    exact ⟨z, b, c, e⟩
  have pre : ∀ k, k ≤ n → ∃ z : Array UInt64, z.size = 6 ∧ s.Canon (s.deg t) z ∧
      ∀ M : Model s, M.ev (s.deg t) z = prodN k fun i => M.ev (s.deg t) v (i * s.deg t) := by
    intro k hk
    induction k with
    | zero => exact ⟨u, rfl, cu, eu⟩
    | succ k ih =>
      obtain ⟨z, a, b, c⟩ := ih (by omega)
      obtain ⟨z', a', b', c'⟩ := step z v _ a (vv.row (show k < n by omega)) b (vv.canon (by omega))
      exact ⟨z', a', b', fun M => by rw [c', c]; rfl⟩
  obtain ⟨z, a, b, c⟩ := pre n (Nat.le_refl _)
  have ws := vw.size
  obtain ⟨z', a', b', c'⟩ := step z w 0 a (by omega) b (by have := vw.canon (i := 0) (by omega); simpa using this)
  intro M
  rw [← c, ← c', ← eu M]
  apply M.ev_congr
  apply hM.ext h ht b' cu
  rw [c', c, h1, eu]

/-- **`batch_inv`.** -/
theorem batch_inv_refines (S : Setup p T s) (v w : Array UInt64) (n : Nat) :
    s.batch_inv v w n = T.batch_inv v w n := by
  have L := S.link
  obtain ⟨M, ψ, hψ, inj, hM, hev⟩ := link_model L S.ok S.base
  have tr : ∀ {t}, t ≤ s.K2 → ψ ((prodN n fun i => M.ev (s.deg t) v (i * s.deg t)) * M.ev (s.deg t) w) =
      (prodN n fun i => T.ev (phi p) t v (i * T.degree t)) * T.ev (phi p) t w := fun {t} ht => by
    rw [hψ.mul, hψ.prodN]; simp only [hev _ ht, L.deg _ ht]
  rcases Shape.batch_inv_spec L.sok v w n with ⟨t, z, vv, vw, e, zs, hone, zr⟩ | ⟨e, hno⟩
  · have ht := vv.lvl
    have vv1 := (vec_iff L S.base _ _ _).1 vv
    have vw1 := (vec_iff L S.base _ _ _).1 vw
    have hone' := congrArg ψ (hone M)
    rw [tr ht, hψ.one] at hone'
    rcases Generic.batch_inv_spec S.ok v w n with ⟨t', z', vv', vw', e', zs', -, zr'⟩ | ⟨-, hno⟩
    rotate_left
    · exact absurd ⟨t, vv1, vw1, hone'⟩ hno
    have h1 := vec_lvl S.ok vv1 vv'
    subst h1
    rw [e, e']
    congr 1
    rw [← L.deg _ ht] at zs zr
    refine rows_eq S.ok vv'.lvl zs zs' fun r hr => ?_
    obtain ⟨c1, c2⟩ := zr r hr
    obtain ⟨c1', c2'⟩ := zr' r hr
    refine ⟨(canon_iff L S.base).1 c1, c1', ?_⟩
    have c2 := congrArg ψ (c2 M)
    rw [hψ.mul, hψ.one, L.deg _ ht, hev _ ht, hev _ ht, ← L.deg _ ht] at c2
    -- inverses are unique
    generalize T.ev (phi p) t' z (r * T.degree t') = x at *
    generalize T.ev (phi p) t' z' (r * T.degree t') = y at *
    generalize T.ev (phi p) t' v (r * T.degree t') = q at *
    have : x * (y * q) = y * (x * q) := by grind
    rw [c2, c2'] at this; grind
  · rcases Generic.batch_inv_spec S.ok v w n with ⟨t', z', vv', vw', e', -, hone, -⟩ | ⟨e', -⟩
    · have a := (vec_iff L S.base _ _ _).2 vv'
      have b := (vec_iff L S.base _ _ _).2 vw'
      refine absurd ⟨t', a, b, prod_one L.sok a b hM ?_⟩ hno
      apply inj; rw [tr a.lvl, hone, hψ.one]
    · rw [e, e']

end
end WordField
