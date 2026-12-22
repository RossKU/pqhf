// FLINT_PREFIX: an installed FLINT (include/flint, lib/libflint.a), with GMP and MPFR there or in GMP_LIB / the system paths.
use std::{env::var, process::Command};
fn main() {
    let (o, f) = (var("OUT_DIR").unwrap(), var("FLINT_PREFIX").expect("FLINT_PREFIX"));
    let (cc, ar) = (var("CC").unwrap_or("cc".into()), var("AR").unwrap_or("ar".into()));
    println!("cargo:rerun-if-changed=shim.c");
    println!("cargo:rerun-if-env-changed=FLINT_PREFIX");
    let run = |c: &mut Command| assert!(c.status().unwrap().success());
    run(Command::new(cc).args(["-O2", "-Wall", "-fPIC", "-c", "shim.c", "-o"]).arg(format!("{o}/shim.o")).arg(format!("-I{f}/include")));
    run(Command::new(ar).args(["rcs", &format!("{o}/libshim.a"), &format!("{o}/shim.o")]));
    println!("cargo:rustc-link-search=native={o}");
    println!("cargo:rustc-link-search=native={f}/lib");
    if let Ok(g) = var("GMP_LIB") { println!("cargo:rustc-link-search=native={g}"); }
    for l in ["shim", "flint"] { println!("cargo:rustc-link-lib=static={l}"); }
    for l in ["mpfr", "gmp", "m", "pthread"] { println!("cargo:rustc-link-lib={l}"); }
}
