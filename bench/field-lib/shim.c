/* Glue between the Rust bench/oracle and FLINT 3.6.0. Own code; no FLINT source copied. */
#include <string.h>
#include <stdint.h>
#include <gmp.h>
#include <stdlib.h>
#include <flint/flint.h>
#include <flint/fmpz.h>
#include <flint/fmpz_vec.h>
#include <flint/fmpz_mat.h>
#include <flint/fmpz_mod.h>
#include <flint/fmpz_mod_mpoly.h>
#include <flint/nmod.h>
#include <flint/nmod_vec.h>
#include <flint/nmod_poly.h>
#include <flint/fq_nmod.h>
#include <flint/fq_nmod_vec.h>
#include <flint/fq_nmod_poly.h>
#include <flint/fq_default.h>
#include <flint/gr.h>
#include <flint/gr_vec.h>
#include <flint/fmpz_mod_vec.h>
#include <flint/fmpz_mod_poly_factor.h>
typedef unsigned char u8;

/* ---------------- ORACLE: F_p[X1..Xn]/(X_t^k_t - r_t), reduction by the ideal ---------------- */
typedef struct {
    fmpz_mod_mpoly_ctx_t ctx; fmpz_t p; size_t w; int two; slong nl; slong k[8]; slong deg[9];
    fmpz_mod_mpoly_struct B[8]; fmpz_mod_mpoly_struct *Bp[8]; fmpz_mod_mpoly_struct Q[8]; fmpz_mod_mpoly_struct *Qp[8];
} orc;

static size_t ebytes(const orc *o, slong d) { return o->two ? (size_t)((d + 7) / 8) : (size_t)d * o->w; }

