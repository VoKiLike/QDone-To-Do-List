"""Host smoke tests. Supply real approved payloads/JARs. Test key exists only in temporary test fixtures."""
import argparse
import hashlib
import json
import os
import pathlib
import re
import subprocess
import tempfile
import warnings
import zipfile

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from sign_release import pack


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for name in ("signed", "legacy", "ort", "json"):
        p.add_argument("--"+name, type=pathlib.Path, required=True)
    p.add_argument("--jdk-bin", type=pathlib.Path)
    a = p.parse_args()
    base = pathlib.Path(__file__).resolve().parents[2]
    java = lambda c: str(a.jdk_bin / c) if a.jdk_bin else c
    jars = os.pathsep.join(map(str, (a.ort.resolve(), a.json.resolve())))
    with tempfile.TemporaryDirectory() as work:
        t = pathlib.Path(work)
        def compile_harness(name, substitute=None):
            src, cls = t/(name+"src"), t/(name+"classes")
            src.mkdir(); cls.mkdir()
            for f in (base/"android/app/src/keeperOn/java/com/volkoweb/qdone/keeper").glob("*.java"):
                s = f.read_text()
                if substitute and f.name == "KeeperPack.java":
                    s, n = re.subn(r'private static final String KEY="[0-9a-f]+";',
                                    'private static final String KEY="'+substitute+'";', s)
                    assert n == 1
                (src/f.name).write_text(s)
            subprocess.run([java("javac"), "-cp", jars, "-d", str(cls), *map(str,src.glob("*.java")),
                            str(base/"tooling/keeper/SignedPackProbe.java")], check=True)
            return str(cls) + os.pathsep + jars

        def run(cp, cases):
            fixture = pathlib.Path(tempfile.mkdtemp(dir=t))
            argv = [java("java"), "-cp", cp, "com.volkoweb.qdone.keeper.SignedPackProbe", str(fixture)]
            for expected, f in cases:
                argv += [expected,str(f)]
            subprocess.run(argv, check=True)

        def data(f):
            with zipfile.ZipFile(f) as z:
                return [(n,z.read(n)) for n in z.namelist()]

        def write(name, entries):
            path = t/name
            with warnings.catch_warnings(), zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
                warnings.simplefilter("ignore", UserWarning)
                for n,b in entries: z.writestr(n,b)
            return path

        key = ec.generate_private_key(ec.SECP256R1())
        keyfile = t/"fixture.pem"
        keyfile.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
        der = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
        prod = compile_harness("prod")
        fixture = compile_harness("fixture", der.hex())
        future = t/"future.qkeeper"
        test_pin = hashlib.sha256(der).hexdigest()
        try:
            pack(a.legacy, future, "42.7.3", keyfile)
            raise AssertionError("Wrong publisher key accepted")
        except ValueError as e:
            assert "public key" in str(e)
        pack(a.legacy, future, "42.7.3", keyfile, publisher=test_pin)
        f = data(future)
        def resigned(name, raw):
            return write(name, [("manifest.txt", raw), ("manifest.sig", key.sign(raw,ec.ECDSA(hashes.SHA256())))] + f[2:])

        wrong_contract = resigned("different-contract", f[0][1].replace(b"keeper-nlu-v1",b"keeper-nlu-v2"))
        wrong_version = resigned("invalid-version", f[0][1].replace(b"42.7.3",b"42.07.3"))
        wrong_length = resigned("invalid-length", f[0][1].replace(b"model.int8.onnx 14025645",b"model.int8.onnx 99999999"))
        changed = write("unsigned-edit",[(f[0][0],f[0][1].replace(b"42.7.3",b"42.7.4"))]+f[1:])
        incomplete = write("missing",f[:-1])
        duplicate = write("duplicate",f+[f[-1]])
        extra = write("extra",f+[("notes.txt",b"x")])
        tampered = write("wrong-content",f[:-1]+[(f[-1][0],b"."*len(f[-1][1]))])
        stripped = write("stripped",f[2:-1]+[(f[-1][0],b"."*len(f[-1][1]))])
        truncated = t/"truncated"
        truncated.write_bytes(future.read_bytes()[:-20])
        altered = data(a.legacy)
        for i,(name,b) in enumerate(altered):
            if name=="contract.json":
                c=json.loads(b);c["max_length"]=32;altered[i]=(name,json.dumps(c).encode())
        invalid_abi = t/"wrong-abi.qkeeper"
        pack(write("custom-payload",altered),invalid_abi,"42.8.1",keyfile,publisher=test_pin)
        run(prod,[("0.11",a.signed),("0.11",a.legacy),("-",future)])
        run(fixture,[("42.7.3",future)]+[("-",x) for x in (wrong_contract,wrong_version,wrong_length,changed,
                    incomplete,duplicate,extra,tampered,stripped,truncated,invalid_abi,a.signed)])


if __name__=="__main__":
    main()
