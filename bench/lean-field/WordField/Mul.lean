import WordField.Ring
import WordField.Loops
/-! Targets 3 and 4: the multiplication of the extension, for all four shapes. -/
namespace WordField
open Lean.Grind
attribute [local instance] Semiring.natCast

theorem lit2 {a : Array UInt64} (h : a.size = 2) : a = #[a[0]!, a[1]!] := by
  apply Array.ext (by simp [h]); intro i h1 h2
  have : i = 0 ∨ i = 1 := by omega
  rcases this with rfl | rfl <;> simp [getElem!_pos, h]

theorem lit3 {a : Array UInt64} (h : a.size = 3) : a = #[a[0]!, a[1]!, a[2]!] := by
  apply Array.ext (by simp [h]); intro i h1 h2
  have : i = 0 ∨ i = 1 ∨ i = 2 := by omega
  rcases this with rfl | rfl | rfl <;> simp [getElem!_pos, h]

theorem rep7 : (Array.replicate 7 (0 : UInt64)) = #[0, 0, 0, 0, 0, 0, 0] := rfl

/-- Products of canonical words and sums of up to four of them do not wrap. -/
theorem mul_nat {p : Nat} {a b : UInt64} (hp : p < 2 ^ 31) (ha : a.toNat < p) (hb : b.toNat < p) :
    (a * b).toNat = a.toNat * b.toNat ∧ a.toNat * b.toNat < 2 ^ 62 := by
  have : a.toNat * b.toNat < 2 ^ 31 * 2 ^ 31 := Nat.mul_lt_mul'' (by omega) (by omega)
  exact ⟨by rw [UInt64.toNat_mul, Nat.mod_eq_of_lt (by omega)], by omega⟩

theorem add_nat {a b : UInt64} (h : a.toNat + b.toNat < 2 ^ 64) : (a + b).toNat = a.toNat + b.toNat := by
  rw [UInt64.toNat_add, Nat.mod_eq_of_lt h]

namespace Shape
variable {s : Shape}

theorem Model.cast_red (M : Model s) (h : s.Ok) (x : UInt64) :
    (((s.md.red x).toNat : Nat) : M.S) = ((x.toNat : Nat) : M.S) := by
  rw [Modulus.red_spec h.md, M.cast_mod]

theorem Model.cast_mul (M : Model s) (h : s.Ok) {a b : UInt64} (ha : a.toNat < s.md.p.toNat)
    (hb : b.toNat < s.md.p.toNat) :
    (((s.md.mul a b).toNat : Nat) : M.S) = ((a.toNat : Nat) : M.S) * ((b.toNat : Nat) : M.S) := by
  have := mul_nat h.md.hi ha hb
  rw [Modulus.mul_spec h.md _ _ (by omega), M.cast_mod, Semiring.natCast_mul]

theorem Model.cast_add (M : Model s) (h : s.Ok) {a b : UInt64} (ha : a.toNat < s.md.p.toNat)
    (hb : b.toNat < s.md.p.toNat) :
    (((s.md.add a b).toNat : Nat) : M.S) = ((a.toNat : Nat) : M.S) + ((b.toNat : Nat) : M.S) := by
  rw [Modulus.add_spec h.md _ _ ha hb, M.cast_mod, Semiring.natCast_add]

theorem Model.cast_sub (M : Model s) (h : s.Ok) {a b : UInt64} (ha : a.toNat < s.md.p.toNat)
    (hb : b.toNat < s.md.p.toNat) :
    (((s.md.sub a b).toNat : Nat) : M.S) = ((a.toNat : Nat) : M.S) - ((b.toNat : Nat) : M.S) := by
  have h1 : (((s.md.p.toNat - b.toNat + b.toNat : Nat)) : M.S) = 0 := by
    rw [Nat.sub_add_cancel (by omega)]; exact M.hp
  rw [Semiring.natCast_add] at h1
  rw [Modulus.sub_spec h.md _ _ ha hb, M.cast_mod, Semiring.natCast_add]
  grind

theorem mul_lt (h : s.Ok) (a b : UInt64) : (s.md.mul a b).toNat < s.md.p.toNat := Modulus.red_lt h.md _

theorem add_lt (h : s.Ok) {a b : UInt64} (ha : a.toNat < s.md.p.toNat) (hb : b.toNat < s.md.p.toNat) :
    (s.md.add a b).toNat < s.md.p.toNat := by
  rw [Modulus.add_spec h.md _ _ ha hb]; exact Nat.mod_lt _ h.md.pos

