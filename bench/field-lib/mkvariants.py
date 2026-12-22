# builds src/{cur,cb,fx,ml}: exact copies of field.rs + appended probe; variants only swap the base of Inner::Big
import os,sys
R=sys.argv[1]+"/crypto/txscript/src/"
src=open(R+"field.rs").read(); word=open(R+"field/word.rs").read()
probe=open("probe.rs").read()
for v in ("cur","cb","fx","fx1","ml"):
    os.makedirs(f"src/{v}/field",exist_ok=True)
    s=src
    if v!="cur":
        a="Big(Tower<BigUint>)"; b="Err(_) => Inner::Big(Tower::new(p, levels)?),"
        assert s.count(a)==1 and s.count(b)==1
        s=s.replace(a,"Big(Tower<variant::B>)").replace(b,"Err(_) => Inner::Big(Tower::new(variant::B::make(p), levels)?),")
        s+="\nmod variant { use super::Base; use num_bigint::BigUint;\n"+(open("variant_fx.rs").read().replace("U256","U64").replace("F<4>","F<1>").replace("Params<4>","Params<1>").replace("32","8") if v=="fx1" else open(f"variant_{v}.rs").read())+"\n}\n"
    mk="p" if v=="cur" else "variant::B::make(p)"
    s+="\n"+probe+"\nimpl Field { pub fn define_big(p:&[u8],l:&[u8])->Self{ let p=BigUint::from_bytes_le(p); Self(Inner::Big(Tower::new("+mk+",l).unwrap()),None) } }\n"
    open(f"src/{v}/field.rs","w").write(s); open(f"src/{v}/field/word.rs","w").write(word+"\n"+open("probe_word.rs").read())