/* variable 0 is the most significant in ORD_LEX; level t (1-based) uses variable nl-t */
static void idx2exp(const orc *o, slong idx, ulong *e) {
    for (slong t = 1; t <= o->nl; t++) { e[o->nl - t] = idx % o->k[t-1]; idx /= o->k[t-1]; }
}
static void get_le(fmpz_t c, const u8 *b, size_t n) {
    mpz_t z; mpz_init(z); mpz_import(z, n, -1, 1, 0, 0, b); fmpz_set_mpz(c, z); mpz_clear(z);
}
static void put_le(u8 *b, size_t n, const fmpz_t c) {
    mpz_t z; size_t cnt; mpz_init(z); fmpz_get_mpz(z, c); memset(b, 0, n); mpz_export(b, &cnt, -1, 1, 0, 0, z); mpz_clear(z);
}
static void dec(fmpz_mod_mpoly_t A, const u8 *b, slong d, orc *o) {
    fmpz_t c; ulong e[8]; fmpz_init(c); fmpz_mod_mpoly_zero(A, o->ctx);
    for (slong i = 0; i < d; i++) {
        if (o->two) fmpz_set_ui(c, (b[i/8] >> (i%8)) & 1); else get_le(c, b + i*o->w, o->w);
        if (!fmpz_is_zero(c)) { memset(e, 0, sizeof e); idx2exp(o, i, e); fmpz_mod_mpoly_push_term_fmpz_ui(A, c, e, o->ctx); }
    }
    fmpz_mod_mpoly_sort_terms(A, o->ctx); fmpz_mod_mpoly_combine_like_terms(A, o->ctx); fmpz_clear(c);
}
static void red(fmpz_mod_mpoly_t R, fmpz_mod_mpoly_t A, orc *o) {
    if (o->nl == 0 || fmpz_mod_mpoly_is_zero(A, o->ctx)) { fmpz_mod_mpoly_set(R, A, o->ctx); return; }
    fmpz_mod_mpoly_divrem_ideal(o->Qp, R, A, o->Bp, o->nl, o->ctx);
}
static int enc(u8 *b, fmpz_mod_mpoly_t A, slong d, orc *o) {
    fmpz_t c; ulong e[8]; fmpz_init(c); memset(b, 0, ebytes(o, d));
    slong n = fmpz_mod_mpoly_length(A, o->ctx); int bad = 0;
    for (slong j = 0; j < n; j++) {
        fmpz_mod_mpoly_get_term_coeff_fmpz(c, A, j, o->ctx); memset(e, 0, sizeof e); fmpz_mod_mpoly_get_term_exp_ui(e, A, j, o->ctx);
        slong idx = 0; for (slong t = o->nl; t >= 1; t--) { idx = idx * o->k[t-1] + e[o->nl - t]; }
        if (idx >= d) { bad = 1; continue; }
        if (o->two) b[idx/8] |= (fmpz_is_one(c) << (idx%8)); else put_le(b + idx*o->w, o->w, c);
    }
    fmpz_clear(c); return bad;
}
orc *orc_new(const u8 *pb, size_t pl, const u8 *lv, size_t ll) {
    orc *o = calloc(1, sizeof *o); fmpz_init(o->p); get_le(o->p, pb, pl);
    fmpz_t t; fmpz_init(t); fmpz_sub_ui(t, o->p, 1); size_t bits = fmpz_bits(t); fmpz_clear(t);
    o->w = (bits + 7) / 8; if (!o->w) o->w = 1; o->two = fmpz_equal_ui(o->p, 2);
    /* first pass: shape */
    size_t pos = 0; slong d = 1; o->deg[0] = 1; size_t off[8];
    while (pos < ll) { o->k[o->nl] = lv[pos]; d *= lv[pos]; off[o->nl] = pos + 1; o->nl++; o->deg[o->nl] = d; pos += 1 + ebytes(o, d); }
    if (pos != ll) flint_abort();
    fmpz_mod_mpoly_ctx_init(o->ctx, o->nl ? o->nl : 1, ORD_LEX, o->p);
    for (slong t = 1; t <= o->nl; t++) {
        fmpz_mod_mpoly_struct *b = &o->B[t-1]; fmpz_mod_mpoly_init(b, o->ctx); fmpz_mod_mpoly_init(&o->Q[t-1], o->ctx);
        o->Bp[t-1] = b; o->Qp[t-1] = &o->Q[t-1];
        fmpz_mod_mpoly_t r; fmpz_mod_mpoly_init(r, o->ctx); dec(r, lv + off[t-1], o->deg[t], o);
        ulong e[8] = {0}; e[o->nl - t] = o->k[t-1]; fmpz_t one; fmpz_init_set_ui(one, 1);
        fmpz_mod_mpoly_push_term_fmpz_ui(b, one, e, o->ctx); fmpz_mod_mpoly_sub(b, b, r, o->ctx);
        fmpz_clear(one); fmpz_mod_mpoly_clear(r, o->ctx);
    }
    return o;
}
void orc_free(orc *o) {
    for (slong t = 0; t < o->nl; t++) { fmpz_mod_mpoly_clear(&o->B[t], o->ctx); fmpz_mod_mpoly_clear(&o->Q[t], o->ctx); }
    fmpz_mod_mpoly_ctx_clear(o->ctx); fmpz_clear(o->p); free(o);
}
/* op 0 add, 1 sub, 2 mul; out has max(da,db) coefficients */
int orc_op(orc *o, int op, const u8 *a, slong da, const u8 *b, slong db, u8 *out) {
    fmpz_mod_mpoly_t A, B, R; fmpz_mod_mpoly_init(A, o->ctx); fmpz_mod_mpoly_init(B, o->ctx); fmpz_mod_mpoly_init(R, o->ctx);
    dec(A, a, da, o); dec(B, b, db, o);
    if (op == 0) fmpz_mod_mpoly_add(R, A, B, o->ctx); else if (op == 1) fmpz_mod_mpoly_sub(R, A, B, o->ctx);
    else { fmpz_mod_mpoly_mul(A, A, B, o->ctx); red(R, A, o); }
    int bad = enc(out, R, da > db ? da : db, o);
    fmpz_mod_mpoly_clear(A, o->ctx); fmpz_mod_mpoly_clear(B, o->ctx); fmpz_mod_mpoly_clear(R, o->ctx); return bad;
}
/* sum of UNREDUCED products, one reduction at the end */
int orc_dot(orc *o, const u8 *a, slong da, const u8 *b, slong db, slong n, u8 *out) {
    fmpz_mod_mpoly_t A, B, S, R; fmpz_mod_mpoly_init(A, o->ctx); fmpz_mod_mpoly_init(B, o->ctx); fmpz_mod_mpoly_init(R, o->ctx); fmpz_mod_mpoly_init(S, o->ctx);
    for (slong i = 0; i < n; i++) { dec(A, a + i*ebytes(o,da), da, o); dec(B, b + i*ebytes(o,db), db, o); fmpz_mod_mpoly_mul(A, A, B, o->ctx); fmpz_mod_mpoly_add(S, S, A, o->ctx); }
    red(R, S, o); int bad = enc(out, R, da > db ? da : db, o);
    fmpz_mod_mpoly_clear(A, o->ctx); fmpz_mod_mpoly_clear(B, o->ctx); fmpz_mod_mpoly_clear(R, o->ctx); fmpz_mod_mpoly_clear(S, o->ctx); return bad;
}
/* gcd(det(multiplication matrix), p) == 1 <=> a is a unit; determinant over Z, so p need not be prime */
int orc_is_unit(orc *o, const u8 *a, slong d) {
    fmpz_mat_t M; fmpz_mat_init(M, d, d); u8 *u = calloc(1, ebytes(o,d)), *r = malloc(ebytes(o,d)); fmpz_t c; fmpz_init(c);
    for (slong j = 0; j < d; j++) {
        memset(u, 0, ebytes(o,d)); if (o->two) u[j/8] = 1 << (j%8); else u[j*o->w] = 1;
        orc_op(o, 2, a, d, u, d, r);
        for (slong i = 0; i < d; i++) { if (o->two) fmpz_set_ui(c, (r[i/8]>>(i%8))&1); else get_le(c, r+i*o->w, o->w); fmpz_set(fmpz_mat_entry(M,i,j), c); }
    }
    fmpz_mat_det(c, M); fmpz_gcd(c, c, o->p); int unit = fmpz_is_one(c);
    fmpz_clear(c); fmpz_mat_clear(M); free(u); free(r); return unit;
}
int orc_is_prime(orc *o) { return fmpz_is_prime(o->p); }
void orc_reduce(orc *o, const u8 *c, size_t n, u8 *out) { fmpz_t x; fmpz_init(x); get_le(x, c, n); fmpz_mod(x, x, o->p); put_le(out, o->w, x); fmpz_clear(x); }