theorem sub_lt (h : s.Ok) {a b : UInt64} (ha : a.toNat < s.md.p.toNat) (hb : b.toNat < s.md.p.toNat) :
    (s.md.sub a b).toNat < s.md.p.toNat := by
  rw [Modulus.sub_spec h.md _ _ ha hb]; exact Nat.mod_lt _ h.md.pos

/-- Output of `l1_mul`, machine-word level, `K1 = 2`. -/
def l1Out2 (s : Shape) (a b : Array UInt64) (k : Nat) : UInt64 :=
  let P i j := a[i]! * b[j]!
  match k with
  | 0 => s.md.red (P 0 0 + s.c1 * s.md.red (P 1 1))
  | _ => s.md.red (P 0 1 + P 1 0)

/-- Output of `l1_mul`, machine-word level, `K1 = 3`. -/
def l1Out3 (s : Shape) (a b : Array UInt64) (k : Nat) : UInt64 :=
  let P i j := a[i]! * b[j]!
  match k with
  | 0 => s.md.red (P 0 0 + s.c1 * s.md.red (P 1 2 + P 2 1))
  | 1 => s.md.red (P 0 1 + P 1 0 + s.c1 * s.md.red (P 2 2))
  | _ => s.md.red (P 0 2 + P 1 1 + P 2 0)

