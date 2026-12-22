import WordField.Generic.Ext
import WordField.Generic.Base
import WordField.Loops
/-! `mul_into` is multiplication in the iterated quotient ring, for any number of levels. -/
namespace WordField.Generic
open Lean.Grind
attribute [local instance] Semiring.natCast

section sums
variable {S : Type} [CommRing S]

/-- Changing one term changes the sum by the difference. -/
theorem sumN_update {n m : Nat} (hm : m < n) {f g : Nat → S} {a : S} (h1 : g m = f m + a)
    (h2 : ∀ i, i < n → i ≠ m → g i = f i) : sumN n g = sumN n f + a := by
  induction n with
  | zero => omega
  | succ n ih =>
    simp only [sumN]
    by_cases h : m = n
    · subst h
      rw [h1, sumN_congr fun i hi => h2 i (by omega) (by omega)]; grind
    · rw [ih (by omega) fun i hi hne => h2 i (by omega) hne, h2 n (by omega) (by omega)]; grind

theorem mul_sumN (n : Nat) (f : Nat → S) (a : S) : sumN n (fun i => a * f i) = a * sumN n f := by
  rw [sumN_congr (g := fun i => f i * a) fun i _ => CommSemiring.mul_comm _ _, sumN_mul,
    CommSemiring.mul_comm]

theorem sumN_comm (n m : Nat) (f : Nat → Nat → S) :
    sumN n (fun i => sumN m fun j => f i j) = sumN m fun j => sumN n fun i => f i j := by
  induction n with
  | zero => simp only [sumN]; exact (sumN_zero m).symm
  | succ n ih => simp only [sumN, ih, ← sumN_add]

theorem sumN_single {n m : Nat} (hm : m < n) (a : S) : (sumN n fun i => if m = i then a else 0) = a := by
  rw [sumN_update (f := fun _ => 0) (a := a) hm (by simp; grind) fun i _ h => by simp [Ne.symm h], sumN_zero]
  grind
end sums

/-- One level of the tower: its ring, its degree over the base, and the value of `d` coefficients. -/
structure Lev (E : Type) where
  S : Type
  [ring : CommRing S]
  d : Nat
  val : (Nat → E) → S

attribute [instance] Lev.ring

variable {E : Type} [Inhabited E] {R : Type} [CommRing R]

/-- The relation `X^k = sum c X^i` over the terms, as a coefficient vector. -/
def relOf (L : Lev E) (terms : Array (Nat × Array E)) (j : Nat) : L.S :=
  sumN terms.size fun l => if terms[l]!.1 = j then L.val (fun c => terms[l]!.2[c]!) else 0

/-- **The iterated quotient.**  Level 0 is `R`; level `t + 1` is `S_t[X]/(X^k - sum c X^i)`.
The coefficient `i * d + c` of an element belongs to `X^i` and coefficient `c` one level below. -/
def Tower.lev (T : Tower E) (φ : E → R) : Nat → Lev E
  | 0 => { S := R, d := 1, val := fun f => φ (f 0) }
  | t + 1 =>
    let L := T.lev φ t
    { S := Ext L.S T.levels[t]!.1 (relOf L T.levels[t]!.2)
      d := T.levels[t]!.1 * L.d
      val := fun f => ⟨fun i => L.val fun c => f (i.val * L.d + c)⟩ }

/-- What `Tower::new` guarantees (F:329-350): `k >= 2`, terms `(i, c)` with `i < k` and `c` a
canonical element of the level below. -/
structure Tower.Ok (T : Tower E) (φ : E → R) : Prop where
  base : T.base.Ok φ
  k : ∀ t, t < T.levels.size → 2 ≤ T.levels[t]!.1
  terms : ∀ t, t < T.levels.size → ∀ l, l < T.levels[t]!.2.size →
    T.levels[t]!.2[l]!.1 < T.levels[t]!.1 ∧ T.levels[t]!.2[l]!.2.size = T.degree t ∧
    ∀ c, c < T.degree t → T.base.valid T.levels[t]!.2[l]!.2[c]! = true

/-- The properties of a level that the algorithms rely on. -/
structure Lev.Good (L : Lev E) (B : Base E) : Prop where
  pos : 0 < L.d
  congr : ∀ f g, (∀ c, c < L.d → f c = g c) → L.val f = L.val g
  add : ∀ f g h, (∀ c, c < L.d → B.valid (f c) = true ∧ B.valid (g c) = true ∧ h c = B.add (f c) (g c)) →
    L.val h = L.val f + L.val g
  sub : ∀ f g h, (∀ c, c < L.d → B.valid (f c) = true ∧ B.valid (g c) = true ∧ h c = B.sub (f c) (g c)) →
    L.val h = L.val f - L.val g
  zero : ∀ f, (∀ c, c < L.d → f c = B.zero) → L.val f = 0
  inj : ∀ f g, (∀ c, c < L.d → B.valid (f c) = true ∧ B.valid (g c) = true) → L.val f = L.val g →
    ∀ c, c < L.d → f c = g c

variable {T : Tower E} {φ : E → R}

theorem Tower.lev_d (t : Nat) : (T.lev φ t).d = T.degree t := by
  induction t with
  | zero => rfl
  | succ t ih => simp only [Tower.lev, Tower.degree, ih]