/* native FLINT fq_default (its own mul/inv) for one-level fields; returns -1 if zero for inv */
typedef struct { fq_default_ctx_t c; fmpz_mod_ctx_t m; slong d; size_t w; int two; int irred; } fqd;
fqd *fqd_new(const u8 *pb, size_t pl, const u8 *rel, slong k, size_t w, int two) {
    fqd *f = calloc(1, sizeof *f); fmpz_t p, c; fmpz_init(p); fmpz_init(c); get_le(p, pb, pl); fmpz_mod_ctx_init(f->m, p);
    fmpz_mod_poly_t g; fmpz_mod_poly_init(g, f->m);
    for (slong i = 0; i < k; i++) { if (two) fmpz_set_ui(c, (rel[i/8]>>(i%8))&1); else get_le(c, rel+i*w, w); fmpz_mod_neg(c, c, f->m); fmpz_mod_poly_set_coeff_fmpz(g, i, c, f->m); }
    fmpz_mod_poly_set_coeff_ui(g, k, 1, f->m);
    f->d = k; f->w = w; f->two = two; f->irred = fmpz_mod_poly_is_irreducible(g, f->m);
    if (f->irred) fq_default_ctx_init_modulus(f->c, g, f->m, "a");
    fmpz_mod_poly_clear(g, f->m); fmpz_clear(p); fmpz_clear(c); return f;
}
int fqd_irred(fqd *f) { return f->irred; }
static void fqd_dec(fq_default_t x, const u8 *a, fqd *f) {
    fmpz_mod_poly_t g; fmpz_mod_poly_init(g, f->m); fmpz_t c; fmpz_init(c);
    for (slong i = 0; i < f->d; i++) { if (f->two) fmpz_set_ui(c, (a[i/8]>>(i%8))&1); else get_le(c, a+i*f->w, f->w); fmpz_mod_poly_set_coeff_fmpz(g, i, c, f->m); }
    fq_default_set_fmpz_mod_poly(x, g, f->c); fmpz_clear(c); fmpz_mod_poly_clear(g, f->m);
}
int fqd_op(fqd *f, int op, const u8 *a, const u8 *b, u8 *out) {
    fq_default_t x, y, z; fq_default_init(x, f->c); fq_default_init(y, f->c); fq_default_init(z, f->c); int rc = 0;
    fqd_dec(x, a, f); if (op != 3) fqd_dec(y, b, f);
    switch (op) { case 0: fq_default_add(z,x,y,f->c); break; case 1: fq_default_sub(z,x,y,f->c); break; case 2: fq_default_mul(z,x,y,f->c); break;
      default: if (fq_default_is_zero(x, f->c)) rc = -1; else fq_default_inv(z,x,f->c); }
    if (!rc) { fmpz_mod_poly_t g; fmpz_mod_poly_init(g, f->m); fq_default_get_fmpz_mod_poly(g, z, f->c); fmpz_t c; fmpz_init(c);
      memset(out, 0, f->two ? (f->d+7)/8 : f->d*f->w);
      for (slong i = 0; i < f->d; i++) { fmpz_mod_poly_get_coeff_fmpz(c, g, i, f->m); if (f->two) out[i/8] |= fmpz_is_one(c) << (i%8); else put_le(out+i*f->w, f->w, c); }
      fmpz_clear(c); fmpz_mod_poly_clear(g, f->m); }
    fq_default_clear(x, f->c); fq_default_clear(y, f->c); fq_default_clear(z, f->c); return rc;
}
void fqd_free(fqd *f) { if (f->irred) fq_default_ctx_clear(f->c); fmpz_mod_ctx_clear(f->m); free(f); }