/-- The accumulation loops W:193-198 -/
theorem l1_acc2 (a0 a1 b0 b1 : UInt64) :
    (loop 2 #[0, 0, 0, 0, 0, 0, 0] fun i r => loop 2 r fun j r => do
      put r (i + j) ((← idx r (i + j)) + (← idx #[a0, a1] i) * (← idx #[b0, b1] j))) =
    .ok #[a0 * b0, a0 * b1 + a1 * b0, a1 * b1, 0, 0, 0, 0] := by
  simp [loop, idx, put]

theorem l1_acc3 (a0 a1 a2 b0 b1 b2 : UInt64) :
    (loop 3 #[0, 0, 0, 0, 0, 0, 0] fun i r => loop 3 r fun j r => do
      put r (i + j) ((← idx r (i + j)) + (← idx #[a0, a1, a2] i) * (← idx #[b0, b1, b2] j))) =
    .ok #[a0 * b0, a0 * b1 + a1 * b0, a0 * b2 + a1 * b1 + a2 * b0, a1 * b2 + a2 * b1, a2 * b2, 0, 0] := by
  simp [loop, idx, put]

theorem l1_run2 (hK : s.K1 = 2) (a b o : Array UInt64) (ha : a.size = 2) (hb : b.size = 2)
    (ho : 2 ≤ o.size) : ∃ z, s.l1_mul a b o = .ok z ∧ z.size = o.size ∧
      (∀ c, c < 2 → z[0 + c]! = l1Out2 s a b c) ∧ ∀ j, j < 0 ∨ 0 + 2 ≤ j → z[j]! = o[j]! := by
  have sa : slice a 0 2 = .ok a := by rw [slice_ok (by omega)]; simp [← ha]
  have sb : slice b 0 2 = .ok b := by rw [slice_ok (by omega)]; simp [← hb]
  have hr := l1_acc2 a[0]! a[1]! b[0]! b[1]!
  rw [← lit2 ha, ← lit2 hb] at hr
  simp only [l1_mul, hK, sa, sb, ok_bind, rep7, hr]
  apply loop_put 2 0 o _ _ (by omega)
  intro c st hc _ _
  have : c = 0 ∨ c = 1 := by omega
  rcases this with rfl | rfl <;> simp [l1Out2, idx]

theorem l1_run3 (hK : s.K1 = 3) (a b o : Array UInt64) (ha : a.size = 3) (hb : b.size = 3)
    (ho : 3 ≤ o.size) : ∃ z, s.l1_mul a b o = .ok z ∧ z.size = o.size ∧
      (∀ c, c < 3 → z[0 + c]! = l1Out3 s a b c) ∧ ∀ j, j < 0 ∨ 0 + 3 ≤ j → z[j]! = o[j]! := by
  have sa : slice a 0 3 = .ok a := by rw [slice_ok (by omega)]; simp [← ha]
  have sb : slice b 0 3 = .ok b := by rw [slice_ok (by omega)]; simp [← hb]
  have hr := l1_acc3 a[0]! a[1]! a[2]! b[0]! b[1]! b[2]!
  rw [← lit3 ha, ← lit3 hb] at hr
  simp only [l1_mul, hK, sa, sb, ok_bind, rep7, hr]
  apply loop_put 3 0 o _ _ (by omega)
  intro c st hc _ _
  have : c = 0 ∨ c = 1 ∨ c = 2 := by omega
  rcases this with rfl | rfl | rfl <;> simp [l1Out3, idx]

theorem Model.ev2 (M : Model s) (hK : s.K1 = 2) (a : Array UInt64) (off : Nat) :
    M.ev 2 a off = (a[off]!.toNat : M.S) + (a[off + 1]!.toNat : M.S) * M.X := by
  simp only [Model.ev, Model.evF, sumN, Model.mon, hK]; simp; grind

theorem Model.ev3 (M : Model s) (hK : s.K1 = 3) (a : Array UInt64) (off : Nat) :
    M.ev 3 a off = (a[off]!.toNat : M.S) + (a[off + 1]!.toNat : M.S) * M.X
      + (a[off + 2]!.toNat : M.S) * M.X ^ 2 := by
  simp only [Model.ev, Model.evF, sumN, Model.mon, hK]; simp; grind

/-- `l1_mul` is multiplication modulo `X^K1 = c1`: no panic, canonical output, no lost carry. -/
theorem l1_mul_ok (h : s.Ok) (a b o : Array UInt64) (ha : a.size = s.K1) (hb : b.size = s.K1)
    (ho : s.K1 ≤ o.size) (ca : s.Canon s.K1 a) (cb : s.Canon s.K1 b) :
    ∃ z, s.l1_mul a b o = .ok z ∧ z.size = o.size ∧ s.Canon s.K1 z ∧
      (∀ j, s.K1 ≤ j → z[j]! = o[j]!) ∧ ∀ M : Model s, M.ev s.K1 z = M.ev s.K1 a * M.ev s.K1 b := by
  have hp := h.md.hi
  rcases h.dims.1 with hK | hK
  · obtain ⟨z, h1, h2, h3, h4⟩ := l1_run2 hK a b o (by omega) (by omega) (by omega)
    rw [hK] at ha hb ho ca cb ⊢
    refine ⟨z, h1, h2, ?_, fun j hj => h4 j (by omega), ?_⟩
    · intro c hc; rw [h3 c hc]; unfold l1Out2; split <;> exact Modulus.red_lt h.md _
    · intro M
      have a0 := ca 0 (by omega); have a1 := ca 1 (by omega)
      have b0 := cb 0 (by omega); have b1 := cb 1 (by omega)
      have e0 := h3 0 (by omega); have e1 := h3 1 (by omega)
      simp only [Nat.zero_add] at *
      have p00 := mul_nat hp a0 b0; have p01 := mul_nat hp a0 b1
      have p10 := mul_nat hp a1 b0; have p11 := mul_nat hp a1 b1
      have pc := mul_nat hp h.c1 (Modulus.red_lt h.md (a[1]! * b[1]!))
      have hX := M.hX
      rw [M.ev2 hK, M.ev2 hK, M.ev2 hK]
      simp only [Nat.zero_add, e0, e1, l1Out2, M.cast_red h]
      rw [add_nat (by omega), add_nat (by omega), pc.1]
      simp only [Semiring.natCast_add, Semiring.natCast_mul, M.cast_red h, p00.1, p01.1, p10.1, p11.1]
      rw [hK] at hX
      grind
  · obtain ⟨z, h1, h2, h3, h4⟩ := l1_run3 hK a b o (by omega) (by omega) (by omega)
    rw [hK] at ha hb ho ca cb ⊢
    refine ⟨z, h1, h2, ?_, fun j hj => h4 j (by omega), ?_⟩
    · intro c hc; rw [h3 c hc]; unfold l1Out3; split <;> exact Modulus.red_lt h.md _
    · intro M
      have a0 := ca 0 (by omega); have a1 := ca 1 (by omega); have a2 := ca 2 (by omega)
      have b0 := cb 0 (by omega); have b1 := cb 1 (by omega); have b2 := cb 2 (by omega)
      have e0 := h3 0 (by omega); have e1 := h3 1 (by omega); have e2 := h3 2 (by omega)
      simp only [Nat.zero_add] at *
      have p00 := mul_nat hp a0 b0; have p01 := mul_nat hp a0 b1; have p02 := mul_nat hp a0 b2
      have p10 := mul_nat hp a1 b0; have p11 := mul_nat hp a1 b1; have p12 := mul_nat hp a1 b2
      have p20 := mul_nat hp a2 b0; have p21 := mul_nat hp a2 b1; have p22 := mul_nat hp a2 b2
      have pc := mul_nat hp h.c1 (Modulus.red_lt h.md (a[1]! * b[2]! + a[2]! * b[1]!))
      have pd := mul_nat hp h.c1 (Modulus.red_lt h.md (a[2]! * b[2]!))
      have q3 : (a[1]! * b[2]! + a[2]! * b[1]!).toNat = _ := add_nat (by omega)
      have q1 : (a[0]! * b[1]! + a[1]! * b[0]!).toNat = _ := add_nat (by omega)
      have q2 : (a[0]! * b[2]! + a[1]! * b[1]!).toNat = _ := add_nat (by omega)
      have hX := M.hX
      rw [M.ev3 hK, M.ev3 hK, M.ev3 hK]
      simp only [Nat.zero_add, e0, e1, e2, l1Out3, M.cast_red h]
      rw [add_nat (a := a[0]! * b[0]!) (by omega), add_nat (a := a[0]! * b[1]! + a[1]! * b[0]!) (by omega),
        add_nat (a := a[0]! * b[2]! + a[1]! * b[1]!) (by omega), q1, q2, pc.1, pd.1]
      simp only [Semiring.natCast_add, Semiring.natCast_mul, M.cast_red h, q3,
        p00.1, p01.1, p02.1, p10.1, p11.1, p12.1, p20.1, p21.1, p22.1]
      rw [hK] at hX
      grind

theorem Model.ev_congr (M : Model s) {d : Nat} {a b : Array UInt64} {i j : Nat}
    (h : ∀ c, c < d → a[i + c]! = b[j + c]!) : M.ev d a i = M.ev d b j :=
  M.evF_congr fun c hc => by rw [h c hc]

theorem canon_congr {d : Nat} {a b : Array UInt64} {i j : Nat}
    (h : ∀ c, c < d → a[i + c]! = b[j + c]!) (hb : s.Canon d b j) : s.Canon d a i :=
  fun c hc => by rw [h c hc]; exact hb c hc

theorem Model.ev_extract (M : Model s) {d : Nat} {a : Array UInt64} {i : Nat} (h : i + d ≤ a.size) :
    M.ev d (a.extract i (i + d)) = M.ev d a i :=
  M.ev_congr fun c hc => by rw [Nat.zero_add]; exact ext_get h hc

theorem canon_extract {d : Nat} {a : Array UInt64} {i : Nat} (h : i + d ≤ a.size)
    (hc : s.Canon d a i) : s.Canon d (a.extract i (i + d)) :=
  canon_congr (fun c hc => by rw [Nat.zero_add]; exact ext_get h hc) hc

theorem Model.ev1 (M : Model s) (a : Array UInt64) (off : Nat) : M.ev 1 a off = (a[off]!.toNat : M.S) := by
  simp only [Model.ev, Model.evF, sumN, Model.mon]; simp; grind

/-- An element of the second level is `A + Y * B`. -/
theorem Model.ev_split (M : Model s) (h : s.Ok) (a : Array UInt64) (off : Nat) :
    M.ev (s.K1 * 2) a off = M.ev s.K1 a off + M.Y * M.ev s.K1 a (off + s.K1) := by
  rcases h.dims.1 with hK | hK
  · rw [hK, M.ev2 hK, M.ev2 hK]
    simp only [Model.ev, Model.evF, sumN, Model.mon, hK]; simp [Nat.add_assoc]; grind
  · rw [hK, M.ev3 hK, M.ev3 hK]
    simp only [Model.ev, Model.evF, sumN, Model.mon, hK]; simp [Nat.add_assoc]; grind

theorem Model.Y2 (M : Model s) (h : s.Ok) (hK2 : s.K2 = 2) : M.Y ^ 2 = M.ev s.K1 s.n2 := by
  rw [M.hY hK2]
  rcases h.dims.1 with hK | hK
  · rw [hK, M.ev2 hK]; simp only [sumN]; simp; grind
  · rw [hK, M.ev3 hK]; simp only [sumN]; simp; grind

theorem n2_mul_ok (h : s.Ok) (x o : Array UInt64) (hx : x.size = s.K1) (ho : s.K1 ≤ o.size)
    (cx : s.Canon s.K1 x) :
    ∃ z, s.n2_mul x o = .ok z ∧ z.size = o.size ∧ s.Canon s.K1 z ∧
      ∀ M : Model s, M.ev s.K1 z = M.ev s.K1 s.n2 * M.ev s.K1 x := by
  have hK0 : 0 < s.K1 := by have := h.dims.1; omega
  have h0 := h.n2_lt 0 hK0
  unfold n2_mul
  split
  · rename_i hb
    obtain ⟨z, h1, h2, h3, -⟩ := loop_put s.K1 0 o (fun i => s.md.mul x[i]! s.n2[0]!)
      (fun i out => do put out i (s.md.mul (← idx x i) (← idx s.n2 0))) (by omega)
      (fun c st hc hs _ => by
        rw [idx_ok (by omega), idx_ok (by rw [h.n2_size]; exact hK0), Nat.zero_add]; rfl)
    refine ⟨z, h1, h2, fun c hc => by rw [h3 c hc]; exact mul_lt h _ _, fun M => ?_⟩
    have e1 : M.ev s.K1 s.n2 = (s.n2[0]!.toNat : M.S) := by
      have hz := h.n2_base hb
      rcases h.dims.1 with hK | hK
      · rw [hK, M.ev2 hK, Nat.zero_add, hz 1 (by omega) (by omega)]
        simp only [UInt64.toNat_zero, Semiring.natCast_zero]; grind
      · rw [hK, M.ev3 hK, Nat.zero_add, hz 1 (by omega) (by omega), hz 2 (by omega) (by omega)]
        simp only [UInt64.toNat_zero, Semiring.natCast_zero]; grind
    rw [e1, CommSemiring.mul_comm]
    simp only [Model.ev, Model.evF, ← sumN_mul]
    apply sumN_congr; intro c hc
    rw [h3 c hc, Nat.zero_add, M.cast_mul h (by simpa using cx c hc) h0]; grind
  · obtain ⟨z, h1, h2, h3, -, h4⟩ := l1_mul_ok h s.n2 x o h.n2_size hx ho
      (fun c hc => by rw [Nat.zero_add]; exact h.n2_lt c hc) cx
    exact ⟨z, h1, h2, h3, h4⟩

/-- The second level, `K2 = 2` (three products instead of four). -/
theorem l2_mul_ok (h : s.Ok) (hK2 : s.K2 = 2) (a b o : Array UInt64) (ha : a.size = s.K1 * 2)
    (hb : b.size = s.K1 * 2) (ho : s.K1 * 2 ≤ o.size) (ca : s.Canon (s.K1 * 2) a)
    (cb : s.Canon (s.K1 * 2) b) :
    ∃ z, s.l2_mul a b o = .ok z ∧ z.size = o.size ∧ s.Canon (s.K1 * 2) z ∧
      (∀ j, s.K1 * 2 ≤ j → z[j]! = o[j]!) ∧
      ∀ M : Model s, M.ev (s.K1 * 2) z = M.ev (s.K1 * 2) a * M.ev (s.K1 * 2) b := by
  generalize hK : s.K1 = K at *
  have ca0 : s.Canon K a 0 := fun c hc => ca c (by omega)
  have ca1 : s.Canon K a K := fun c hc => by have := ca (K + c) (by omega); simpa using this
  have cb0 : s.Canon K b 0 := fun c hc => cb c (by omega)
  have cb1 : s.Canon K b K := fun c hc => by have := cb (K + c) (by omega); simpa using this
  have hz : (Array.replicate K (0 : UInt64)).size = K := by simp
  have L := l1_mul_ok h
  rw [hK] at L
  have N := n2_mul_ok h
  rw [hK] at N
  obtain ⟨t0, r0, z0, c0, -, v0⟩ := L (a.extract 0 (0 + K)) (b.extract 0 (0 + K)) (Array.replicate K 0)
    (size_ext (by omega)) (size_ext (by omega)) (by omega) (canon_extract (by omega) ca0)
    (canon_extract (by omega) cb0)
  obtain ⟨t1, r1, z1, c1, -, v1⟩ := L (a.extract K (K + K)) (b.extract K (K + K)) (Array.replicate K 0)
    (size_ext (by omega)) (size_ext (by omega)) (by omega) (canon_extract (by omega) ca1)
    (canon_extract (by omega) cb1)
  obtain ⟨sa, ra, za, wa, -⟩ := loop_put K 0 (Array.replicate K (0 : UInt64))
    (fun i => s.md.add a[i]! a[K + i]!)
    (fun i sa => do put sa i (s.md.add (← idx a i) (← idx a (K + i)))) (by omega)
    (fun c st hc hs _ => by rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add]; rfl)
  obtain ⟨sb, rb, zb, wb, -⟩ := loop_put K 0 (Array.replicate K (0 : UInt64))
    (fun i => s.md.add b[i]! b[K + i]!)
    (fun i sb => do put sb i (s.md.add (← idx b i) (← idx b (K + i)))) (by omega)
    (fun c st hc hs _ => by rw [idx_ok (by omega), idx_ok (by omega), Nat.zero_add]; rfl)
  have csa : s.Canon K sa := fun c hc => by
    rw [wa c hc]; exact add_lt h (by simpa using ca0 c hc) (ca1 c hc)
  have csb : s.Canon K sb := fun c hc => by
    rw [wb c hc]; exact add_lt h (by simpa using cb0 c hc) (cb1 c hc)
  obtain ⟨t2, r2, z2, c2, -, v2⟩ := L sa sb (Array.replicate K 0) (by omega) (by omega) (by omega) csa csb
  obtain ⟨nt, rn, zn, cn, vn⟩ := N t1 (Array.replicate K 0) (by omega) (by omega) c1
  have T0 : ∀ i, i < K → t0[i]!.toNat < s.md.p.toNat := fun i hi => by simpa using c0 i hi
  have T1 : ∀ i, i < K → t1[i]!.toNat < s.md.p.toNat := fun i hi => by simpa using c1 i hi
  have T2 : ∀ i, i < K → t2[i]!.toNat < s.md.p.toNat := fun i hi => by simpa using c2 i hi
  have TN : ∀ i, i < K → nt[i]!.toNat < s.md.p.toNat := fun i hi => by simpa using cn i hi
  -- the interleaved writes `out[i]`, `out[K1 + i]`
  obtain ⟨z, rz, zz, wlo, whi, wo⟩ := loop_inv (n := K) (s := o)
    (f := fun i out => do
      let out ← put out i (s.md.add (← idx t0 i) (← idx nt i))
      put out (K + i) (s.md.sub (s.md.sub (← idx t2 i) (← idx t0 i)) (← idx t1 i)))
    (fun i st => st.size = o.size ∧ (∀ c, c < i → st[c]! = s.md.add t0[c]! nt[c]!) ∧
      (∀ c, c < i → st[K + c]! = s.md.sub (s.md.sub t2[c]! t0[c]!) t1[c]!) ∧
      ∀ j, K * 2 ≤ j → st[j]! = o[j]!)
    ⟨rfl, fun _ hc => by omega, fun _ hc => by omega, fun _ _ => rfl⟩
    (by
      intro i st hi ⟨e, f, g, k⟩
      refine ⟨(st.setIfInBounds i (s.md.add t0[i]! nt[i]!)).setIfInBounds (K + i)
        (s.md.sub (s.md.sub t2[i]! t0[i]!) t1[i]!), ?_, by simpa using e, ?_, ?_, ?_⟩
      · rw [idx_ok (by omega), idx_ok (by omega), idx_ok (by omega), idx_ok (by omega)]
        simp [put, show i < st.size by omega, show K + i < st.size by omega]
      · intro c hc
        rw [set_other _ (by omega)]
        by_cases hci : c = i
        · subst hci; exact set_same _ (by omega)
        · rw [set_other _ (by omega)]; exact f c (by omega)
      · intro c hc
        by_cases hci : c = i
        · subst hci; exact set_same _ (by simp; omega)
        · rw [set_other _ (by omega), set_other _ (by omega)]; exact g c (by omega)
      · intro j hj; rw [set_other _ (by omega), set_other _ (by omega)]; exact k j hj)
  refine ⟨z, ?_, zz, ?_, wo, ?_⟩
  · simp only [l2_mul, hK2, hK, ite_true]
    rw [slice_ok (by omega), slice_ok (by omega), slice_ok (by omega), slice_ok (by omega)]
    simp only [ok_bind, r0, r1, ra, rb, r2, rn]
    exact rz
  · intro c hc
    rw [Nat.zero_add]
    by_cases hcK : c < K
    · rw [wlo c hcK]; exact add_lt h (T0 c hcK) (TN c hcK)
    · have := whi (c - K) (by omega)
      rw [show K + (c - K) = c by omega] at this
      rw [this]
      exact sub_lt h (sub_lt h (T2 _ (by omega)) (T0 _ (by omega))) (T1 _ (by omega))
  · intro M
    have E := M.ev_split h
    rw [hK] at E
    have Y2 := M.Y2 h hK2
    rw [hK] at Y2
    have v0 := v0 M; have v1 := v1 M; have v2 := v2 M; have vn := vn M
    rw [M.ev_extract (by omega), M.ev_extract (by omega)] at v0 v1
    have es : M.ev K sa = M.ev K a 0 + M.ev K a K := by
      simp only [Model.ev, ← M.evF_add]
      simp only [Model.evF]
      apply sumN_congr; intro c hc
      rw [wa c hc, M.cast_add h (by simpa using ca0 c hc) (ca1 c hc), Semiring.natCast_add, Nat.zero_add]
    have et : M.ev K sb = M.ev K b 0 + M.ev K b K := by
      simp only [Model.ev, ← M.evF_add]
      simp only [Model.evF]
      apply sumN_congr; intro c hc
      rw [wb c hc, M.cast_add h (by simpa using cb0 c hc) (cb1 c hc), Semiring.natCast_add, Nat.zero_add]
    have elo : M.ev K z 0 = M.ev K t0 + M.ev K nt := by
      simp only [Model.ev, ← M.evF_add]
      simp only [Model.evF]
      apply sumN_congr; intro c hc
      rw [Nat.zero_add, wlo c hc, M.cast_add h (T0 c hc) (TN c hc), Semiring.natCast_add]
    have ehi : M.ev K z K = M.ev K t2 - M.ev K t0 - M.ev K t1 := by
      simp only [Model.ev, Model.evF, ← sumN_sub]
      apply sumN_congr; intro c hc
      rw [Nat.zero_add, whi c hc, M.cast_sub h (sub_lt h (T2 c hc) (T0 c hc)) (T1 c hc),
        M.cast_sub h (T2 c hc) (T0 c hc)]
      grind
    rw [E, E, E, Nat.zero_add, elo, ehi, v2, vn, v1, v0, es, et]
    grind

theorem deg_zero : s.deg 0 = 1 := rfl
theorem deg_one : s.deg 1 = s.K1 := rfl
theorem deg_two : s.deg 2 = s.K1 * s.K2 := rfl

theorem mul_ord_ok (h : s.Ok) (th tl : Nat) (hle : tl ≤ th) (hth : th ≤ s.K2) (x y o : Array UInt64)
    (hx : x.size = s.deg th) (hy : y.size = s.deg tl) (ho : s.deg th ≤ o.size)
    (cx : s.Canon (s.deg th) x) (cy : s.Canon (s.deg tl) y) :
    ∃ z, s.mul_ord th x tl y o = .ok z ∧ z.size = o.size ∧ s.Canon (s.deg th) z ∧
      (∀ j, s.deg th ≤ j → z[j]! = o[j]!) ∧
      ∀ M : Model s, M.ev (s.deg th) z = M.ev (s.deg th) x * M.ev (s.deg tl) y := by
  have hd := h.dims
  match tl, th, hle with
  | 0, th, _ =>
    have cy0 := cy 0 (by simp [deg])
    obtain ⟨z, h1, h2, h3, h4⟩ := loop_put (s.deg th) 0 o (fun i => s.md.mul x[i]! y[0]!)
      (fun c out => do put out c (s.md.mul (← idx x c) y[0]!)) (by omega)
      (fun c st hc hs _ => by rw [idx_ok (a := x) (by omega), Nat.zero_add]; rfl)
    refine ⟨z, ?_, h2, fun c hc => by rw [h3 c hc]; exact mul_lt h _ _, fun j hj => h4 j (by omega),
      fun M => ?_⟩
    · have : s.mul_ord th x 0 y o = (do
        let k ← idx y 0
        let _ ← slice o 0 (s.deg th)
        loop (min (s.deg th) x.size) o fun c out => do put out c (s.md.mul (← idx x c) k)) := by
        unfold mul_ord; split <;> first | rfl | contradiction | omega
      rw [this, idx_ok (by rw [hy]; simp [deg]), slice_ok (by omega), hx, Nat.min_self]
      exact h1
    · rw [deg_zero, M.ev1]
      simp only [Model.ev, Model.evF, ← sumN_mul]
      apply sumN_congr; intro c hc
      rw [h3 c hc, Nat.zero_add, M.cast_mul h (by simpa using cx c hc) cy0]; grind
  | 1, 1, _ => exact l1_mul_ok h x y o hx hy ho cx cy
  | 1, 2, _ =>
    have hK2 : s.K2 = 2 := by omega
    have dx : s.deg 2 = s.K1 * 2 := by rw [deg_two, hK2]
    rw [dx] at hx ho cx ⊢
    rw [deg_one] at hy cy ⊢
    generalize hK : s.K1 = K at *
    have L := l1_mul_ok h
    rw [hK] at L
    have cx0 : s.Canon K x 0 := fun c hc => cx c (by omega)
    have cx1 : s.Canon K x K := fun c hc => by have := cx (K + c) (by omega); simpa using this
    have e00 : ∀ a : Array UInt64, a.extract (0 * K) (0 * K + K) = a.extract 0 (0 + K) := by simp
    have e11 : ∀ a : Array UInt64, a.extract (1 * K) (1 * K + K) = a.extract K (K + K) := by simp
    obtain ⟨z0, r0, s0, c0, -, v0⟩ := L (x.extract 0 (0 + K)) y (o.extract 0 (0 + K))
      (size_ext (by omega)) hy (by rw [size_ext (by omega)]; exact Nat.le_refl _) (canon_extract (by omega) cx0) cy
    rw [size_ext (by omega)] at s0
    obtain ⟨o1, p1, q1, w1, u1⟩ := splice_ok o 0 z0 (by omega)
    obtain ⟨z1, r1, s1, c1, -, v1⟩ := L (x.extract K (K + K)) y (o1.extract K (K + K))
      (size_ext (by omega)) hy (by rw [size_ext (by omega)]; exact Nat.le_refl _) (canon_extract (by omega) cx1) cy
    rw [size_ext (by omega)] at s1
    obtain ⟨o2, p2, q2, w2, u2⟩ := splice_ok o1 K z1 (by omega)
    have lo : ∀ c, c < K → o2[0 + c]! = z0[0 + c]! := fun c hc => by
      rw [u2 _ (by omega), w1 c (by omega), Nat.zero_add]
    have hi : ∀ c, c < K → o2[K + c]! = z1[0 + c]! := fun c hc => by
      rw [w2 c (by omega), Nat.zero_add]
    refine ⟨o2, ?_, by omega, ?_, ?_, ?_⟩
    · simp only [mul_ord, hK2, hK, loop, ok_bind', Nat.zero_mul, Nat.one_mul]
      rw [slice_ok (by omega), slice_ok (by omega)]
      simp only [ok_bind, r0, p1, ok_bind']
      rw [slice_ok (by omega), slice_ok (by omega)]
      simp only [ok_bind, r1, p2]
    · intro c hc
      by_cases hcK : c < K
      · rw [lo c hcK]; exact c0 c hcK
      · have := hi (c - K) (by omega)
        rw [show K + (c - K) = 0 + c by omega] at this
        rw [this]; exact c1 _ (by omega)
    · intro j hj; rw [u2 j (by omega), u1 j (by omega)]
    · intro M
      have E := M.ev_split h
      rw [hK] at E
      have v0 := v0 M; have v1 := v1 M
      rw [M.ev_extract (by omega)] at v0 v1
      rw [E, E, Nat.zero_add, M.ev_congr lo, M.ev_congr hi, v0, v1]
      grind
  | 2, 2, _ =>
    have hK2 : s.K2 = 2 := by omega
    have dx : s.deg 2 = s.K1 * 2 := by rw [deg_two, hK2]
    rw [dx] at hx ho cx hy cy ⊢
    exact l2_mul_ok h hK2 x y o hx hy ho cx cy
  | n + 3, _, _ => omega
  | 1, n + 3, _ => omega
  | 2, n + 3, _ => omega

/-- **Multiplication of two tower elements, all shapes, all level combinations.**  For operands
with words below `p`: no panic, all words of the result are below `p`, words of `out` past the
result are untouched, the old contents of `out` do not matter, and the result is the product in
every ring with `p = 0`, `X^K1 = c1`, `Y^K2 = n2(X)`. -/
theorem mul_ok (h : s.Ok) (tx ty : Nat) (htx : tx ≤ s.K2) (hty : ty ≤ s.K2) (x y o : Array UInt64)
    (hx : x.size = s.deg tx) (hy : y.size = s.deg ty) (ho : s.deg (max tx ty) ≤ o.size)
    (cx : s.Canon (s.deg tx) x) (cy : s.Canon (s.deg ty) y) :
    ∃ z, s.mul tx x ty y o = .ok z ∧ z.size = o.size ∧ s.Canon (s.deg (max tx ty)) z ∧
      (∀ j, s.deg (max tx ty) ≤ j → z[j]! = o[j]!) ∧
      ∀ M : Model s, M.ev (s.deg (max tx ty)) z = M.ev (s.deg tx) x * M.ev (s.deg ty) y := by
  unfold mul
  split
  · rename_i hle
    rw [Nat.max_eq_left hle] at ho ⊢
    exact mul_ord_ok h tx ty hle htx x y o hx hy ho cx cy
  · rename_i hle
    rw [Nat.max_eq_right (by omega)] at ho ⊢
    obtain ⟨z, h1, h2, h3, h4, h5⟩ := mul_ord_ok h ty tx (by omega) hty y x o hy hx ho cy cx
    exact ⟨z, h1, h2, h3, h4, fun M => by rw [h5 M, CommSemiring.mul_comm]⟩

end Shape
end WordField
