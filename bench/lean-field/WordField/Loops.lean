import WordField.Defs
/-! Lemmas about the slice operations and loops of `Defs.lean`. -/
namespace WordField

@[simp] theorem ok_bind {α β : Type} (a : α) (f : α → Res β) : (Except.ok a >>= f) = f a := rfl
@[simp] theorem ok_bind' {α β : Type} (a : α) (f : α → Res β) : (Except.ok a : Res α).bind f = f a := rfl
@[simp] theorem pure_eq_ok {α : Type} (a : α) : (pure a : Res α) = .ok a := rfl
@[simp] theorem err_bind {α β : Type} (e : Err) (f : α → Res β) : (Except.error e >>= f) = .error e := rfl

variable {α : Type} [Inhabited α]

theorem idx_ok {a : Array α} {i : Nat} (h : i < a.size) : idx a i = .ok a[i]! := by simp [idx, h]

omit [Inhabited α] in
theorem slice_ok {a : Array α} {off len : Nat} (h : off + len ≤ a.size) :
    slice a off len = .ok (a.extract off (off + len)) := by simp [slice, h]

omit [Inhabited α] in
theorem size_ext {a : Array α} {off len : Nat} (h : off + len ≤ a.size) :
    (a.extract off (off + len)).size = len := by simp; omega

theorem ext_get {a : Array α} {off len i : Nat} (h : off + len ≤ a.size) (hi : i < len) :
    (a.extract off (off + len))[i]! = a[off + i]! := by
  rw [getElem!_pos _ i (by simp; omega), getElem!_pos a (off + i) (by omega)]
  simp

theorem set_same {a : Array α} {i : Nat} (v : α) (h : i < a.size) : (a.setIfInBounds i v)[i]! = v := by
  rw [getElem!_pos _ i (by simpa using h)]; simp

theorem set_other {a : Array α} {i j : Nat} (v : α) (h : i ≠ j) :
    (a.setIfInBounds i v)[j]! = a[j]! := by
  by_cases hj : j < a.size
  · rw [getElem!_pos _ j (by simpa using hj), getElem!_pos a j hj, Array.getElem_setIfInBounds]
    simp only [h, ite_false]; exact hj
  · rw [getElem!_neg _ j (by simpa using hj), getElem!_neg a j hj]

theorem get_replicate {n i : Nat} {v : α} (h : i < n) : (Array.replicate n v)[i]! = v := by
  rw [getElem!_pos _ i (by simpa using h)]; simp

/-- Induction over `for i in 0..n`. -/
theorem loop_inv {σ : Type} (P : Nat → σ → Prop) {n : Nat} {s : σ} {f : Nat → σ → Res σ} (h0 : P 0 s)
    (hs : ∀ i st, i < n → P i st → ∃ st', f i st = .ok st' ∧ P (i + 1) st') :
    ∃ z, loop n s f = .ok z ∧ P n z := by
  induction n with
  | zero => exact ⟨s, rfl, h0⟩
  | succ n ih =>
    obtain ⟨z, hz, hp⟩ := ih fun i st hi => hs i st (by omega)
    obtain ⟨z', hz', hp'⟩ := hs n z (by omega) hp
    exact ⟨z', by simp [loop, hz, hz'], hp'⟩

/-- A loop that writes `g c` to position `off + c`.  Step `c` may read the positions from
`off + c` on, which still hold their old values. -/
theorem loop_put (n off : Nat) (o : Array α) (g : Nat → α) (f : Nat → Array α → Res (Array α))
    (hsz : off + n ≤ o.size)
    (hf : ∀ c st, c < n → st.size = o.size → (∀ j, off + c ≤ j → st[j]! = o[j]!) →
      f c st = put st (off + c) (g c)) :
    ∃ z, loop n o f = .ok z ∧ z.size = o.size ∧ (∀ c, c < n → z[off + c]! = g c) ∧
      (∀ j, j < off ∨ off + n ≤ j → z[j]! = o[j]!) := by
  obtain ⟨z, h, h1, h2, h3⟩ := loop_inv (n := n) (s := o) (f := f)
    (fun i st => st.size = o.size ∧ (∀ c, c < i → st[off + c]! = g c) ∧
      (∀ j, j < off ∨ off + i ≤ j → st[j]! = o[j]!))
    ⟨rfl, fun c hc => by omega, fun _ _ => rfl⟩
    (by
      intro i st hi ⟨a, b, c⟩
      refine ⟨st.setIfInBounds (off + i) (g i), ?_, by simpa using a, ?_, ?_⟩
      · rw [hf i st hi a fun j hj => c j (.inr hj)]; simp [put, a]; omega
      · intro k hk
        by_cases h : k = i
        · subst h; exact set_same _ (by omega)
        · rw [set_other _ (by omega)]; exact b k (by omega)
      · intro j hj; rw [set_other _ (by omega)]; exact c j (by omega))
  exact ⟨z, h, h1, h2, h3⟩

theorem splice_ok (a : Array α) (off : Nat) (v : Array α) (h : off + v.size ≤ a.size) :
    ∃ z, splice a off v = .ok z ∧ z.size = a.size ∧ (∀ c, c < v.size → z[off + c]! = v[c]!) ∧
      (∀ j, j < off ∨ off + v.size ≤ j → z[j]! = a[j]!) :=
  loop_put v.size off a (fun c => v[c]!) _ h fun _ _ _ _ _ => rfl

end WordField