/* PR #2892 example: (22*(1+x^2+...+x^(len-1)))^2 mod n; returns number of wrong coefficients against classical */
long bug2892(ulong n, slong len) {
    nmod_poly_t a, r, s; nmod_poly_init(a, n); nmod_poly_init(r, n); nmod_poly_init(s, n);
    for (slong i = 0; i < len; i += 2) nmod_poly_set_coeff_ui(a, i, n - 1);
    nmod_poly_mul(r, a, a); nmod_poly_mul_classical(s, a, a); long bad = 0;
    for (slong i = 0; i < 2*len-1; i++) bad += nmod_poly_get_coeff_ui(r,i) != nmod_poly_get_coeff_ui(s,i);
    nmod_poly_clear(a); nmod_poly_clear(r); nmod_poly_clear(s); return bad;
}
/* same bug through a field: F_23[x]/(x^d - x^? ...) : square in fq_nmod vs classical product + remainder */
long bug2892_fq(ulong n, slong d) {
    flint_rand_t st; flint_rand_init(st); nmod_poly_t m, a, q, r, s; nmod_poly_init(m,n); nmod_poly_init(a,n); nmod_poly_init(q,n); nmod_poly_init(r,n); nmod_poly_init(s,n);
    nmod_poly_randtest_sparse_irreducible(m, st, d + 1); nmod_poly_make_monic(m, m);
    fq_nmod_ctx_t c; fq_nmod_ctx_init_modulus(c, m, "a"); slong dd = fq_nmod_ctx_degree(c);
    fq_nmod_t x, y; fq_nmod_init(x,c); fq_nmod_init(y,c);
    for (slong i = 0; i < dd; i += 2) nmod_poly_set_coeff_ui(a, i, n - 1);
    fq_nmod_set_nmod_poly(x, a, c); fq_nmod_mul(y, x, x, c);
    nmod_poly_mul_classical(s, a, a); nmod_poly_divrem(q, r, s, m); long bad = 0;
    for (slong i = 0; i < dd; i++) bad += nmod_poly_get_coeff_ui(y,i) != nmod_poly_get_coeff_ui(r,i);
    fq_nmod_clear(x,c); fq_nmod_clear(y,c); fq_nmod_ctx_clear(c); flint_rand_clear(st); return bad;
}

