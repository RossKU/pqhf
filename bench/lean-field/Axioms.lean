import WordField
open WordField
/-! ## Layer 1: generic path -/
-- base fields
#print axioms Generic.smallAdd_spec
#print axioms Generic.smallSub_spec
#print axioms Generic.smallSub_ok
#print axioms Generic.smallMul_spec
#print axioms Generic.smallMul1195_spec
#print axioms Generic.mul_fits
#print axioms Generic.smallP_ok
#print axioms Generic.small1195_ok
#print axioms Generic.bigP_ok
#print axioms Generic.smallReduce_spec
-- tower
#print axioms Generic.mul_into_ok
#print axioms Generic.mul_mixed_ok
#print axioms Generic.rel_sum
#print axioms Generic.relOf_terms
#print axioms Generic.ev_inj
#print axioms Generic.apply_spec
#print axioms apply_eq_1195
-- bytes and Tower::new
#print axioms Generic.decode_iff
#print axioms Generic.decode_packed_iff
#print axioms Generic.decode_flatB_spec
#print axioms Generic.define_small_ok
#print axioms Generic.define_big_ok
-- vector operations
#print axioms Generic.dot_spec
#print axioms Generic.bit_product_spec
#print axioms Generic.fold_spec
#print axioms Generic.batch_inv_spec
/-! ## Layer 2: the 31-bit speedup returns the results of layer 1 -/
#print axioms recognize_link
#print axioms apply_refines
#print axioms dot_refines
#print axioms bit_product_refines
#print axioms fold_refines
#print axioms batch_inv_refines
/-! ## Layer 2 on its own -/
-- targets 1, 2
#print axioms Modulus.new_m
#print axioms Modulus.new_ok
#print axioms Modulus.red_general
#print axioms Modulus.red_spec
#print axioms Modulus.red_wide_spec
#print axioms Modulus.mul_spec
#print axioms Modulus.add_spec
#print axioms Modulus.sub_spec
-- targets 3, 4
#print axioms Shape.new_ok
#print axioms Shape.l1_mul_ok
#print axioms Shape.n2_mul_ok
#print axioms Shape.l2_mul_ok
#print axioms Shape.mul_ok
#print axioms Shape.mul_coeff
#print axioms Shape.exists_faithful
#print axioms Shape.Model.Faithful.ext
#print axioms Shape.apply_spec
#print axioms Shape.dot_spec
#print axioms Shape.bit_product_spec
#print axioms Shape.fold_spec
-- target 5
#print axioms Shape.batch_inv_spec
#print axioms Modulus.inv_spec
