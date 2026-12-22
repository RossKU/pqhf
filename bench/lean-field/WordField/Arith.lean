import WordField.Defs
/-! Targets 1 and 2: `red`, `red_wide`, `add`, `sub`, `mul` on machine words. -/
namespace WordField

theorem lo64_toNat (x : BitVec 128) : (lo64 x).toNat = x.toNat % 2 ^ 64 := by
  simp [lo64]

theorem u128_toNat (x : UInt64) : (u128 x).toNat = x.toNat := by
  have := x.toNat_lt
  simp [u128]; omega

theorem two64 : ((1#128 <<< 64 : BitVec 128)).toNat = 2 ^ 64 := by decide

/-- What `SmallP::new` and `Word::recognize` establish: the constants belong to `p`. -/
structure Modulus.Ok (md : Modulus) : Prop where
  lo : 2 ^ 24 < md.p.toNat
  hi : md.p.toNat < 2 ^ 31
  hm : md.m.toNat = 2 ^ 64 / md.p.toNat
  hr : md.r64.toNat = 2 ^ 64 % md.p.toNat

/-- The constant `m` computed by `SmallP::new` is `floor(2^64 / p)`, for `2 <= p <= 2^32`. -/
theorem Modulus.new_m (p : UInt64) (h2 : 2 ≤ p.toNat) (h : p.toNat ≤ 2 ^ 32) :
    (Modulus.new p).m.toNat = 2 ^ 64 / p.toNat := by
  have hp : p ≤ 4294967296 := by rw [UInt64.le_iff_toNat_le]; simpa using h
  have : 2 ^ 64 / p.toNat ≤ 2 ^ 64 / 2 := Nat.div_le_div_left h2 (by omega)
  simp only [Modulus.new, ite_eq_left hp, lo64_toNat, BitVec.toNat_udiv, u128_toNat, two64]
  exact Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt this (by decide))

theorem Modulus.new_ok (p : UInt64) (lo : 2 ^ 24 < p.toNat) (hi : p.toNat < 2 ^ 31) :
    (Modulus.new p).Ok where
  lo := lo
  hi := hi
  hm := Modulus.new_m p (by omega) (by omega)
  hr := by
    have : 2 ^ 64 % p.toNat < p.toNat := Nat.mod_lt _ (by omega)
    simp only [Modulus.new, lo64_toNat, BitVec.toNat_umod, u128_toNat, two64]
    omega

/-- The quotient estimate is `x / p` or `x / p - 1`. -/
theorem barrett (x p : Nat) (hx : x < 2 ^ 64) (hp : 0 < p) :
    x * (2 ^ 64 / p) / 2 ^ 64 * p ≤ x ∧ x < (x * (2 ^ 64 / p) / 2 ^ 64 + 2) * p := by
  generalize hW : 2 ^ 64 = W at *
  have hWp : 0 < W := by omega
  generalize hm : W / p = m
  have hd : p * m + W % p = W := by rw [← hm]; exact Nat.div_add_mod W p
  have he : W % p < p := Nat.mod_lt _ hp
  generalize W % p = e at *
  generalize hq : x * m / W = q
  have h1 : q * W ≤ x * m := by rw [← hq]; exact Nat.div_mul_le_self _ _
  have h2 : x * m < (q + 1) * W := by
    rw [← hq]; have := Nat.lt_div_mul_add hWp (a := x * m); rw [Nat.add_mul]; omega
  constructor
  · apply Nat.le_of_mul_le_mul_right (c := W) _ hWp
    calc q * p * W = q * W * p := by ac_rfl
      _ ≤ x * m * p := Nat.mul_le_mul_right _ h1
      _ = x * (p * m) := by ac_rfl
      _ ≤ x * W := Nat.mul_le_mul_left _ (by omega)
  · apply Nat.lt_of_mul_lt_mul_right (a := W)
    calc x * W = x * m * p + x * e := by rw [← hd, Nat.mul_add]; ac_rfl
      _ ≤ x * m * p + W * p := by
          have : x * e ≤ W * p := Nat.mul_le_mul (by omega) (by omega)
          omega
      _ < (q + 1) * W * p + W * p := by
          have := Nat.mul_lt_mul_of_pos_right h2 hp; omega
      _ = (q + 2) * p * W := by grind

/-- `red` for every `u64` input.  Stated for all `2 <= p <= 2^63` with `m = floor(2^64/p)`. -/
theorem Modulus.red_general (md : Modulus) (h2 : 2 ≤ md.p.toNat) (hp : md.p.toNat ≤ 2 ^ 63)
    (hm : md.m.toNat = 2 ^ 64 / md.p.toNat) (x : UInt64) :
    (md.red x).toNat = x.toNat % md.p.toNat := by
  have hx := x.toNat_lt
  have hb := barrett x.toNat md.p.toNat hx (by omega)
  have hq : (lo64 ((u128 x * u128 md.m) >>> 64)).toNat = x.toNat * (2 ^ 64 / md.p.toNat) / 2 ^ 64 := by
    have hm' := md.m.toNat_lt
    have : x.toNat * md.m.toNat < 2 ^ 64 * 2 ^ 64 := Nat.mul_lt_mul'' hx hm'
    have h3 : x.toNat * md.m.toNat / 2 ^ 64 < 2 ^ 64 := Nat.div_lt_of_lt_mul this
    rw [lo64_toNat, BitVec.toNat_ushiftRight, BitVec.toNat_mul, u128_toNat, u128_toNat,
      Nat.shiftRight_eq_div_pow, Nat.mod_eq_of_lt (by omega : x.toNat * md.m.toNat < 2 ^ 128),
      Nat.mod_eq_of_lt h3, hm]
  simp only [Modulus.red]
  generalize lo64 ((u128 x * u128 md.m) >>> 64) = q at *
  rw [← hq] at hb
  have hr : (x - q * md.p).toNat = x.toNat - q.toNat * md.p.toNat := by
    rw [UInt64.toNat_sub, UInt64.toNat_mul]; omega
  have hlt : x.toNat - q.toNat * md.p.toNat < 2 * md.p.toNat := by
    have := hb.2; rw [Nat.add_mul] at this; omega
  have hmod : x.toNat % md.p.toNat = (x.toNat - q.toNat * md.p.toNat) % md.p.toNat := by
    rw [← Nat.sub_mul_mod (k := q.toNat) (by rw [Nat.mul_comm]; exact hb.1), Nat.mul_comm]
  rw [hmod, ← hr] at *
  generalize x - q * md.p = r at *
  split
  · rename_i h
    rw [ge_iff_le, UInt64.le_iff_toNat_le] at h
    rw [UInt64.toNat_sub, Nat.mod_eq_sub_mod h, Nat.mod_eq_of_lt (a := r.toNat - _) (by omega)]
    have := r.toNat_lt; omega
  · rename_i h
    rw [ge_iff_le, UInt64.le_iff_toNat_le] at h
    rw [Nat.mod_eq_of_lt (by omega)]

variable {md : Modulus} (h : md.Ok)
include h

theorem Modulus.Ok.pos : 0 < md.p.toNat := by have := h.lo; omega

/-- Target 1.  `red x = x mod p` for every `x : u64`. -/
theorem Modulus.red_spec (x : UInt64) : (md.red x).toNat = x.toNat % md.p.toNat :=
  md.red_general (by have := h.lo; omega) (by have := h.hi; omega) h.hm x

theorem Modulus.red_lt (x : UInt64) : (md.red x).toNat < md.p.toNat := by
  rw [Modulus.red_spec h]; exact Nat.mod_lt _ h.pos

/-- Target 2.  `red_wide x = x mod p` for every `x : u128`. -/
theorem Modulus.red_wide_spec (x : BitVec 128) :
    (md.red_wide x).toNat = x.toNat % md.p.toNat := by
  have hx := x.isLt
  have hp := h.pos
  have hhi := h.hi
  simp only [Modulus.red_wide]
  rw [Modulus.red_spec h, UInt64.toNat_add, UInt64.toNat_mul, Modulus.red_spec h, Modulus.red_spec h,
    lo64_toNat, lo64_toNat, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow, h.hr,
    Nat.mod_eq_of_lt (by omega : x.toNat / 2 ^ 64 < 2 ^ 64)]
  have a1 : x.toNat / 2 ^ 64 % md.p.toNat < 2 ^ 31 := Nat.lt_trans (Nat.mod_lt _ hp) hhi
  have a2 : 2 ^ 64 % md.p.toNat < 2 ^ 31 := Nat.lt_trans (Nat.mod_lt _ hp) hhi
  have a3 : x.toNat % 2 ^ 64 % md.p.toNat < 2 ^ 31 := Nat.lt_trans (Nat.mod_lt _ hp) hhi
  have a4 := Nat.mul_lt_mul'' a1 a2
  rw [Nat.mod_eq_of_lt (a := _ * _) (by omega), Nat.mod_eq_of_lt (b := 2 ^ 64) (by omega)]
  rw [Nat.add_mod, ← Nat.mul_mod, Nat.mod_mod, ← Nat.add_mod]
  congr 1
  omega

/-- `mul` for operands with a product below 2^64, in particular for operands below `p`. -/
theorem Modulus.mul_spec (a b : UInt64) (hab : a.toNat * b.toNat < 2 ^ 64) :
    (md.mul a b).toNat = a.toNat * b.toNat % md.p.toNat := by
  rw [Modulus.mul, Modulus.red_spec h, UInt64.toNat_mul, Nat.mod_eq_of_lt hab]

theorem Modulus.add_spec (a b : UInt64) (ha : a.toNat < md.p.toNat) (hb : b.toNat < md.p.toNat) :
    (md.add a b).toNat = (a.toNat + b.toNat) % md.p.toNat := by
  have := h.hi
  have hs : (a + b).toNat = a.toNat + b.toNat := by rw [UInt64.toNat_add]; omega
  simp only [Modulus.add, ge_iff_le, UInt64.le_iff_toNat_le, hs]
  split
  · rename_i hc
    rw [Nat.mod_eq_sub_mod hc, Nat.mod_eq_of_lt (by omega), UInt64.toNat_sub, hs]; omega
  · rw [Nat.mod_eq_of_lt (by omega), hs]

theorem Modulus.sub_spec (a b : UInt64) (ha : a.toNat < md.p.toNat) (hb : b.toNat < md.p.toNat) :
    (md.sub a b).toNat = (a.toNat + (md.p.toNat - b.toNat)) % md.p.toNat := by
  have := h.hi
  simp only [Modulus.sub, ge_iff_le, UInt64.le_iff_toNat_le]
  split
  · rename_i hc
    rw [show a.toNat + (md.p.toNat - b.toNat) = a.toNat - b.toNat + md.p.toNat by omega,
      Nat.add_mod_right, Nat.mod_eq_of_lt (by omega), UInt64.toNat_sub]; omega
  · rw [Nat.mod_eq_of_lt (by omega), UInt64.toNat_sub, UInt64.toNat_add]; omega

end WordField