theorem Tower.lev_good (h : T.Ok φ) (t : Nat) (ht : t ≤ T.levels.size) : (T.lev φ t).Good T.base := by
  induction t with
  | zero =>
    refine ⟨Nat.one_pos, ?_, ?_, ?_, ?_, ?_⟩
    · intro f g e; simp only [lev] at e ⊢; rw [e 0 Nat.one_pos]
    · intro f g k e; simp only [lev] at e ⊢
      obtain ⟨a, b, c⟩ := e 0 Nat.one_pos; rw [c]; exact (h.base.add _ _ a b).2
    · intro f g k e; simp only [lev] at e ⊢
      obtain ⟨a, b, c⟩ := e 0 Nat.one_pos; rw [c]; exact (h.base.sub _ _ a b).2
    · intro f e; simp only [lev] at e ⊢; rw [e 0 Nat.one_pos]; exact h.base.zero.2
    · intro f g e v c hc; simp only [lev] at e v hc
      have : c = 0 := by omega
      subst this; exact h.base.inj _ _ (e 0 Nat.one_pos).1 (e 0 Nat.one_pos).2 v
  | succ t ih =>
    have ih := ih (by omega)
    have hk := h.k t (by omega)
    simp only [lev]
    generalize T.lev φ t = L at *
    generalize T.levels[t]! = kt at *
    have idxlt : ∀ (i : Fin kt.1) c, c < L.d → i.val * L.d + c < kt.1 * L.d := fun i c hc => by
      have := Nat.mul_le_mul_right L.d (show i.val + 1 ≤ kt.1 from i.isLt)
      rw [Nat.add_mul] at this; omega
    refine ⟨Nat.mul_pos (by omega) ih.pos, ?_, ?_, ?_, ?_, ?_⟩
    · intro f g e; apply Ext.ext; intro i
      exact ih.congr _ _ fun c hc => e _ (idxlt i c hc)
    · intro f g k e; apply Ext.ext; intro i
      exact ih.add _ _ _ fun c hc => e _ (idxlt i c hc)
    · intro f g k e; apply Ext.ext; intro i
      exact ih.sub _ _ _ fun c hc => e _ (idxlt i c hc)
    · intro f e; rw [Ext.zero_eq]; apply Ext.ext; intro i
      exact ih.zero _ fun c hc => e _ (idxlt i c hc)
    · intro f g e v c hc
      have hd := Nat.div_add_mod c L.d
      have hl : c / L.d < kt.1 := Nat.div_lt_of_lt_mul (by rw [Nat.mul_comm]; exact hc)
      have v' := congrArg (fun z => z.co ⟨c / L.d, hl⟩) v
      have := ih.inj _ _ (fun c' hc' => e _ (idxlt ⟨c / L.d, hl⟩ c' hc')) v' (c % L.d) (Nat.mod_lt _ ih.pos)
      simp only at this
      rwa [Nat.mul_comm, hd] at this

/-- All words of an array are canonical. -/
def AllValid (B : Base E) (a : Array E) : Prop := ∀ c, c < a.size → B.valid a[c]! = true

/-- Value of the block that starts at `off`. -/
def Lev.at (L : Lev E) (a : Array E) (off : Nat := 0) : L.S := L.val fun c => a[off + c]!

omit [CommRing R] in
theorem Lev.Good.at_congr {L : Lev E} {B : Base E} (h : L.Good B) {a b : Array E} {i j : Nat}
    (e : ∀ c, c < L.d → a[i + c]! = b[j + c]!) : L.at a i = L.at b j := h.congr _ _ e

theorem all_extract {B : Base E} {a : Array E} (h : AllValid B a) {i n : Nat} (hi : i + n ≤ a.size) :
    AllValid B (a.extract i (i + n)) := fun c hc => by
  rw [size_ext hi] at hc; rw [ext_get hi hc]; exact h _ (by omega)

theorem at_extract {L : Lev E} {B : Base E} (h : L.Good B) {a : Array E} {i : Nat} (hi : i + L.d ≤ a.size) :
    L.at (a.extract i (i + L.d)) = L.at a i :=
  h.at_congr fun c hc => by rw [Nat.zero_add, ext_get hi hc]

/-- `zipAt add` on a block adds the values. -/
theorem zipAt_ok {L : Lev E} {B : Base E} (g : L.Good B)
    (hadd : ∀ a b, B.valid a = true → B.valid b = true → B.valid (B.add a b) = true)
    {r b : Array E} {off : Nat} (h1 : off + L.d ≤ r.size) (h2 : b.size = L.d) (vr : AllValid B r)
    (vb : AllValid B b) :
    ∃ z, Tower.zipAt B.add r off L.d b = .ok z ∧ z.size = r.size ∧ AllValid B z ∧
      L.at z off = L.at r off + L.at b ∧ ∀ j, j < off ∨ off + L.d ≤ j → z[j]! = r[j]! := by
  obtain ⟨z, a, e, c, d⟩ := loop_put L.d off r (fun c => B.add r[off + c]! b[c]!)
    (fun c a => do put a (off + c) (B.add (← idx a (off + c)) (← idx b c))) h1
    (fun c st hc hs hold => by
      rw [idx_ok (by omega), idx_ok (by omega), hold _ (by omega)]; rfl)
  refine ⟨z, a, e, fun j hj => ?_, ?_, d⟩
  · by_cases hin : off ≤ j ∧ j < off + L.d
    · have := c (j - off) (by omega)
      rw [show off + (j - off) = j by omega] at this
      rw [this]; exact hadd _ _ (vr _ (by omega)) (vb _ (by omega))
    · rw [d j (by omega)]; exact vr _ (by omega)
  · apply g.add; intro c' hc'
    exact ⟨vr _ (by omega), by rw [Nat.zero_add]; exact vb _ (by omega), by rw [c c' hc', Nat.zero_add]⟩

