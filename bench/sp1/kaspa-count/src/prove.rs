//! Proves a prebuilt SP1 program to a compressed proof with the CPU prover and saves
//! the proof (bincode of SP1Proof, as SP1CompressedVerifierRaw takes it), the
//! verifying key's hash and the public values.
//!   prove <elf> <n> <out dir>
use sp1_sdk::{Elf, HashableKey, ProveRequest, Prover, ProverClient, ProvingKey, SP1Stdin};

#[tokio::main]
async fn main() {
    let args: Vec<String> = std::env::args().collect();
    let elf: &'static [u8] = Box::leak(std::fs::read(&args[1]).expect("elf").into_boxed_slice());
    let n: usize = args[2].parse().unwrap();
    let out = std::path::PathBuf::from(&args[3]);
    std::fs::create_dir_all(&out).unwrap();
    let mut stdin = SP1Stdin::new();
    stdin.write(&n);
    let client = ProverClient::builder().cpu().build().await;
    let pk = client.setup(Elf::Static(elf)).await.unwrap();
    let t = std::time::Instant::now();
    let proof = client.prove(&pk, stdin).compressed().await.unwrap();
    eprintln!("proved in {:?}", t.elapsed());
    client.verify(&proof, pk.verifying_key(), None).expect("the proof verifies");
    let vk_hash = pk.verifying_key().hash_koalabear();
    std::fs::write(out.join("proof.bin"), bincode::serialize(&proof.proof).unwrap()).unwrap();
    std::fs::write(out.join("vk_hash.bin"), bincode::serialize(&vk_hash).unwrap()).unwrap();
    std::fs::write(out.join("public_values.bin"), proof.public_values.to_vec()).unwrap();
    sp1_verifier::compressed::SP1CompressedVerifierRaw::verify(
        &bincode::serialize(&proof.proof).unwrap(),
        &bincode::serialize(&vk_hash).unwrap(),
    )
    .expect("SP1CompressedVerifierRaw accepts the saved proof");
    eprintln!("saved to {}", out.display());
}
