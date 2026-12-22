import WordField.Arith
import WordField.Loops
/-! `Modulus::inv`: extended Euclid on `i64`. -/
namespace WordField

theorem i64_range (x : Int) (h : -2 ^ 63 ≤ x) (h' : x < 2 ^ 63) : x.bmod (2 ^ 64) = x := by
  rw [Int.bmod_eq_of_le] <;> omega

/-- Loop invariant: `t0 * a = r0`, `t1 * a = r1` modulo `p`, and `r0 |t1| + r1 |t0| = p` with
opposite signs, which keeps every value inside `[-p, p]`. -/
theorem euclid_ok (p a : Int) (hp : p < 2 ^ 31) :
    ∀ (fuel : Nat) (r0 r1 t0 t1 : Int64), 0 < r0.toInt → 0 ≤ r1.toInt → r1.toInt < r0.toInt →
      r0.toInt ≤ p → r1.toInt < fuel → p ∣ t0.toInt * a - r0.toInt → p ∣ t1.toInt * a - r1.toInt →
      ((t0.toInt ≤ 0 ∧ 0 ≤ t1.toInt ∧ r0.toInt * t1.toInt - r1.toInt * t0.toInt = p) ∨
       (0 ≤ t0.toInt ∧ t1.toInt ≤ 0 ∧ r1.toInt * t0.toInt - r0.toInt * t1.toInt = p)) →
      ∃ r t, Modulus.euclid fuel r0 r1 t0 t1 = .ok (r, t) ∧ 0 < r.toInt ∧
        r.toInt = Int.gcd r0.toInt r1.toInt ∧ p ∣ t.toInt * a - r.toInt := by
  intro fuel
  induction fuel with
  | zero => intro r0 r1 t0 t1 _ h1 _ _ h; omega
  | succ fuel ih =>
    intro r0 r1 t0 t1 h0 h1 hlt hle hf d0 d1 hs
    unfold Modulus.euclid
    by_cases hz : r1 = 0
    · subst hz
      refine ⟨r0, t0, by simp, h0, ?_, d0⟩
      simp; omega
    · rw [ite_eq_left hz]
      have h1' : 0 < r1.toInt := by
        have : r1.toInt ≠ 0 := fun h => hz (Int64.toInt_inj.1 (by simpa using h))
        omega
      have hq : (r0 / r1).toInt = r0.toInt / r1.toInt := by
        rw [Int64.toInt_div, Int.tdiv_eq_ediv_of_nonneg (by omega)]
        have : 0 ≤ r0.toInt / r1.toInt := Int.ediv_nonneg (by omega) (by omega)
        have : r0.toInt / r1.toInt ≤ r0.toInt := Int.ediv_le_self _ (by omega)
        exact i64_range _ (by omega) (by omega)
      have hdiv := Int.mul_ediv_add_emod r0.toInt r1.toInt
      have hm0 := Int.emod_nonneg r0.toInt (show r1.toInt ≠ 0 by omega)
      have hm1 := Int.emod_lt_of_pos r0.toInt h1'
      have hq1 : 0 ≤ r0.toInt / r1.toInt := Int.ediv_nonneg (by omega) (by omega)
      generalize hR0 : r0.toInt = R0 at *
      generalize hR1 : r1.toInt = R1 at *
      generalize hT0 : t0.toInt = T0 at *
      generalize hT1 : t1.toInt = T1 at *
      generalize hQ : R0 / R1 = Q at *
      generalize hM : R0 % R1 = M at *
      have hQR : Q * R1 = R0 - M := by rw [Int.mul_comm]; omega
      -- the new cofactor, and its bound `R1 * |T2| <= p`
      have hinv : (T1 ≤ 0 ∧ 0 ≤ T0 - Q * T1 ∧ R1 * (T0 - Q * T1) - M * T1 = p) ∨
          (0 ≤ T1 ∧ T0 - Q * T1 ≤ 0 ∧ M * T1 - R1 * (T0 - Q * T1) = p) := by
        have e : R1 * (T0 - Q * T1) = R1 * T0 - (R0 - M) * T1 := by rw [← hQR]; grind
        rcases hs with ⟨a1, a2, a3⟩ | ⟨a1, a2, a3⟩
        · right
          have := Int.mul_nonneg hq1 a2
          exact ⟨a2, by omega, by rw [e]; grind⟩
        · left
          have := Int.mul_nonneg hq1 (show 0 ≤ -T1 by omega)
          rw [Int.mul_neg] at this
          exact ⟨a2, by omega, by rw [e]; grind⟩
      have hb : -p ≤ T0 - Q * T1 ∧ T0 - Q * T1 ≤ p := by
        rcases hinv with ⟨a1, a2, a3⟩ | ⟨a1, a2, a3⟩
        · have x1 := Int.mul_nonneg hm0 (show 0 ≤ -T1 by omega)
          have x2 := Int.mul_le_mul_of_nonneg_right (show 1 ≤ R1 by omega) a2
          rw [Int.mul_neg] at x1; omega
        · have x1 := Int.mul_nonneg hm0 a1
          have x2 := Int.mul_le_mul_of_nonneg_right (show 1 ≤ R1 by omega) (show 0 ≤ -(T0 - Q * T1) by omega)
          rw [Int.one_mul, Int.mul_neg] at x2; omega
      have ht0 : -p ≤ T0 ∧ T0 ≤ p := by
        rcases hs with ⟨a1, a2, a3⟩ | ⟨a1, a2, a3⟩
        · have x1 := Int.mul_nonneg (show 0 ≤ R0 by omega) a2
          have x2 := Int.mul_le_mul_of_nonneg_right (show 1 ≤ R1 by omega) (show 0 ≤ -T0 by omega)
          rw [Int.one_mul, Int.mul_neg] at x2; omega
        · have x1 := Int.mul_nonneg (show 0 ≤ R0 by omega) (show 0 ≤ -T1 by omega)
          have x2 := Int.mul_le_mul_of_nonneg_right (show 1 ≤ R1 by omega) a1
          rw [Int.mul_neg] at x1; omega
      have nr : (r0 - r0 / r1 * r1).toInt = M := by
        rw [Int64.toInt_sub, Int64.toInt_mul, hq, hR0, hR1, hQR, i64_range (R0 - M) (by omega) (by omega),
          i64_range _ (by omega) (by omega)]; omega
      have nt : (t0 - r0 / r1 * t1).toInt = T0 - Q * T1 := by
        rw [Int64.toInt_sub, Int64.toInt_mul, hq, hT0, hT1, i64_range (Q * T1) (by omega) (by omega),
          i64_range _ (by omega) (by omega)]
      obtain ⟨r, t, e1, e2, e3, e4⟩ := ih r1 (r0 - r0 / r1 * r1) t1 (t0 - r0 / r1 * t1)
        (by omega) (by omega) (by omega) (by omega) (by omega) (by rw [hT1, hR1]; exact d1)
        (by
          rw [nr, nt]
          have : (T0 - Q * T1) * a - M = (T0 * a - R0) - Q * (T1 * a - R1) := by
            have : M = R0 - Q * R1 := by omega
            rw [this]; grind
          rw [this]; exact Int.dvd_sub d0 (Int.dvd_mul_of_dvd_right d1))
        (by rw [nr, nt, hR1, hT1]; exact hinv)
      refine ⟨r, t, e1, e2, ?_, e4⟩
      rw [e3, nr, hR1, show M = R0 - Q * R1 by omega, Int.gcd_sub_mul_right_right, Int.gcd_comm]

/-- **`inv`** for `a < p`, `p` not assumed prime: the inverse modulo `p`, or `None` exactly when
`gcd(a, p) != 1`.  No `i64` operation overflows. -/
theorem Modulus.inv_spec {md : Modulus} (h : md.Ok) (a : UInt64) (ha : a.toNat < md.p.toNat) :
    (∃ b : UInt64, md.inv a = .ok (some b) ∧ b.toNat < md.p.toNat ∧
      b.toNat * a.toNat % md.p.toNat = 1) ∨
    (md.inv a = .ok none ∧ Nat.gcd a.toNat md.p.toNat ≠ 1) := by
  have hp := h.hi
  have hlo := h.lo
  have ci : ∀ x : UInt64, x.toNat < 2 ^ 31 → x.toInt64.toInt = x.toNat := by
    intro x hx
    rw [UInt64.toInt64, Int64.toInt, Int64.toBitVec, BitVec.toInt_eq_toNat_of_lt]
    · rfl
    · simp; omega
  have cp := ci md.p hp
  have ca := ci a (by omega)
  obtain ⟨r, t, e1, e2, e3, e4⟩ := euclid_ok (md.p.toNat : Int) (a.toNat : Int) (by omega) (md.p.toNat + 1)
    md.p.toInt64 a.toInt64 0 1 (by omega) (by omega) (by omega) (by omega) (by omega)
    (by rw [cp]; simp) (by rw [ca]; simp) (.inl ⟨by simp, by simp, by rw [cp]; simp⟩)
  rw [cp, ca, Int.gcd_natCast_natCast] at e3
  simp only [Modulus.inv, e1, ok_bind, pure_eq_ok]
  by_cases hr : r = 1
  · left
    subst hr
    refine ⟨_, by rw [ite_eq_left rfl], ?_⟩
    rw [cp]
    have b0 := Int.emod_nonneg t.toInt (show (md.p.toNat : Int) ≠ 0 by omega)
    have b1 := Int.emod_lt_of_pos t.toInt (show (0 : Int) < md.p.toNat by omega)
    generalize hB : t.toInt % (md.p.toNat : Int) = B at *
    have e : (UInt64.ofNat B.toNat).toNat = B.toNat := by
      rw [UInt64.toNat_ofNat', Nat.mod_eq_of_lt (by omega)]
    rw [e]
    refine ⟨by omega, ?_⟩
    have h1 : (1 : Int64).toInt = 1 := rfl
    rw [h1] at e4
    have h2 : (B * a.toNat) % (md.p.toNat : Int) = 1 := by
      obtain ⟨L, hL⟩ := e4
      have hd := Int.mul_ediv_add_emod t.toInt (md.p.toNat : Int)
      rw [hB] at hd
      have : B * a.toNat = 1 + md.p.toNat * (L - t.toInt / md.p.toNat * a.toNat) := by
        generalize t.toInt / (md.p.toNat : Int) = K at *
        generalize t.toInt = T at *
        rw [← hd] at hL; grind
      rw [this, Int.add_mul_emod_self_left]
      exact Int.emod_eq_of_lt (by omega) (by omega)
    have h3 : ((B.toNat * a.toNat % md.p.toNat : Nat) : Int) = 1 := by
      rw [Int.natCast_emod, Int.natCast_mul, Int.toNat_of_nonneg b0]; exact h2
    omega
  · right
    refine ⟨by rw [ite_eq_right hr], fun hg => hr ?_⟩
    rw [Nat.gcd_comm] at hg
    apply Int64.toInt_inj.1
    rw [e3, hg]; rfl

end WordField
