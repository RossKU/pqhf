#include <stdio.h>
#include <flint/flint.h>
#include <flint/nmod_poly.h>
#include <flint/fq_nmod.h>
#include <flint/nmod_poly_factor.h>
int main(void){ flint_rand_t st; flint_rand_init(st); nmod_poly_t m,a,q,r,s; nmod_poly_init(m,23);nmod_poly_init(a,23);nmod_poly_init(q,23);nmod_poly_init(r,23);nmod_poly_init(s,23);
 nmod_poly_randtest_monic_irreducible(m,st,545); for(slong i=0;i<=540;i+=2)nmod_poly_set_coeff_ui(a,i,22);
 fq_nmod_ctx_t c; fq_nmod_ctx_init_modulus(c,m,"a"); fq_nmod_t x,y; fq_nmod_init(x,c);fq_nmod_init(y,c); fq_nmod_set_nmod_poly(x,a,c); fq_nmod_mul(y,x,x,c);
 nmod_poly_mul_classical(s,a,a); nmod_poly_divrem(q,r,s,m); long bad=0; for(slong i=0;i<544;i++)bad+=nmod_poly_get_coeff_ui(y,i)!=nmod_poly_get_coeff_ui(r,i);
 printf("degree %ld irreducible %d: wrong coefficients %ld\n",(long)fq_nmod_ctx_degree(c),nmod_poly_is_irreducible(m),bad);}