section phases
/-! The two nested loops of `mul_into`, on the level of values: `r` holds `2k - 1` blocks. -/
variable {S : Type} [CommRing S] {W : Type} [CommRing W]

/-- What one step `r[m] += v` must do to the block values. -/
def AddAt (n m : Nat) (v : S) (f f' : Nat → S) : Prop := f' m = f m + v ∧ ∀ i, i < n → i ≠ m → f' i = f i

variable (ι : S → W) (ι0 : ι 0 = 0) (ιadd : ∀ a b, ι (a + b) = ι a + ι b)
  (ιmul : ∀ a b, ι (a * b) = ι a * ι b) (X : W)
include ιadd ιmul

include ι0 in
/-- `sum_{i < k, j < k} x_i y_j` accumulated at `i + j`. -/
theorem acc_phase {σ : Type} (blk : σ → Nat → S) (I : σ → Prop) (k : Nat) (x y : Nat → S)
    (st0 : σ) (h0 : I st0) (z0 : ∀ i, i < 2 * k - 1 → blk st0 i = 0) (f : Nat → Nat → σ → Res σ)
    (hf : ∀ i j st, i < k → j < k → I st → ∃ st', f i j st = .ok st' ∧ I st' ∧
      AddAt (2 * k - 1) (i + j) (x i * y j) (blk st) (blk st')) :
    ∃ st, loop k st0 (fun i st => loop k st fun j st => f i j st) = .ok st ∧ I st ∧
      sumN (2 * k - 1) (fun m => ι (blk st m) * X ^ m) =
        sumN k (fun i => ι (x i) * X ^ i) * sumN k (fun i => ι (y i) * X ^ i) := by
  obtain ⟨st, h1, h2, h3⟩ := loop_inv (n := k) (s := st0)
    (f := fun i st => loop k st fun j st => f i j st)
    (fun i st => I st ∧ sumN (2 * k - 1) (fun m => ι (blk st m) * X ^ m) =
      sumN i (fun i => ι (x i) * X ^ i) * sumN k (fun i => ι (y i) * X ^ i))
    ⟨h0, by
      rw [sumN_congr (g := fun _ => 0) fun i hi => by rw [z0 i hi, ι0]; grind, sumN_zero]
      simp only [sumN]; grind⟩
    (by
      intro i st hi ⟨a, b⟩
      obtain ⟨st', e1, e2, e3⟩ := loop_inv (n := k) (s := st) (f := fun j st => f i j st)
        (fun j st' => I st' ∧ sumN (2 * k - 1) (fun m => ι (blk st' m) * X ^ m) =
          sumN i (fun i => ι (x i) * X ^ i) * sumN k (fun i => ι (y i) * X ^ i) +
          ι (x i) * X ^ i * sumN j (fun i => ι (y i) * X ^ i))
        ⟨a, by rw [b]; simp only [sumN]; grind⟩
        (by
          intro j st1 hj ⟨a1, b1⟩
          obtain ⟨st2, q1, q2, q3, q4⟩ := hf i j st1 hi hj a1
          refine ⟨st2, q1, q2, ?_⟩
          rw [sumN_update (show i + j < 2 * k - 1 by omega) (f := fun m => ι (blk st1 m) * X ^ m)
            (a := ι (x i * y j) * X ^ (i + j)) (by rw [q3, ιadd]; grind)
            (fun m hm hne => by rw [q4 m hm hne]), b1]
          simp only [sumN]; rw [ιmul, Semiring.pow_add]; grind)
      exact ⟨st', e1, e2, by rw [e3]; simp only [sumN]; grind⟩)
  exact ⟨st, h1, h2, h3⟩

/-- Reduction of the blocks `2k - 2, ..., k` by `X^k = sum c_l X^(e_l)`. -/
theorem red_phase {σ : Type} (blk : σ → Nat → S) (I : σ → Prop) (k n : Nat) (hk : 2 ≤ k) (c : Nat → S)
    (e : Nat → Nat) (he : ∀ l, l < n → e l < k) (hX : X ^ k = sumN n fun l => ι (c l) * X ^ e l)
    (st0 : σ) (h0 : I st0) (f : Nat → Nat → σ → Res σ)
    (hf : ∀ m l st, k ≤ m → m < 2 * k - 1 → l < n → I st → ∃ st', f m l st = .ok st' ∧ I st' ∧
      AddAt (2 * k - 1) (m - k + e l) (c l * blk st m) (blk st) (blk st')) :
    ∃ st, loop (k - 1) st0 (fun q st => loop n st fun l st => f (2 * k - 2 - q) l st) = .ok st ∧ I st ∧
      sumN k (fun m => ι (blk st m) * X ^ m) = sumN (2 * k - 1) (fun m => ι (blk st0 m) * X ^ m) := by
  obtain ⟨st, h1, h2, h3⟩ := loop_inv (n := k - 1) (s := st0)
    (f := fun q st => loop n st fun l st => f (2 * k - 2 - q) l st)
    (fun q st => I st ∧ sumN (2 * k - 1 - q) (fun m => ι (blk st m) * X ^ m) =
      sumN (2 * k - 1) (fun m => ι (blk st0 m) * X ^ m))
    ⟨h0, rfl⟩
    (by
      intro q st hq ⟨a, b⟩
      generalize hm : 2 * k - 2 - q = m
      have hm1 : 2 * k - 1 - q = m + 1 := by omega
      rw [hm1] at b
      obtain ⟨st', e1, e2, e3, e4⟩ := loop_inv (n := n) (s := st) (f := fun l st => f m l st)
        (fun l st' => I st' ∧ blk st' m = blk st m ∧ sumN m (fun m => ι (blk st' m) * X ^ m) =
          sumN m (fun m => ι (blk st m) * X ^ m) +
            ι (blk st m) * X ^ (m - k) * sumN l (fun l => ι (c l) * X ^ e l))
        ⟨a, rfl, by simp only [sumN]; grind⟩
        (by
          intro l st1 hl ⟨a1, b1, c1⟩
          have hel := he l hl
          obtain ⟨st2, q1, q2, q3, q4⟩ := hf m l st1 (by omega) (by omega) hl a1
          refine ⟨st2, q1, q2, by rw [q4 m (by omega) (by omega), b1], ?_⟩
          rw [sumN_update (show m - k + e l < m by omega) (f := fun m => ι (blk st1 m) * X ^ m)
            (a := ι (c l * blk st1 m) * X ^ (m - k + e l)) (by rw [q3, ιadd]; grind)
            (fun i hi hne => by rw [q4 i (by omega) hne]), c1, b1]
          simp only [sumN]; rw [ιmul, Semiring.pow_add]; grind)
      refine ⟨st', e1, e2, ?_⟩
      rw [show 2 * k - 1 - (q + 1) = m by omega, e4, ← hX, ← b]
      simp only [sumN]
      have : X ^ m = X ^ (m - k) * X ^ k := by rw [← Semiring.pow_add]; congr 1; omega
      rw [this]; grind)
  refine ⟨st, h1, h2, ?_⟩
  rw [show 2 * k - 1 - (k - 1) = k by omega] at h3
  exact h3

end phases

/-- The relation, as a sum over the terms. -/
theorem rel_sum (L : Lev E) (k : Nat) (hk : 0 < k) (terms : Array (Nat × Array E))
    (ht : ∀ l, l < terms.size → terms[l]!.1 < k) :
    (Ext.X : Ext L.S k (relOf L terms)) ^ k =
      sumN terms.size fun l => (Ext.ι (L.at terms[l]!.2) : Ext L.S k (relOf L terms)) * (Ext.X : Ext L.S k (relOf L terms)) ^ terms[l]!.1 := by
  rw [Ext.X_pow_k hk]
  have step : ∀ i, i < k → (Ext.ι (relOf L terms i) : Ext L.S k (relOf L terms)) * (Ext.X : Ext L.S k (relOf L terms)) ^ i =
      sumN terms.size fun l => if terms[l]!.1 = i then
        (Ext.ι (L.at terms[l]!.2) : Ext L.S k (relOf L terms)) * (Ext.X : Ext L.S k (relOf L terms)) ^ terms[l]!.1 else 0 := by
    intro i _
    have aux : ∀ n, (Ext.ι (sumN n fun l => if terms[l]!.1 = i then L.val (fun c => terms[l]!.2[c]!) else 0) :
        Ext L.S k (relOf L terms)) * (Ext.X : Ext L.S k (relOf L terms)) ^ i = sumN n fun l => if terms[l]!.1 = i then
        (Ext.ι (L.at terms[l]!.2) : Ext L.S k (relOf L terms)) * (Ext.X : Ext L.S k (relOf L terms)) ^ terms[l]!.1 else 0 := by
      intro n
      induction n with
      | zero => simp only [sumN]; rw [Ext.ι_zero]; grind
      | succ n ih =>
        simp only [sumN]; rw [Ext.ι_add, Semiring.right_distrib, ih]
        congr 1
        split
        · rename_i h; rw [h]
          have : L.at terms[n]!.2 = L.val fun c => terms[n]!.2[c]! := by simp only [Lev.at, Nat.zero_add]
          rw [this]
        · rw [Ext.ι_zero]; grind
    exact aux _
  rw [sumN_congr step, sumN_comm]
  apply sumN_congr; intro l hl
  exact sumN_single (ht l hl) _

/-- The value one level up is the polynomial in `X` with the block values as coefficients. -/
theorem lev_succ_at (t : Nat) (a : Array E) (off : Nat) :
    (T.lev φ (t + 1)).at a off = sumN T.levels[t]!.1 fun i =>
      (Ext.ι ((T.lev φ t).at a (off + i * (T.lev φ t).d)) :
        Ext (T.lev φ t).S T.levels[t]!.1 (relOf (T.lev φ t) T.levels[t]!.2)) *
      (Ext.X : Ext (T.lev φ t).S T.levels[t]!.1 (relOf (T.lev φ t) T.levels[t]!.2)) ^ i := by
  refine (Ext.eq_poly _).trans (sumN_congr fun i hi => ?_)
  congr 2
  simp only [Ext.at', hi, dite_true, Lev.at, Nat.add_assoc]
  rfl

/-- What a multiplication routine at level `L` has to do. -/
def MulSpec (B : Base E) (L : Lev E) (f : Array E → Array E → Array E → Array E → Res (Array E × Array E)) :
    Prop :=
  ∀ x y out scratch : Array E, x.size = L.d → y.size = L.d → out.size = L.d → 4 * L.d ≤ scratch.size →
    AllValid B x → AllValid B y →
    ∃ z scratch', f x y out scratch = .ok (z, scratch') ∧ z.size = L.d ∧ scratch'.size = scratch.size ∧
      AllValid B z ∧ L.at z = L.at x * L.at y

/-- **`mul_into`, any number of levels, any coefficients, any base.**  For canonical operands of
level `t`: no panic (`4 * degree` scratch elements suffice, whatever they contain), a canonical
result, equal to the product in the iterated quotient.  `short = true`: PR #5; `false`: #1195. -/
theorem mul_into_ok (h : T.Ok φ) (short : Bool) (t : Nat) (ht : t ≤ T.levels.size) :
    MulSpec T.base (T.lev φ t) (T.mul_into short t) := by
  induction t with
  | zero =>
    intro x y out scratch hx hy ho _ vx vy
    have hd : (T.lev φ 0).d = 1 := rfl
    rw [hd] at hx hy ho
    have m := h.base.mul x[0]! y[0]! (vx 0 (by omega)) (vy 0 (by omega))
    refine ⟨out.setIfInBounds 0 (T.base.mul x[0]! y[0]!), scratch, ?_, by rw [hd]; simpa using ho, rfl, ?_, ?_⟩
    · simp only [Tower.mul_into, idx_ok (show 0 < x.size by omega), idx_ok (show 0 < y.size by omega), ok_bind,
        put, show 0 < out.size by omega, ite_true, pure_eq_ok]
    · intro c hc
      have : c = 0 := by simp at hc; omega
      subst this; rw [set_same _ (by omega)]; exact m.1
    · show φ _ = φ _ * φ _
      simp only [Nat.add_zero]; rw [set_same _ (by omega)]; exact m.2
  | succ t ih =>
    have ih := ih (by omega)
    have g := Tower.lev_good h t (by omega)
    have hk := h.k t (by omega)
    have hterms := h.terms t (by omega)
    have hd : (T.lev φ (t + 1)).d = T.levels[t]!.1 * (T.lev φ t).d := rfl
    have sat := fun a => lev_succ_at (T := T) (φ := φ) t a 0
    have hrel := rel_sum (T.lev φ t) T.levels[t]!.1 (by omega) T.levels[t]!.2 fun l hl => (hterms l hl).1
    have hdeg : T.degree t = (T.lev φ t).d := (Tower.lev_d t).symm
    rw [hdeg] at hterms
    intro x y out scratch hx hy ho hs vx vy
    rw [hd] at hx hy ho hs ⊢
    -- the claim with the values written as polynomials in `X`
    let P (a : Array E) : Ext (T.lev φ t).S T.levels[t]!.1 (relOf (T.lev φ t) T.levels[t]!.2) :=
      sumN T.levels[t]!.1 fun i => (Ext.ι ((T.lev φ t).at a (0 + i * (T.lev φ t).d)) : Ext (T.lev φ t).S T.levels[t]!.1 (relOf (T.lev φ t) T.levels[t]!.2)) *
        (Ext.X : Ext (T.lev φ t).S T.levels[t]!.1 (relOf (T.lev φ t) T.levels[t]!.2)) ^ i
    have key : ∀ z, P z = P x * P y →
        (T.lev φ (t + 1)).at z = (T.lev φ (t + 1)).at x * (T.lev φ (t + 1)).at y := by
      intro z hz
      have e : ∀ a, (T.lev φ (t + 1)).at a = P a := sat
      rw [e z, e x, e y]; exact hz
    suffices hsuff : ∃ z scratch', T.mul_into short (t + 1) x y out scratch = .ok (z, scratch') ∧
        z.size = T.levels[t]!.1 * (T.lev φ t).d ∧ scratch'.size = scratch.size ∧ AllValid T.base z ∧
        P z = P x * P y by
      obtain ⟨z, sc, e1, e2, e3, e4, e5⟩ := hsuff
      exact ⟨z, sc, e1, e2, e3, e4, key z e5⟩
    clear key sat
    simp only [P]
    clear P
    simp only [Tower.mul_into, idx_ok (show t < T.levels.size by omega), ok_bind]
    have lev0 : t = 0 → (T.lev φ t).d = 1 := fun e => by subst e; rfl
    have at0 : t = 0 → ∀ (a b : Array E) i j, a[i]! = b[j]! → (T.lev φ t).at a i = (T.lev φ t).at b j :=
      fun e a b i j hab => g.at_congr fun c hc => by
        rw [lev0 e] at hc; rw [show c = 0 by omega]; simpa using hab
    have mul0 : t = 0 → ∀ (a b c : Array E) i j l, T.base.valid a[i]! = true → T.base.valid b[j]! = true →
        c[l]! = T.base.mul a[i]! b[j]! → (T.lev φ t).at c l = (T.lev φ t).at a i * (T.lev φ t).at b j := by
      intro e a b c i j l va vb hc
      subst e
      show φ _ = φ _ * φ _
      simp only [Nat.add_zero]; rw [hc]; exact (h.base.mul _ _ va vb).2
    generalize hkt : T.levels[t]! = kt at *
    obtain ⟨k, terms⟩ := kt
    simp only at hk hterms hx hy ho hs hrel ⊢
    generalize hL : T.lev φ t = L at *
    have dpos := g.pos
    split
    · -- PR #5, `t == 1`: base elements directly
      rename_i hc
      have d1 := lev0 hc.2
      have at0 := at0 hc.2
      have mul0 := mul0 hc.2
      rw [d1, Nat.mul_one] at hx hy ho hs
      have h1 : 0 + (2 * k - 1) ≤ scratch.size := by omega
      obtain ⟨r0, a1, a2, a3, -⟩ := loop_put (2 * k - 1) 0 (scratch.extract 0 (0 + (2 * k - 1)))
        (fun _ => T.base.zero) (fun c r => put r c T.base.zero) (by rw [size_ext h1]; omega)
        (fun c st _ _ _ => by rw [Nat.zero_add])
      rw [size_ext h1] at a2
      -- one step `r[m] += u * v`
      have stepAdd : ∀ (r a b : Array E) (m i j : Nat), r.size = 2 * k - 1 → AllValid T.base r →
          m < 2 * k - 1 → T.base.valid a[i]! = true → T.base.valid b[j]! = true →
          ∃ r', put r m (T.base.add r[m]! (T.base.mul a[i]! b[j]!)) = .ok r' ∧
            (r'.size = 2 * k - 1 ∧ AllValid T.base r') ∧
            AddAt (2 * k - 1) m (L.at a i * L.at b j) (fun m => L.at r m) (fun m => L.at r' m) := by
        intro r a b m i j hr vr hm va vb
        have mu := h.base.mul _ _ va vb
        have ad := h.base.add _ _ (vr m (by omega)) mu.1
        refine ⟨r.setIfInBounds m (T.base.add r[m]! (T.base.mul a[i]! b[j]!)), by simp only [put, hr, hm, ite_true], ⟨by simpa using hr, fun c hc => ?_⟩, ?_, ?_⟩
        · by_cases hcm : m = c
          · subst hcm; rw [set_same _ (by omega)]; exact ad.1
          · rw [set_other _ hcm]; exact vr c (by simpa using hc)
        · have e1 := mul0 a b #[T.base.mul a[i]! b[j]!] i j 0 va vb (by simp)
          rw [← e1]
          apply g.add; intro c hc
          rw [d1] at hc
          have : c = 0 := by omega
          subst this
          simp only [Nat.add_zero]
          exact ⟨vr m (by omega), by simpa using mu.1, by rw [set_same _ (by omega)]; simp⟩
        · intro i' _ hne; exact at0 _ _ _ _ (set_other _ (Ne.symm hne))
      obtain ⟨r1, b1, ⟨b2, b3⟩, b4⟩ := acc_phase (Ext.ι : L.S → Ext L.S k (relOf L terms)) Ext.ι_zero
        Ext.ι_add Ext.ι_mul Ext.X (fun r : Array E => fun m => L.at r m)
        (fun r => r.size = 2 * k - 1 ∧ AllValid T.base r) k (fun i => L.at x i) (fun j => L.at y j) r0
        ⟨a2, fun c hc => by rw [← Nat.zero_add c, a3 c (by omega)]; exact h.base.zero.1⟩
        (fun i hi => g.zero _ fun c hc => by
          rw [d1] at hc; rw [show i + c = 0 + i by omega]; exact a3 i hi)
        (fun i j r => do
          let p := T.base.mul (← idx x i) (← idx y j)
          put r (i + j) (T.base.add (← idx r (i + j)) p))
        (by
          intro i j r hi hj ⟨hr, vr⟩
          simp only [idx_ok (show i < x.size by omega), idx_ok (show j < y.size by omega),
            idx_ok (show i + j < r.size by omega), ok_bind]
          exact stepAdd r x y (i + j) i j hr vr (by omega) (vx _ (by omega)) (vy _ (by omega)))
      obtain ⟨r2, c1, ⟨c2, c3⟩, c4⟩ := red_phase (Ext.ι : L.S → Ext L.S k (relOf L terms))
        Ext.ι_add Ext.ι_mul Ext.X (fun r : Array E => fun m => L.at r m)
        (fun r => r.size = 2 * k - 1 ∧ AllValid T.base r) k terms.size hk (fun l => L.at terms[l]!.2)
        (fun l => terms[l]!.1) (fun l hl => (hterms l hl).1) hrel r1 ⟨b2, b3⟩
        (fun m l r => do
          let (i, c) ← idx terms l
          let p := T.base.mul (← idx c 0) (← idx r m)
          put r (m - k + i) (T.base.add (← idx r (m - k + i)) p))
        (by
          intro m l r hm1 hm2 hl ⟨hr, vr⟩
          obtain ⟨t1, t2, t3⟩ := hterms l hl
          rw [d1] at t2 t3
          simp only [idx_ok hl, ok_bind, idx_ok (show 0 < terms[l]!.2.size by omega),
            idx_ok (show m < r.size by omega), idx_ok (show m - k + terms[l]!.1 < r.size by omega)]
          exact stepAdd r terms[l]!.2 r (m - k + terms[l]!.1) 0 m hr vr (by omega) (t3 0 (by omega))
            (vr _ (by omega)))
      have hs1 : 0 + k ≤ r2.size := by omega
      obtain ⟨sc, s1, s2, -⟩ := splice_ok scratch 0 r2 (by omega)
      refine ⟨r2.extract 0 (0 + k), sc, ?_, by rw [size_ext hs1, d1, Nat.mul_one], s2, all_extract c3 hs1, ?_⟩
      · simp only [slice_ok h1, ok_bind, a1]
        rw [b1]; simp only [ok_bind]
        rw [c1]
        simp only [ok_bind, slice_ok hs1, Tower.cloneFrom, size_ext hs1, ho, ite_true, s1, pure_eq_ok]
      · rw [d1]; simp only [Nat.zero_add, Nat.mul_one]
        rw [← b4, ← c4]
        apply sumN_congr; intro i hi
        rw [at0 (r2.extract 0 k) r2 i i (by have := ext_get hs1 hi; simpa using this)]
    · -- blocks and recursion
      have hdiv : x.size / k = L.d := by rw [hx]; exact Nat.mul_div_cancel_left _ (by omega)
      generalize hN : (2 * k - 1) * L.d = N
      have hN1 : N + L.d = 2 * (k * L.d) := by
        rw [← hN, ← Nat.succ_mul, show (2 * k - 1).succ = 2 * k by omega, Nat.mul_assoc]
      have hkd : 2 * L.d ≤ k * L.d := Nat.mul_le_mul_right _ hk
      simp only [hdiv, hN]
      have h1 : 0 + N ≤ scratch.size := by omega
      have h2 : N + (scratch.size - N) ≤ scratch.size := by omega
      have h3 : 0 + L.d ≤ (scratch.extract N (N + (scratch.size - N))).size := by rw [size_ext h2]; omega
      have h4 : L.d + (scratch.size - N - L.d) ≤ (scratch.extract N (N + (scratch.size - N))).size := by
        rw [size_ext h2]; omega
      have rows : ∀ m, m < 2 * k - 1 → m * L.d + L.d ≤ N := fun m hm => by
        have := Nat.mul_le_mul_right L.d (show m + 1 ≤ 2 * k - 1 from hm)
        rw [hN, Nat.add_mul] at this; omega
      have rowk : ∀ m, m < k → m * L.d + L.d ≤ k * L.d := fun m hm => by
        have := Nat.mul_le_mul_right L.d (show m + 1 ≤ k from hm)
        rw [Nat.add_mul] at this; omega
      obtain ⟨r0, a1, a2, a3, -⟩ := loop_put N 0 (scratch.extract 0 (0 + N))
        (fun _ => T.base.zero) (fun c r => put r c T.base.zero) (by rw [size_ext h1]; omega)
        (fun c st _ _ _ => by rw [Nat.zero_add])
      rw [size_ext h1] at a2
      -- one step `r[m] += u * v` on blocks
      let Inv : Array E × Array E × Array E → Prop := fun st =>
        st.1.size = N ∧ AllValid T.base st.1 ∧ st.2.1.size = L.d ∧ st.2.2.size = scratch.size - N - L.d
      have stepAdd : ∀ (st : Array E × Array E × Array E) (a b : Array E) (m : Nat), Inv st →
          m < 2 * k - 1 → a.size = L.d → b.size = L.d → AllValid T.base a → AllValid T.base b →
          ∃ st', (do
              let (tmp, rest) ← T.mul_into short t a b st.2.1 st.2.2
              return (← Tower.zipAt T.base.add st.1 (m * L.d) L.d tmp, tmp, rest)) = .ok st' ∧ Inv st' ∧
            AddAt (2 * k - 1) m (L.at a * L.at b) (fun m => L.at st.1 (m * L.d)) (fun m => L.at st'.1 (m * L.d)) := by
        rintro ⟨r, tmp, rest⟩ a b m ⟨i1, i2, i3, i4⟩ hm ha hb va vb
        simp only at i1 i2 i3 i4 ⊢
        have := rows m hm
        obtain ⟨z, sc, e1, e2, e3, e4, e5⟩ := ih a b tmp rest ha hb i3 (by omega) va vb
        obtain ⟨r', q1, q2, q3, q4, q5⟩ := zipAt_ok g (fun a b va vb => (h.base.add a b va vb).1)
          (r := r) (b := z) (off := m * L.d) (by omega) e2 i2 e4
        refine ⟨(r', z, sc), by simp only [e1, ok_bind, q1, pure_eq_ok], ⟨by simp only; omega, q3, e2, by simp only; omega⟩,
          by simp only; rw [q4, e5], fun i _ hne => ?_⟩
        apply g.at_congr; intro c hc
        apply q5
        rcases Nat.lt_or_gt_of_ne hne with hl | hl
        · have := Nat.mul_le_mul_right L.d (show i + 1 ≤ m from hl)
          rw [Nat.add_mul] at this; omega
        · have := Nat.mul_le_mul_right L.d (show m + 1 ≤ i from hl)
          rw [Nat.add_mul] at this; omega
      obtain ⟨st1, b1, b2, b4⟩ := acc_phase (Ext.ι : L.S → Ext L.S k (relOf L terms)) Ext.ι_zero
        Ext.ι_add Ext.ι_mul Ext.X (fun st : Array E × Array E × Array E => fun m => L.at st.1 (m * L.d))
        Inv k (fun i => L.at x (i * L.d)) (fun j => L.at y (j * L.d))
        (r0, (scratch.extract N (N + (scratch.size - N))).extract 0 (0 + L.d),
          (scratch.extract N (N + (scratch.size - N))).extract L.d (L.d + (scratch.size - N - L.d)))
        ⟨a2, fun c hc => by
          simp only at hc ⊢; rw [← Nat.zero_add c, a3 c (by omega)]; exact h.base.zero.1,
          size_ext h3, size_ext h4⟩
        (fun i hi => g.zero _ fun c hc => by
          have := rows i hi
          simp only; rw [← Nat.zero_add (i * L.d + c)]; exact a3 _ (by omega))
        (fun i j (r, tmp, rest) => do
          let (tmp, rest) ← T.mul_into short t (← slice x (i * L.d) L.d) (← slice y (j * L.d) L.d) tmp rest
          return (← Tower.zipAt T.base.add r ((i + j) * L.d) L.d tmp, tmp, rest))
        (by
          intro i j st hi hj hI
          have e1 := rowk i hi
          have e2 := rowk j hj
          have s1 : i * L.d + L.d ≤ x.size := by omega
          have s2 : j * L.d + L.d ≤ y.size := by omega
          have := stepAdd st _ _ (i + j) hI (by omega) (size_ext s1) (size_ext s2) (all_extract vx s1)
            (all_extract vy s2)
          rw [at_extract g s1, at_extract g s2] at this
          simp only [slice_ok s1, slice_ok s2, ok_bind]
          exact this)
      obtain ⟨st2, c1, ⟨c2, c3, c5, c6⟩, c4⟩ := red_phase (Ext.ι : L.S → Ext L.S k (relOf L terms))
        Ext.ι_add Ext.ι_mul Ext.X (fun st : Array E × Array E × Array E => fun m => L.at st.1 (m * L.d))
        Inv k terms.size hk (fun l => L.at terms[l]!.2)
        (fun l => terms[l]!.1) (fun l hl => (hterms l hl).1) hrel st1 b2
        (fun m l (r, tmp, rest) => do
          let (i, c) ← idx terms l
          let (tmp, rest) ← T.mul_into short t c (← slice r (m * L.d) L.d) tmp rest
          return (← Tower.zipAt T.base.add r ((m - k + i) * L.d) L.d tmp, tmp, rest))
        (by
          intro m l st hm1 hm2 hl hI
          obtain ⟨t1, t2, t3⟩ := hterms l hl
          have := rows m hm2
          have s1 : m * L.d + L.d ≤ st.1.size := by rw [hI.1]; exact this
          have := stepAdd st terms[l]!.2 _ (m - k + terms[l]!.1) hI (by omega) t2 (size_ext s1)
            (fun c hc => t3 c (by omega)) (all_extract hI.2.1 s1)
          rw [at_extract g s1] at this
          simp only [idx_ok hl, slice_ok s1, ok_bind]
          exact this)
      obtain ⟨r2, tmp2, rest2⟩ := st2
      simp only at c2 c3 c5 c6
      have hs1 : 0 + k * L.d ≤ r2.size := by omega
      refine ⟨r2.extract 0 (0 + k * L.d), r2 ++ tmp2 ++ rest2, ?_, size_ext hs1, by simp; omega,
        all_extract c3 hs1, ?_⟩
      · simp only [slice_ok h1, slice_ok h2, ok_bind, slice_ok h3, size_ext h2, slice_ok h4, size_ext h1]
        rw [a1]; simp only [ok_bind]
        refine (congrArg (· >>= _) b1).trans ?_
        simp only [ok_bind]
        refine (congrArg (· >>= _) c1).trans ?_
        simp only [ok_bind, slice_ok hs1, Tower.cloneFrom, size_ext hs1, ho, ite_true, pure_eq_ok]
      · simp only [Nat.zero_add]
        rw [← b4, ← c4]
        apply sumN_congr; intro i hi
        congr 2
        apply g.at_congr; intro c hc
        have := rowk i hi
        have e := ext_get hs1 (show i * L.d + c < k * L.d by omega)
        simpa using e

end WordField.Generic