/* ---------------- SPEED: QM31 = F_p(i)(u), i^2=-1, u^2=2+i ---------------- */
#define P31 2147483647UL
static fq_nmod_ctx_t CM, QA; /* CM31 as fq_nmod; QM31 absolute: u^4 - 4u^2 + 5 */
static nmod_t M31; static gr_ctx_t GQ;
static fq_nmod_t NR; /* 2+i */
void q_init(void) {
    nmod_poly_t m; nmod_init(&M31, P31);
    nmod_poly_init(m, P31); nmod_poly_set_coeff_ui(m,0,1); nmod_poly_set_coeff_ui(m,2,1); fq_nmod_ctx_init_modulus(CM, m, "i"); nmod_poly_clear(m);
    nmod_poly_init(m, P31); nmod_poly_set_coeff_ui(m,0,5); nmod_poly_set_coeff_ui(m,2,P31-4); nmod_poly_set_coeff_ui(m,4,1); fq_nmod_ctx_init_modulus(QA, m, "u"); nmod_poly_clear(m);
    fq_nmod_init(NR, CM); nmod_poly_set_coeff_ui(NR,0,2); nmod_poly_set_coeff_ui(NR,1,1);
    _gr_ctx_init_fq_nmod_from_ref(GQ, QA);
}
static inline ulong rd4(const u8 *b) { uint32_t v; memcpy(&v,b,4); return v; }
static inline void wr4(u8 *b, ulong x) { uint32_t v = x; memcpy(b,&v,4); }
/* fq_nmod vectors, tower layout: 2 fq_nmod per element */
fq_nmod_struct *qt_load(const u8 *b, slong n) { fq_nmod_struct *v = _fq_nmod_vec_init(2*n, CM);
    for (slong i=0;i<2*n;i++) { nmod_poly_fit_length(v+i,2); v[i].coeffs[0]=rd4(b+8*i); v[i].coeffs[1]=rd4(b+8*i+4); v[i].length=2; _nmod_poly_normalise(v+i);} return v; }
void qt_free(fq_nmod_struct *v, slong n) { _fq_nmod_vec_clear(v, 2*n, CM); }
static void qt_mul(fq_nmod_struct *r, const fq_nmod_struct *a, const fq_nmod_struct *b, fq_nmod_struct *t) {
    fq_nmod_mul(t, a, b, CM); fq_nmod_mul(t+1, a+1, b+1, CM); fq_nmod_add(t+2, a, a+1, CM); fq_nmod_add(t+3, b, b+1, CM); fq_nmod_mul(t+4, t+2, t+3, CM);
    fq_nmod_sub(t+4, t+4, t, CM); fq_nmod_sub(t+4, t+4, t+1, CM); fq_nmod_mul(t+5, t+1, NR, CM); fq_nmod_add(r, t, t+5, CM); fq_nmod_set(r+1, t+4, CM);
}
static fq_nmod_struct TT[8]; static int TTi;
static fq_nmod_struct *tmp(void) { if (!TTi) { for (int i=0;i<8;i++) fq_nmod_init(TT+i, CM); TTi=1; } return TT; }
/* chain r <- r*b, reps times */
void qt_mul_chain(fq_nmod_struct *r, const fq_nmod_struct *b, slong reps) { fq_nmod_struct *t = tmp(); for (slong i=0;i<reps;i++) qt_mul(r, r, b, t); }
void qt_inv_chain(fq_nmod_struct *r, slong reps) { fq_nmod_struct *t = tmp();
    for (slong i=0;i<reps;i++) { /* (a-bu)/(a^2-(2+i)b^2) */
        fq_nmod_mul(t, r, r, CM); fq_nmod_mul(t+1, r+1, r+1, CM); fq_nmod_mul(t+1, t+1, NR, CM); fq_nmod_sub(t, t, t+1, CM); fq_nmod_inv(t+2, t, CM);
        fq_nmod_mul(r, r, t+2, CM); fq_nmod_mul(r+1, r+1, t+2, CM); fq_nmod_neg(r+1, r+1, CM); } }
