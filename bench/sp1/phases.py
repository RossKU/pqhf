"""Phase marks and value stashes in SP1's verifier for the Kaspa opcode benchmark.
Run in the SP1 checkout. Each mark is a line inserted before the one line that
contains its anchor (anchors are unique in their files)."""

def insert(path, marks):
    lines = open(path, encoding='utf-8').read().split('\n')
    for anchor, new, nth in marks:
        hits = [i for i, l in enumerate(lines) if anchor in l]
        assert len(hits) > nth, (path, anchor, len(hits))
        i = hits[nth]
        indent = lines[i][:len(lines[i]) - len(lines[i].lstrip())]
        lines[i:i] = [indent + n for n in new]
    open(path, 'w', encoding='utf-8').write('\n'.join(lines))

P = 'slop_algebra::bench_count::phase'
S = 'slop_algebra::bench_count::stash'
ph = lambda n: ['%s("%s");' % (P, n)]
insert('crates/verifier/src/compressed/internal.rs', [
    ('let mut challenger = self.verifier.challenger();', ph('observe vk'), 0),
    ('if !self.is_recursion_public_values_valid(public_values) {', ph('public values digest'), 0),
    ('verify_merkle_proof(vk_merkle_proof, compress_vk.hash_koalabear(), self.vk_merkle_root)', ph('vk hash and vk Merkle proof'), 0),
])
insert('crates/hypercube/src/verifier/shard.rs', [
    ('challenger.observe_constant_length_extension_slice(public_values);', ph('shard: observe'), 0),
    ('LogUpGkrVerifier::<GC, SC>::verify_logup_gkr(', ph('LogUp GKR'), 0),
    ('self.verify_zerocheck(', ph('zerocheck'), 0),
    ('let (commitments, openings) = (', ph('jagged: column claims'), 0),
])
insert('slop/crates/jagged/src/verifier.rs', [
    ('partially_verify_sumcheck_proof(sumcheck_proof, challenger, log_trace, 2)', ph('jagged: sumcheck'), 0),
    ('let jagged_eval = JaggedEvalSumcheckConfig::jagged_evaluation(', ph('jagged: jagged evaluation'), 0),
])
insert('slop/crates/stacked/src/verifier.rs', [
    ('let batch_evaluations =', ph('stacked: batch evaluations'), 0),
])
insert('slop/crates/basefold/src/verifier.rs', [
    ('if !challenger.check_witness(BATCH_GRINDING_BITS, proof.batch_grinding_witness) {', ph('basefold: sumcheck and challenges'), 0),
    ('let first_poly = proof.univariate_messages[0];',
     ['%s("basefold point", format!("{:?}", point));' % S,
      '%s("basefold betas", format!("{:?}", betas));' % S,
      '%s("basefold eval claim", format!("{:?}", eval_claim));' % S], 0),
    ('let mut batch_evals = vec![GC::EF::zero(); query_indices.len()];',
     ph('basefold: batched input openings') +
     ['%s("basefold query indices", format!("{:?}", query_indices));' % S,
      '%s("basefold batching coefficients", format!("{:?}", batching_coefficients.as_slice()));' % S], 0),
    ('for (commit, opening_and_proof) in', ph('basefold: Merkle, input openings'), 0),
    ('let mut xis = indices',
     ph('basefold: folds') +
     ['%s("basefold reduced openings", format!("{:?}", folded_evals));' % S,
      '%s("basefold final poly", format!("{:?}", final_poly));' % S], 0),
])
# The fold rounds: Merkle check of each round's openings, then back to the folds.
path = 'slop/crates/basefold/src/verifier.rs'
s = open(path, encoding='utf-8').read()
old = '''            self.tcs
                .verify_tensor_openings(
                    commitment,'''
assert s.count(old) == 1
s = s.replace(old, '            %s("basefold: Merkle, fold openings");\n' % P + old)
old = '''                .map_err(BaseFoldVerifierError::TcsError)?;
        }

        for folded_eval in folded_evals {'''
assert s.count(old) == 1
s = s.replace(old, '''                .map_err(BaseFoldVerifierError::TcsError)?;
            %s("basefold: folds");
        }

        for folded_eval in folded_evals {''' % P)
open(path, 'w', encoding='utf-8').write(s)
insert('slop/crates/merkle-tree/src/tcs.rs', [
    ('let digest = self.hasher.hash_iter_slices(vec![claimed_values_slices]);',
     ['if i == 0 {',
      '    %s("merkle opening", format!("index={} root={:?} leaf={:?} path={:?}", index, proof.merkle_root, claimed_values_slices, path));' % S,
      '}'], 0),
])
print('phase marks and stashes added')
