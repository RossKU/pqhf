import WordField.Generic.Vec
import WordField.Generic.BytesDefs
/-! Byte formats: the accepted byte strings are exactly the canonical encodings, and `Tower::new`
establishes the hypothesis `Tower.Ok` of all theorems. -/
namespace WordField.Generic
open Lean.Grind
attribute [local instance] Semiring.natCast

/-! ### Little-endian numbers -/

theorem leVal_lt (l : List UInt8) : leVal l < 256 ^ l.length := by
  induction l with
  | nil => simp [leVal]
  | cons b l ih =>
    have := b.toNat_lt
    simp only [leVal, List.length_cons, Nat.pow_succ]; omega

theorem leBytes_length (n v : Nat) : (leBytes n v).length = n := by
  induction n generalizing v with
  | zero => rfl
  | succ n ih => simp [leBytes, ih]

theorem leVal_leBytes (n v : Nat) (h : v < 256 ^ n) : leVal (leBytes n v) = v := by
  induction n generalizing v with
  | zero => simp at h; subst h; rfl
  | succ n ih =>
    simp only [leBytes, leVal]
    rw [ih (v / 256) (by rw [Nat.pow_succ] at h; exact Nat.div_lt_of_lt_mul (by omega)),
      UInt8.toNat_ofNat', Nat.mod_eq_of_lt (by omega : v % 256 < 2 ^ 8)]
    omega

theorem leBytes_leVal (l : List UInt8) : leBytes l.length (leVal l) = l := by
  induction l with
  | nil => rfl
  | cons b l ih =>
    have := b.toNat_lt
    simp only [List.length_cons, leBytes, leVal]
    rw [show (b.toNat + 256 * leVal l) / 256 = leVal l by omega,
      show (b.toNat + 256 * leVal l) % 256 = b.toNat by omega, ih]
    simp

theorem leVal_zeros (l : List UInt8) (k : Nat) : leVal (l ++ List.replicate k 0) = leVal l := by
  induction l with
  | nil =>
    induction k with
    | zero => rfl
    | succ k ih => simp only [List.nil_append] at ih ⊢; simp [List.replicate_succ, leVal, ih]
  | cons b l ih => simp only [List.cons_append, leVal, ih]

theorem leBytes_take (n m v : Nat) (h : m ≤ n) : (leBytes n v).take m = leBytes m v := by
  induction n generalizing v m with
  | zero => rw [show m = 0 by omega]; rfl
  | succ n ih =>
    cases m with
    | zero => rfl
    | succ m => simp only [leBytes, List.take_succ_cons]; rw [ih m _ (by omega)]

theorem leBytes_pad (n k v : Nat) (h : v < 256 ^ n) : leBytes n v ++ List.replicate k 0 = leBytes (n + k) v := by
  have e : leVal (leBytes n v ++ List.replicate k 0) = v := by rw [leVal_zeros, leVal_leBytes n v h]
  have l : (leBytes n v ++ List.replicate k 0).length = n + k := by simp [leBytes_length]
  have := leBytes_leVal (leBytes n v ++ List.replicate k 0)
  rw [l, e] at this; exact this.symm

/-! ### Width -/

theorem width_ge (p : Nat) (h : 2 ≤ p) : 0 < widthOf p ∧ p ≤ 256 ^ widthOf p := by
  unfold widthOf
  rw [ite_eq_right (by omega)]
  generalize hw : max 1 (((p - 1).log2 + 1 + 7) / 8) = w
  refine ⟨by omega, ?_⟩
  have a : p - 1 < 2 ^ ((p - 1).log2 + 1) := Nat.lt_log2_self
  have b : 2 ^ ((p - 1).log2 + 1) ≤ 2 ^ (8 * w) := Nat.pow_le_pow_right (by omega) (by omega)
  rw [show 256 = 2 ^ 8 from rfl, ← Nat.pow_mul]; omega

theorem width_le8 (p : UInt64) : widthOf p.toNat ≤ 8 := by
  unfold widthOf
  split
  · omega
  · rename_i h
    have a : (p.toNat - 1).log2 < 64 := (Nat.log2_lt h).2 (by have := p.toNat_lt; omega)
    omega

theorem widthOf_mono {a b : Nat} (h : a ≤ b) : widthOf a ≤ widthOf b := by
  unfold widthOf
  by_cases ha : a - 1 = 0
  · rw [ite_eq_left ha]; omega
  · rw [ite_eq_right ha, ite_eq_right (by omega)]
    have : (a - 1).log2 ≤ (b - 1).log2 := (Nat.le_log2 (by omega)).2 (Nat.le_trans (Nat.log2_self_le ha) (by omega))
    omega

/-! ### One element -/

/-- The format of one base element is exact: a string of `width` bytes is accepted iff it is the
encoding of a valid element. -/
structure Codec.Ok {E : Type} (C : Codec E) (B : Base E) : Prop where
  pos : 0 < C.width
  len : ∀ e, B.valid e = true → (C.encode e).length = C.width
  dec : ∀ b, b.length = C.width → ∀ e, C.decode b = some e ↔ B.valid e = true ∧ C.encode e = b

theorem smallDecode_eq (p : UInt64) (b : List UInt8) (h : b.length ≤ 8) :
    smallDecode p b = if leVal b < p.toNat then some (UInt64.ofNat (leVal b)) else none := by
  have l := leVal_lt b
  have : 256 ^ b.length ≤ 256 ^ 8 := Nat.pow_le_pow_right (by omega) h
  have e : (UInt64.ofNat (leVal b)).toNat = leVal b := by
    rw [UInt64.toNat_ofNat']; exact Nat.mod_eq_of_lt (by omega)
  unfold smallDecode
  split
  · simp only [UInt64.lt_iff_toNat_lt, e]
  · simp only [leVal_zeros, UInt64.lt_iff_toNat_lt, e]

theorem smallCodec_ok (p : UInt64) (h2 : 2 ≤ p.toNat) (B : Base UInt64) (hv : ∀ v, B.valid v = decide (v < p)) :
    (smallCodec p).Ok B := by
  obtain ⟨w0, w1⟩ := width_ge p.toNat h2
  have w8 := width_le8 p
  refine ⟨w0, fun e _ => ?_, fun b hb e => ?_⟩
  · simp only [smallCodec, List.length_take, leBytes_length]; omega
  · simp only [smallCodec] at hb ⊢
    rw [smallDecode_eq p b (by omega), hv, leBytes_take 8 _ _ w8]
    simp only [decide_eq_true_eq, UInt64.lt_iff_toNat_lt]
    constructor
    · intro h
      split at h
      · rename_i hl
        simp only [Option.some.injEq] at h
        have e' : e.toNat = leVal b := by
          rw [← h, UInt64.toNat_ofNat']; exact Nat.mod_eq_of_lt (by have := p.toNat_lt; omega)
        exact ⟨by omega, by rw [e', ← hb]; exact leBytes_leVal b⟩
      · simp at h
    · rintro ⟨hl, rfl⟩
      rw [leVal_leBytes _ _ (by omega), ite_eq_left hl]; simp

theorem bigCodec_ok (p : Nat) (h2 : 2 ≤ p) : (bigCodec p).Ok (bigP p) := by
  obtain ⟨w0, w1⟩ := width_ge p h2
  have enc : ∀ e, e < p → (bigCodec p).encode e = leBytes (widthOf p) e := by
    intro e he
    have m : widthOf (e + 1) ≤ widthOf p := widthOf_mono (by omega)
    have k : max 1 (widthOf (e + 1)) ≤ widthOf p := by omega
    have lt : e < 256 ^ max 1 (widthOf (e + 1)) := by
      by_cases h0 : e = 0
      · subst h0; exact Nat.pow_pos (by omega)
      · have := (width_ge (e + 1) (by omega)).2
        have := Nat.pow_le_pow_right (n := 256) (by omega) (Nat.le_max_right 1 (widthOf (e + 1))); omega
    simp only [bigCodec, leBytes_length]
    rw [List.take_of_length_le (by rw [leBytes_length]; exact k), leBytes_pad _ _ _ lt]
    congr 1; omega
  refine ⟨w0, fun e he => ?_, fun b hb e => ?_⟩
  · rw [enc e (by simpa [bigP] using he), leBytes_length]; rfl
  · have hb : b.length = widthOf p := hb
    show (if leVal b < p then some (leVal b) else none) = some e ↔ decide (e < p) = true ∧ _
    simp only [decide_eq_true_eq]
    constructor
    · intro h
      split at h
      · rename_i hl
        simp only [Option.some.injEq] at h; subst h
        exact ⟨hl, by rw [enc _ hl, ← hb]; exact leBytes_leVal b⟩
      · simp at h
    · rintro ⟨hl, h⟩
      rw [enc e hl] at h
      rw [← h, leVal_leBytes _ _ (by omega), ite_eq_left hl]

/-- `reduce` on a chunk of any length: the little-endian integer modulo `p`. -/
theorem smallReduce_spec (p : UInt64) (h2 : 2 ≤ p.toNat) (b : List UInt8) :
    (smallReduce p b).toNat = leVal b % p.toNat := by
  have hm := Nat.mod_lt (leVal b) (show 0 < p.toNat by omega)
  have hp := p.toNat_lt
  unfold smallReduce
  split
  · rename_i h
    have l := leVal_lt b
    have : 256 ^ b.length ≤ 256 ^ 16 := Nat.pow_le_pow_right (by omega) h
    rw [lo64_toNat, BitVec.toNat_umod, BitVec.toNat_ofNat, u128_toNat, leVal_zeros,
      Nat.mod_eq_of_lt (a := leVal b) (by omega), Nat.mod_eq_of_lt (by omega)]
  · rw [UInt64.toNat_ofNat', Nat.mod_eq_of_lt (by omega)]

/-! ### Vectors of elements, base not packed -/
section
variable {E : Type} [Inhabited E] {B : Base E} {C : Codec E}

omit [Inhabited E] in
theorem mapM_chunks (hC : C.Ok B) (k : Nat) : ∀ (b : List UInt8) (l : List E), b.length = k * C.width →
    ((chunks C.width b).mapM C.decode = some l ↔
      l.length = k ∧ (∀ e ∈ l, B.valid e = true) ∧ l.flatMap C.encode = b) := by
  have wp := hC.pos
  induction k with
  | zero =>
    intro b l hb
    have : b = [] := List.length_eq_zero_iff.1 (by omega)
    subst this
    rw [chunks, dite_eq_left (.inr rfl)]
    simp only [List.mapM_nil, Option.pure_def, Option.some.injEq]
    constructor
    · rintro rfl; simp
    · rintro ⟨h, -⟩; exact (List.length_eq_zero_iff.1 h).symm
  | succ k ih =>
    intro b l hb
    rw [Nat.add_mul, Nat.one_mul] at hb
    have hne : ¬ (C.width = 0 ∨ b = []) := by
      rintro (h | h)
      · omega
      · subst h; simp at hb; omega
    have h1 : (b.take C.width).length = C.width := by rw [List.length_take]; omega
    have h2 : (b.drop C.width).length = k * C.width := by rw [List.length_drop]; omega
    rw [chunks, dite_eq_right hne]
    simp only [List.mapM_cons, Option.pure_def, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq]
    constructor
    · rintro ⟨e, he, l', hl', rfl⟩
      obtain ⟨a1, a2⟩ := (hC.dec _ h1 e).1 he
      obtain ⟨b1, b2, b3⟩ := (ih _ l' h2).1 hl'
      refine ⟨by simp [b1], ?_, by rw [List.flatMap_cons, a2, b3, List.take_append_drop]⟩
      intro x hx
      rcases List.mem_cons.1 hx with rfl | hx
      · exact a1
      · exact b2 x hx
    · rintro ⟨a, v, f⟩
      cases l with
      | nil => simp at a
      | cons e l' =>
        rw [List.flatMap_cons] at f
        have le := hC.len e (v e (by simp))
        have t1 : b.take C.width = C.encode e := by rw [← f, ← le]; exact List.take_left ..
        have t2 : b.drop C.width = l'.flatMap C.encode := by rw [← f, ← le]; exact List.drop_left ..
        exact ⟨e, (hC.dec _ h1 e).2 ⟨v e (by simp), t1.symm⟩, l',
          (ih _ l' h2).2 ⟨by simpa using a, fun x hx => v x (by simp [hx]), t2.symm⟩, rfl⟩

theorem allValid_iff (l : List E) : (∀ e ∈ l, B.valid e = true) ↔ AllValid B l.toArray := by
  constructor
  · intro h c hc
    rw [getElem!_pos _ c hc]
    exact h _ (by rw [List.getElem_toArray]; exact List.getElem_mem _)
  · intro h e he
    obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.1 he
    have := h i (by simpa using hi)
    rwa [getElem!_pos _ i (by simpa using hi), List.getElem_toArray] at this

omit [Inhabited E] in
theorem encode_length (hC : C.Ok B) (l : List E) (h : ∀ e ∈ l, B.valid e = true) :
    (l.flatMap C.encode).length = l.length * C.width := by
  induction l with
  | nil => simp
  | cons e l ih =>
    rw [List.flatMap_cons, List.length_append, hC.len e (h e (by simp)), ih fun x hx => h x (by simp [hx]),
      List.length_cons, Nat.add_mul]; omega

variable [DecidableEq E] {R : Type} [CommRing R] {T : Tower E} {φ : E → R}

/-- **`Tower::decode`, base not packed**: a byte string of `n` elements decodes to `a` iff `a` consists
of `n` valid elements and its encoding is that string.  So canonical representatives are accepted,
nothing else is, and `encode (decode b) = b`, `decode (encode a) = a`. -/
theorem decode_iff (hC : C.Ok T.base) (hp : C.packed = false) {n : Nat} (b : List UInt8) (hb : b.length = n * C.width)
    (d : Nat) (a : Array E) :
    T.decode C b d = .ok a ↔ a.size = n ∧ AllValid T.base a ∧ T.encode C a = b := by
  have key := mapM_chunks hC n b a.toList hb
  rw [allValid_iff] at key
  simp only [Array.length_toList] at key
  unfold Tower.decode Tower.encode
  simp only [hp, Bool.false_eq_true, ite_false]
  rw [← key]
  cases (chunks C.width b).mapM C.decode with
  | none => simp
  | some l =>
    simp only [Except.ok.injEq, Option.some.injEq]
    constructor
    · rintro rfl; rfl
    · rintro rfl; rfl

omit [Inhabited E] [DecidableEq E] in
theorem levelB_spec (hp : C.packed = false) (len : Nat) :
    (∃ t, T.levelB C len = .ok t ∧ t ≤ T.levels.size ∧ len = T.degree t * C.width) ∨
    (T.levelB C len = .error .fail ∧ ¬ ∃ t, t ≤ T.levels.size ∧ len = T.degree t * C.width) := by
  have key : ∀ n, n ≤ T.levels.size + 1 →
      (∃ t, (List.range n).foldl (fun found t => if T.bytes C (T.degree t) = len then some t else found) none = some t ∧
        t < n ∧ len = T.degree t * C.width) ∨
      ((List.range n).foldl (fun found t => if T.bytes C (T.degree t) = len then some t else found) none = none ∧
        ¬ ∃ t, t < n ∧ len = T.degree t * C.width) := by
    intro n hn
    induction n with
    | zero => exact .inr ⟨rfl, fun ⟨t, ht, _⟩ => by omega⟩
    | succ n ih =>
      rw [List.range_succ, List.foldl_append]
      have hbt : T.bytes C (T.degree n) = T.degree n * C.width := by simp [Tower.bytes, hp]
      simp only [List.foldl_cons, List.foldl_nil, hbt]
      split
      · rename_i e; exact .inl ⟨n, rfl, by omega, e.symm⟩
      · rename_i e
        rcases ih (by omega) with ⟨t, a, b, c⟩ | ⟨a, b⟩
        · exact .inl ⟨t, a, by omega, c⟩
        · refine .inr ⟨a, fun ⟨t, ht, e'⟩ => ?_⟩
          by_cases htn : t = n
          · subst htn; exact e e'.symm
          · exact b ⟨t, by omega, e'⟩
  unfold Tower.levelB
  rcases key _ (Nat.le_refl _) with ⟨t, a, b, c⟩ | ⟨a, b⟩
  · exact .inl ⟨t, by rw [a], by omega, c⟩
  · exact .inr ⟨by rw [a], fun ⟨t, ht, e⟩ => b ⟨t, by omega, e⟩⟩

/-- **Operand parsing from bytes, all byte strings** (base not packed): `decode_flat b n` returns
`(t, a)` where `a` holds `n` canonical elements of level `t` and `b` is its encoding, or it returns an
error and `b` is not the encoding of any such vector. -/
theorem decode_flatB_spec (h : T.Ok φ) (hC : C.Ok T.base) (hp : C.packed = false) (b : List UInt8) (n : Nat) :
    (∃ t a, T.decode_flatB C b n = .ok (t, a) ∧ VecE T t a n ∧ T.encode C a = b) ∨
    (T.decode_flatB C b n = .error .fail ∧ ¬ ∃ t a, VecE T t a n ∧ T.encode C a = b) := by
  have enc : ∀ a : Array E, T.encode C a = a.toList.flatMap C.encode := fun a => by simp [Tower.encode, hp]
  have lenE : ∀ {t a}, VecE T t a n → T.encode C a = b → b.length = n * (T.degree t * C.width) := by
    intro t a v e
    rw [← e, enc, encode_length hC _ ((allValid_iff _).2 v.valid), Array.length_toList, v.size, Nat.mul_assoc]
  unfold Tower.decode_flatB
  by_cases h1 : n = 0 ∨ b.length % n ≠ 0
  · refine .inr ⟨by rw [ite_eq_left h1]; rfl, ?_⟩
    rintro ⟨t, a, v, e⟩
    have := v.pos
    rcases h1 with h1 | h1
    · omega
    · exact h1 (by rw [lenE v e]; exact Nat.mul_mod_right _ _)
  · rw [ite_eq_right h1]
    have hn : 0 < n := by omega
    have he : n * (b.length / n) = b.length := by have := Nat.div_add_mod b.length n; omega
    rcases levelB_spec (T := T) hp (b.length / n) with ⟨t, e1, ht, e2⟩ | ⟨e1, hno⟩
    rotate_left
    · refine .inr ⟨by simp only [e1]; rfl, ?_⟩
      rintro ⟨t, a, v, e⟩
      exact hno ⟨t, v.lvl, by rw [lenE v e]; exact Nat.mul_div_cancel_left _ hn⟩
    have hb : b.length = n * T.degree t * C.width := by rw [Nat.mul_assoc, ← e2, he]
    simp only [e1, ok_bind]
    cases hd : (chunks C.width b).mapM C.decode with
    | some l =>
      obtain ⟨a1, a2, a3⟩ := (mapM_chunks hC _ b l hb).1 hd
      exact .inl ⟨t, l.toArray, rfl, ⟨ht, hn, by simpa using a1, (allValid_iff l).1 a2⟩, by rw [enc]; exact a3⟩
    | none =>
      refine .inr ⟨rfl, ?_⟩
      rintro ⟨t', a, v, e⟩
      have : t' = t := degree_inj h v.lvl ht (by
        have := lenE v e
        rw [hb, Nat.mul_assoc] at this
        exact (Nat.eq_of_mul_eq_mul_right hC.pos (Nat.eq_of_mul_eq_mul_left hn this)).symm)
      subst this
      have := (mapM_chunks hC _ b a.toList hb).2
        ⟨by rw [Array.length_toList]; exact v.size, (allValid_iff _).2 v.valid, by rw [← enc]; exact e⟩
      rw [hd] at this; simp at this

/-! ### Packed bits, `p = 2` -/

theorem bitAt_eq (b : List UInt8) (i : Nat) : bitAt b i = b[i / 8]!.toNat.testBit (i % 8) := by
  have hk : i % 8 < 8 := Nat.mod_lt _ (by omega)
  unfold bitAt
  generalize b[i / 8]! = x
  generalize i % 8 = k at hk
  have e : ((x >>> UInt8.ofNat k) &&& 1).toNat = x.toNat / 2 ^ k % 2 := by
    rw [UInt8.toNat_and, UInt8.toNat_shiftRight, UInt8.toNat_ofNat', Nat.mod_eq_of_lt (by omega : k < 2 ^ 8),
      Nat.mod_eq_of_lt hk, Nat.shiftRight_eq_div_pow]
    exact Nat.and_two_pow_sub_one_eq_mod _ 1
  rw [Nat.testBit_eq_decide_div_mod_eq, Bool.eq_iff_iff, beq_iff_eq, ← UInt8.toNat_inj, e]
  simp

theorem set_bit (x : UInt8) {j k : Nat} (hj : j < 8) (hk : k < 8) :
    (x ||| (1 <<< UInt8.ofNat k)).toNat.testBit j = (x.toNat.testBit j || decide (k = j)) := by
  rw [UInt8.toNat_or, UInt8.toNat_shiftLeft, UInt8.toNat_ofNat', Nat.mod_eq_of_lt (by omega : k < 2 ^ 8),
    Nat.mod_eq_of_lt hk, Nat.testBit_or, Nat.testBit_mod_two_pow]
  have : (1 : UInt8).toNat = 1 := rfl
  rw [this, Nat.one_shiftLeft, Nat.testBit_two_pow]
  simp [hj]

theorem bits_ext {a b : List UInt8} (hl : a.length = b.length)
    (h : ∀ i, i < a.length * 8 → bitAt a i = bitAt b i) : a = b := by
  apply List.ext_getElem hl
  intro n h1 h2
  rw [← UInt8.toNat_inj]
  apply Nat.eq_of_testBit_eq
  intro j
  by_cases hj : j < 8
  · have := h (n * 8 + j) (by omega)
    rw [bitAt_eq, bitAt_eq, show (n * 8 + j) / 8 = n by omega, show (n * 8 + j) % 8 = j by omega,
      getElem!_pos a n h1, getElem!_pos b n h2] at this
    exact this
  · have big : ∀ x : UInt8, x.toNat.testBit j = false := fun x => by
      apply Nat.testBit_lt_two_pow
      have := x.toNat_lt
      exact Nat.lt_of_lt_of_le this (Nat.pow_le_pow_right (by omega) (by omega))
    rw [big, big]

theorem encode_packed_bits (hp : C.packed = true) (a : Array E) :
    (T.encode C a).length = (a.size + 7) / 8 ∧
    ∀ i, i < (a.size + 7) / 8 * 8 → bitAt (T.encode C a) i = (decide (i < a.size) && decide (a[i]! ≠ T.base.zero)) := by
  unfold Tower.encode
  simp only [hp, ite_true]
  have key : ∀ n, n ≤ a.size →
      let l := (List.range n).foldl (fun bytes i =>
        if a[i]! ≠ T.base.zero then bytes.set (i / 8) (bytes[i / 8]! ||| (1 <<< UInt8.ofNat (i % 8))) else bytes)
        (List.replicate ((a.size + 7) / 8) (0 : UInt8))
      l.length = (a.size + 7) / 8 ∧ ∀ i, i < (a.size + 7) / 8 * 8 →
        bitAt l i = (decide (i < n) && decide (a[i]! ≠ T.base.zero)) := by
    intro n hn
    induction n with
    | zero =>
      refine ⟨by simp, fun i hi => ?_⟩
      simp only [List.range_zero, List.foldl_nil]
      rw [bitAt_eq, getElem!_pos _ _ (by rw [List.length_replicate]; omega), List.getElem_replicate]
      simp
    | succ n ih =>
      obtain ⟨h1, h2⟩ := ih (by omega)
      simp only [List.range_succ, List.foldl_append, List.foldl_cons, List.foldl_nil]
      generalize (List.range n).foldl _ _ = l at *
      by_cases hz : a[n]! ≠ T.base.zero
      · rw [ite_eq_left hz]
        refine ⟨by simpa using h1, fun i hi => ?_⟩
        have hb := h2 i hi
        rw [bitAt_eq] at hb ⊢
        have hn8 : n / 8 < l.length := by omega
        by_cases hq : n / 8 = i / 8
        · rw [← hq] at hb ⊢
          rw [getElem!_pos _ _ (by simpa using hn8), List.getElem_set_self,
            set_bit _ (Nat.mod_lt _ (by omega)) (Nat.mod_lt _ (by omega)), hb]
          by_cases hin : i = n
          · subst hin; simp [hz]
          · have : ¬ n % 8 = i % 8 := by omega
            simp only [this, decide_false, Bool.or_false]
            congr 1; exact decide_eq_decide.2 (by omega)
        · rw [getElem!_pos _ _ (by rw [List.length_set]; omega), List.getElem_set_ne hq,
            ← getElem!_pos l (i / 8) (by omega), hb]
          congr 1; exact decide_eq_decide.2 (by omega)
      · rw [ite_eq_right hz]
        refine ⟨h1, fun i hi => ?_⟩
        rw [h2 i hi]
        by_cases hin : i = n
        · subst hin; simp [Decidable.not_not.1 hz]
        · congr 1; exact decide_eq_decide.2 (by omega)
  exact key a.size (Nat.le_refl _)

/-- **`Tower::decode`, packed base (`p = 2`)**: as `decode_iff`, for strings of `ceil(d / 8)` bytes. -/
theorem decode_packed_iff (hp : C.packed = true) (h10 : T.base.one ≠ T.base.zero)
    (hv : ∀ v, T.base.valid v = true ↔ v = T.base.zero ∨ v = T.base.one) {d : Nat} (b : List UInt8)
    (hb : b.length = (d + 7) / 8) (a : Array E) :
    T.decode C b d = .ok a ↔ a.size = d ∧ AllValid T.base a ∧ T.encode C a = b := by
  unfold Tower.decode
  simp only [hp, ite_true]
  have gt : ∀ i, i < d → (Array.ofFn (n := d) fun i => if bitAt b i.val then T.base.one else T.base.zero)[i]! =
      if bitAt b i then T.base.one else T.base.zero := fun i hi => by
    rw [getElem!_pos _ i (by simpa using hi)]; simp
  constructor
  · intro h
    split at h
    · rename_i hall
      simp only [Except.ok.injEq] at h
      subst h
      refine ⟨by simp, fun c hc => ?_, ?_⟩
      · rw [gt c (by simpa using hc), hv]; split
        · exact .inr rfl
        · exact .inl rfl
      · obtain ⟨l1, l2⟩ := encode_packed_bits (T := T) hp
          (Array.ofFn (n := d) fun i => if bitAt b i.val then T.base.one else T.base.zero)
        simp only [Array.size_ofFn] at l1 l2
        apply bits_ext (by rw [l1, hb])
        intro i hi
        rw [l1] at hi
        rw [l2 i hi]
        by_cases hid : i < d
        · rw [gt i hid]
          cases bitAt b i <;> simp [hid, h10]
        · rw [List.all_eq_true] at hall
          have := hall i (List.mem_range.2 (by omega))
          simp [hid] at this ⊢
          exact this
    · simp at h
  · rintro ⟨rfl, v, e⟩
    obtain ⟨-, l2⟩ := encode_packed_bits (T := T) hp a
    rw [e] at l2
    rw [ite_eq_left]
    · congr 1
      apply Array.ext (by simp)
      intro i h1 h2
      have g := gt i h2
      rw [getElem!_pos _ i h1] at g
      rw [g, l2 i (by omega), ← getElem!_pos a i h2]
      rcases (hv _).1 (v i h2) with x | x <;> rw [x] <;> simp [h2, h10]
    · rw [List.all_eq_true]
      intro i hi
      rw [List.mem_range, hb] at hi
      rw [l2 i hi]
      by_cases hid : i < a.size <;> simp [hid]

/-! ### `Tower::new` -/

/-- A base and its byte format, packed or not. -/
def CodecOk (C : Codec E) (B : Base E) : Prop :=
  (C.packed = false ∧ C.Ok B) ∨
  (C.packed = true ∧ B.one ≠ B.zero ∧ ∀ v, B.valid v = true ↔ v = B.zero ∨ v = B.one)

/-- Both formats together: decoding is inverse to encoding on valid elements. -/
theorem decode_ok (hC : CodecOk C T.base) {d : Nat} (b : List UInt8) (hb : b.length = T.bytes C d) (a : Array E) :
    T.decode C b d = .ok a ↔ a.size = d ∧ AllValid T.base a ∧ T.encode C a = b := by
  rcases hC with ⟨hp, hC⟩ | ⟨hp, h1, h2⟩
  · exact decode_iff hC hp b (by simpa [Tower.bytes, hp] using hb) d a
  · exact decode_packed_iff hp h1 h2 b (by simpa [Tower.bytes, hp] using hb) a

omit [Inhabited E] [DecidableEq E] in
/-- Levels and terms below the pushed one are unchanged. -/
theorem push_lookup (T : Tower E) (l : Nat × Array (Nat × Array E)) :
    (∀ t, t < T.levels.size → (T.levels.push l)[t]! = T.levels[t]!) ∧ (T.levels.push l)[T.levels.size]! = l := by
  refine ⟨fun t ht => ?_, ?_⟩
  · rw [getElem!_pos _ t (by simp; omega), getElem!_pos _ t ht, Array.getElem_push_lt ht]
  · rw [getElem!_pos _ _ (by simp), Array.getElem_push_eq]

omit [Inhabited E] [DecidableEq E] in
theorem degree_push (T : Tower E) (l : Nat × Array (Nat × Array E)) :
    (∀ t, t ≤ T.levels.size → Tower.degree { T with levels := T.levels.push l } t = T.degree t) ∧
    Tower.degree { T with levels := T.levels.push l } (T.levels.size + 1) = l.1 * T.degree T.levels.size := by
  obtain ⟨p1, p2⟩ := push_lookup T l
  have a : ∀ t, t ≤ T.levels.size → Tower.degree { T with levels := T.levels.push l } t = T.degree t := by
    intro t ht
    induction t with
    | zero => rfl
    | succ t ih => simp only [Tower.degree]; rw [p1 t (by omega), ih (by omega)]
  exact ⟨a, by simp only [Tower.degree]; rw [p2, a _ (Nat.le_refl _)]⟩

/-- **`Tower::new`**: whenever it accepts a description, the tower satisfies the hypothesis `Tower.Ok`
of all theorems, over the same base. -/
theorem new_ok (n : Nat) : ∀ (T : Tower E) (desc : List UInt8) (T' : Tower E),
    desc.length ≤ n → CodecOk C T.base → T.Ok φ → T.new C (T.degree T.levels.size) desc = .ok T' →
      T'.Ok φ ∧ T'.base = T.base := by
  induction n with
  | zero =>
    intro T desc T' hl _ h e
    have : desc = [] := List.length_eq_zero_iff.1 (by omega)
    subst this
    rw [Tower.new] at e; simp only [Except.ok.injEq] at e; subst e; exact ⟨h, rfl⟩
  | succ n ih =>
    intro T desc T' hl hC h e
    cases desc with
    | nil => rw [Tower.new] at e; simp only [Except.ok.injEq] at e; subst e; exact ⟨h, rfl⟩
    | cons kb rest =>
      rw [Tower.new] at e
      simp only at e
      split at e
      · simp at e
      split at e
      · simp at e
      rename_i hov hg
      split at e
      · simp at e
      rename_i r hr
      rw [_root_.not_or] at hg
      obtain ⟨hk, hlen⟩ := hg
      have hl' : (rest.take (T.bytes C (T.degree T.levels.size * kb.toNat))).length =
          T.bytes C (T.degree T.levels.size * kb.toNat) := by rw [List.length_take]; omega
      obtain ⟨rs, rv, -⟩ := (decode_ok hC _ hl' r).1 hr
      generalize hterms : ((List.range kb.toNat).filterMap fun i =>
        if (r.extract (i * T.degree T.levels.size) (i * T.degree T.levels.size + T.degree T.levels.size)).any (· ≠ T.base.zero)
        then some (i, r.extract (i * T.degree T.levels.size) (i * T.degree T.levels.size + T.degree T.levels.size))
        else none) = terms at e
      have deg := degree_push T (kb.toNat, terms.toArray)
      obtain ⟨p1, p2⟩ := push_lookup T (kb.toNat, terms.toArray)
      have good : Tower.Ok { T with levels := T.levels.push (kb.toNat, terms.toArray) } φ := by
        refine ⟨h.base, fun t ht => ?_, fun t ht l hl => ?_⟩
        · simp only [Array.size_push] at ht
          by_cases c : t = T.levels.size
          · subst c; simp only; rw [p2]; simp only; omega
          · simp only; rw [p1 t (by omega)]; exact h.k t (by omega)
        · simp only [Array.size_push] at ht
          rw [deg.1 t (by omega)]
          by_cases c : t = T.levels.size
          · subst c
            simp only at hl ⊢
            rw [p2] at hl ⊢
            have hl2 : l < terms.length := by simpa using hl
            have hm : terms[l] ∈ terms := List.getElem_mem hl2
            rw [getElem!_pos _ l hl]
            simp only [List.getElem_toArray]
            generalize terms[l] = x at hm
            rw [← hterms, List.mem_filterMap] at hm
            obtain ⟨i, hi, hx⟩ := hm
            have hi := List.mem_range.1 hi
            split at hx
            · simp only [Option.some.injEq] at hx
              subst hx
              have := row_le (T.degree T.levels.size) hi
              rw [Nat.mul_comm kb.toNat] at this
              have hs : i * T.degree T.levels.size + T.degree T.levels.size ≤ r.size := by omega
              exact ⟨hi, size_ext hs, fun c hc => all_extract rv hs c (by rw [size_ext hs]; exact hc)⟩
            · simp at hx
          · have t' : t < T.levels.size := by omega
            simp only at hl ⊢
            rw [p1 t t'] at hl ⊢; exact h.terms t t' l hl
      have nx : T.degree T.levels.size * kb.toNat = Tower.degree
          { T with levels := T.levels.push (kb.toNat, terms.toArray) } (T.levels.push (kb.toNat, terms.toArray)).size := by
        rw [Array.size_push, deg.2, Nat.mul_comm]
      rw [nx] at e
      exact ih { T with levels := T.levels.push (kb.toNat, terms.toArray) } _ T'
        (by simp only [List.length_drop, List.length_cons] at hl ⊢; omega) hC good e

omit [DecidableEq E] in
/-- Skipping the zero blocks of the level polynomial does not change the relation: `X^k` is
`sum over all i < k of (block i of the polynomial) * X^i`. -/
theorem relOf_terms [DecidableEq E] {L : Lev E} (g : L.Good T.base) (r : Array E) (k : Nat) (hs : r.size = k * L.d)
    (j : Nat) (hj : j < k) :
    relOf L ((List.range k).filterMap fun i =>
        if (r.extract (i * L.d) (i * L.d + L.d)).any (· ≠ T.base.zero)
        then some (i, r.extract (i * L.d) (i * L.d + L.d)) else none).toArray j = L.at r (j * L.d) := by
  have key : ∀ n, n ≤ k → relOf L ((List.range n).filterMap fun i =>
        if (r.extract (i * L.d) (i * L.d + L.d)).any (· ≠ T.base.zero)
        then some (i, r.extract (i * L.d) (i * L.d + L.d)) else none).toArray j =
      if j < n then L.at r (j * L.d) else 0 := by
    intro n hn
    induction n with
    | zero => rfl
    | succ n ih =>
      have ih := ih (by omega)
      have hrow : n * L.d + L.d ≤ r.size := by rw [hs]; exact row_le _ (by omega)
      rw [List.range_succ, List.filterMap_append]
      generalize (List.range n).filterMap _ = l at *
      simp only [List.filterMap_cons, List.filterMap_nil]
      split
      · rename_i hz
        split at hz
        · simp at hz
        · rename_i hz
          rw [List.append_nil, ih]
          by_cases hjn : j = n
          · subst hjn
            rw [ite_eq_right (by omega), ite_eq_left (by omega)]
            symm; apply g.zero; intro c hc
            refine Decidable.byContradiction fun hne => hz ?_
            rw [Array.any_eq_true]
            refine ⟨c, by rw [size_ext hrow]; exact hc, ?_⟩
            rw [← getElem!_pos _ c (by rw [size_ext hrow]; exact hc), ext_get hrow hc]
            simpa using hne
          · by_cases hjl : j < n
            · rw [ite_eq_left hjl, ite_eq_left (by omega)]
            · rw [ite_eq_right hjl, ite_eq_right (by omega)]
      · rename_i x hx
        split at hx
        · simp only [Option.some.injEq] at hx
          subst hx
          have last : (l ++ [(n, r.extract (n * L.d) (n * L.d + L.d))]).toArray[l.length]! =
              (n, r.extract (n * L.d) (n * L.d + L.d)) := by
            rw [getElem!_pos _ _ (by simp)]; simp
          have first : ∀ i, i < l.length → (l ++ [(n, r.extract (n * L.d) (n * L.d + L.d))]).toArray[i]! =
              l.toArray[i]! := fun i hi => by
            rw [getElem!_pos _ _ (by simp; omega), getElem!_pos _ _ (by simpa using hi)]
            simp [List.getElem_append_left hi]
          have hsz : (l ++ [(n, r.extract (n * L.d) (n * L.d + L.d))]).toArray.size = l.length + 1 := by simp
          have hsl : l.toArray.size = l.length := by simp
          unfold relOf at ih ⊢
          rw [hsz]; rw [hsl] at ih
          simp only [sumN]
          rw [last, sumN_congr (fun i hi => by rw [first i hi]), ih]
          by_cases hjn : j = n
          · subst hjn
            rw [ite_eq_right (by omega), ite_eq_left rfl, ite_eq_left (by omega)]
            have := at_extract g (a := r) (i := j * L.d) hrow
            simp only [Lev.at, Nat.zero_add] at this
            simp only
            rw [this]; simp only [Lev.at]; grind
          · rw [ite_eq_right (Ne.symm hjn)]
            by_cases hjl : j < n
            · rw [ite_eq_left hjl, ite_eq_left (by omega)]; grind
            · rw [ite_eq_right hjl, ite_eq_right (by omega)]; grind
        · simp at hx
  rw [key k (Nat.le_refl _), ite_eq_left hj]

end

/-- `Field::define` for a modulus that fits in 64 bits. -/
theorem define_small_ok (p : UInt64) [NeZero p.toNat] (h2 : 2 ≤ p.toNat) (desc : List UInt8) (T : Tower UInt64)
    (e : Tower.new (smallCodec p) ⟨smallP p, #[]⟩ 1 desc = .ok T) :
    T.Ok (fun x => ((x.toNat : Nat) : Fin p.toNat)) ∧ T.base = smallP p ∧ CodecOk (smallCodec p) T.base := by
  have hb : CodecOk (smallCodec p) (smallP p) := by
    by_cases hp : p = 2
    · subst hp
      refine .inr ⟨rfl, by decide, fun v => ?_⟩
      simp only [smallP, decide_eq_true_eq, UInt64.lt_iff_toNat_lt, ← UInt64.toNat_inj]
      have a : (2 : UInt64).toNat = 2 := rfl
      have b : (0 : UInt64).toNat = 0 := rfl
      have c : (1 : UInt64).toNat = 1 := rfl
      omega
    · exact .inl ⟨by simp [smallCodec, hp], smallCodec_ok p h2 _ fun _ => rfl⟩
  have h0 : Tower.Ok ⟨smallP p, #[]⟩ (fun x => ((x.toNat : Nat) : Fin p.toNat)) :=
    ⟨smallP_ok p h2, fun t ht => by simp at ht, fun t ht => by simp at ht⟩
  obtain ⟨a, b⟩ := new_ok _ _ desc T (Nat.le_refl _) hb h0 e
  exact ⟨a, b, by rw [b]; exact hb⟩

/-- `Field::define` for a larger modulus, under the num-bigint assumption. -/
theorem define_big_ok (p : Nat) [NeZero p] (h2 : 2 ≤ p) (desc : List UInt8) (T : Tower Nat)
    (e : Tower.new (bigCodec p) ⟨bigP p, #[]⟩ 1 desc = .ok T) :
    T.Ok (fun x => ((x : Nat) : Fin p)) ∧ T.base = bigP p ∧ CodecOk (bigCodec p) T.base := by
  have hb : CodecOk (bigCodec p) (bigP p) := .inl ⟨rfl, bigCodec_ok p h2⟩
  have h0 : Tower.Ok ⟨bigP p, #[]⟩ (fun x => ((x : Nat) : Fin p)) :=
    ⟨bigP_ok p h2, fun t ht => by simp at ht, fun t ht => by simp at ht⟩
  obtain ⟨a, b⟩ := new_ok _ _ desc T (Nat.le_refl _) hb h0 e
  exact ⟨a, b, by rw [b]; exact hb⟩

end WordField.Generic