/* absolute representation */
static inline void toabs(ulong *c, const u8 *b) { /* a + b i + c u + d iu, i = u^2-2 */
    ulong a=rd4(b), bb=rd4(b+4), cc=rd4(b+8), d=rd4(b+12);
    c[0]=nmod_sub(a, nmod_add(bb,bb,M31), M31); c[1]=nmod_sub(cc, nmod_add(d,d,M31), M31); c[2]=bb; c[3]=d; }
static inline void fromabs(u8 *b, const ulong *c) {
    wr4(b, nmod_add(c[0], nmod_add(c[2],c[2],M31), M31)); wr4(b+4, c[2]); wr4(b+8, nmod_add(c[1], nmod_add(c[3],c[3],M31), M31)); wr4(b+12, c[3]); }
static void qa_set(fq_nmod_struct *x, const u8 *b) { nmod_poly_fit_length(x,4); toabs(x->coeffs, b); x->length=4; _nmod_poly_normalise(x); }
static void qa_get(u8 *b, const fq_nmod_struct *x) { ulong c[4]={0,0,0,0}; for (slong i=0;i<x->length;i++) c[i]=x->coeffs[i]; fromabs(b,c); }
fq_nmod_struct *qa_load(const u8 *b, slong n) { fq_nmod_struct *v=_fq_nmod_vec_init(n, QA); for (slong i=0;i<n;i++) qa_set(v+i, b+16*i); return v; }
void qa_reload(fq_nmod_struct *v, const u8 *b, slong n) { for (slong i=0;i<n;i++) qa_set(v+i, b+16*i); }
void qa_store(u8 *b, const fq_nmod_struct *v, slong n) { for (slong i=0;i<n;i++) qa_get(b+16*i, v+i); }
void qa_free(fq_nmod_struct *v, slong n) { _fq_nmod_vec_clear(v, n, QA); }
void qa_mul_chain(fq_nmod_struct *r, const fq_nmod_struct *b, slong reps) { for (slong i=0;i<reps;i++) fq_nmod_mul(r, r, b, QA); }
void qa_inv_chain(fq_nmod_struct *r, slong reps) { for (slong i=0;i<reps;i++) fq_nmod_inv(r, r, QA); }
void qa_dot(u8 *out, const fq_nmod_struct *a, const fq_nmod_struct *b, slong n) { fq_nmod_t r; fq_nmod_init(r,QA); _fq_nmod_vec_dot(r,a,b,n,QA); qa_get(out,r); fq_nmod_clear(r,QA); }
int qa_grdot(u8 *out, const fq_nmod_struct *a, const fq_nmod_struct *b, slong n) { fq_nmod_t r; fq_nmod_init(r,QA); int s=_gr_vec_dot(r,NULL,0,a,b,n,GQ); qa_get(out,r); fq_nmod_clear(r,QA); return s; }
/* bytes -> bytes, as an opcode would call it (fresh objects per call) */
void qa_op_bytes(int op, const u8 *a, const u8 *b, u8 *out) { fq_nmod_t x,y; fq_nmod_init(x,QA); fq_nmod_init(y,QA); qa_set(x,a);
    if (op==3) fq_nmod_inv(x,x,QA); else { qa_set(y,b); fq_nmod_mul(x,x,y,QA); } qa_get(out,x); fq_nmod_clear(x,QA); fq_nmod_clear(y,QA); }
