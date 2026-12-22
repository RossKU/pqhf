#include <stdio.h>
#include <flint/flint.h>
#include <flint/nmod_poly.h>
int main(void) {
    nmod_poly_t a, r, s; nmod_poly_init(a, 23); nmod_poly_init(r, 23); nmod_poly_init(s, 23);
    for (slong i = 0; i <= 540; i += 2) nmod_poly_set_coeff_ui(a, i, 22);
    nmod_poly_mul(r, a, a); nmod_poly_mul_classical(s, a, a);
    slong bad = 0, first = -1; for (slong i = 0; i <= 1080; i++) if (nmod_poly_get_coeff_ui(r,i) != nmod_poly_get_coeff_ui(s,i)) { if (first < 0) first = i; bad++; }
    printf("FLINT %s: wrong coefficients %ld, first at x^%ld: nmod_poly_mul %lu, classical %lu\n", FLINT_VERSION, bad, first, first<0?0:nmod_poly_get_coeff_ui(r,first), first<0?0:nmod_poly_get_coeff_ui(s,first));
    return 0; }