void qa_dot_bytes(const u8 *a, const u8 *b, slong n, u8 *out) { fq_nmod_struct *x=qa_load(a,n), *y=qa_load(b,n); qa_grdot(out,x,y,n); qa_free(x,n); qa_free(y,n); }
/* coordinate vectors + _nmod_vec_dot: FLINT supplies only word-size prime arithmetic, tower layer is ours */
void qs_split(const u8 *a, slong n, ulong *s) { for (slong i=0;i<n;i++) for (int c=0;c<4;c++) s[c*n+i]=rd4(a+16*i+4*c); }
void qs_dot(const ulong *a, const ulong *b, slong n, u8 *out) {
    dot_params_t pr = _nmod_vec_dot_params(n, M31); ulong e[4][4];
    for (int i=0;i<4;i++) for (int j=0;j<4;j++) e[i][j]=_nmod_vec_dot(a+i*n, b+j*n, n, M31, pr);
#define A(x,y) nmod_add(x,y,M31)
#define S(x,y) nmod_sub(x,y,M31)
    ulong r0=S(e[0][0],e[1][1]), r1=A(e[0][1],e[1][0]);                 /* a0*b0 */
    ulong t0=S(e[2][2],e[3][3]), t1=A(e[2][3],e[3][2]);                 /* a1*b1 */
    ulong n0=S(A(t0,t0),t1), n1=A(A(t1,t1),t0);                         /* *(2+i) */
    ulong m0=A(S(e[0][2],e[1][3]),S(e[2][0],e[3][1])), m1=A(A(e[0][3],e[1][2]),A(e[2][1],e[3][0]));
    wr4(out,A(r0,n0)); wr4(out+4,A(r1,n1)); wr4(out+8,m0); wr4(out+12,m1); }
void qs_dot_bytes(const u8 *a, const u8 *b, slong n, u8 *out) { ulong *x=flint_malloc(8*n*sizeof(ulong)); qs_split(a,n,x); qs_split(b,n,x+4*n); qs_dot(x,x+4*n,n,out); flint_free(x); }

/* ---------------- SPEED: 256-bit prime ---------------- */
static fmpz_mod_ctx_t F2; static gr_ctx_t G2;
int b_init(const u8 *p) { fmpz_t q; fmpz_init(q); get_le(q,p,32); fmpz_mod_ctx_init(F2,q); int s=gr_ctx_init_mpn_mod(G2,q); return s; }
fmpz *b_load(const u8 *a, slong n) { fmpz *v=_fmpz_vec_init(n); for (slong i=0;i<n;i++) fmpz_set_ui_array(v+i,(const ulong*)(a+32*i),4); return v; }
void b_free(fmpz *v, slong n) { _fmpz_vec_clear(v,n); }
void b_get(u8 *o, const fmpz *x) { fmpz_get_ui_array((ulong*)o,4,x); }
void b_mul_chain(fmpz *r, const fmpz *b, slong reps) { for (slong i=0;i<reps;i++) fmpz_mod_mul(r,r,b,F2); }
void b_inv_chain(fmpz *r, slong reps) { for (slong i=0;i<reps;i++) fmpz_mod_inv(r,r,F2); }
void b_dot(fmpz *r, const fmpz *a, const fmpz *b, slong n) { _fmpz_mod_vec_dot(r,a,b,n,F2); }
/* mpn_mod: elements are plain 4-limb arrays, i.e. the opcode's little-endian bytes on a 64-bit LE machine */
void m_mul_chain(ulong *r, const ulong *b, slong reps) { for (slong i=0;i<reps;i++) GR_IGNORE(gr_mul(r,r,b,G2)); }
int m_inv_chain(ulong *r, slong reps) { int s=0; for (slong i=0;i<reps;i++) s|=gr_inv(r,r,G2); return s; }
int m_dot(ulong *r, const ulong *a, const ulong *b, slong n) { return _gr_vec_dot(r,NULL,0,a,b,n,G2); }
