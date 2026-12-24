"""Offline QBiX model publisher. Never put signing keys in the model or the project."""
import argparse
import hashlib
import pathlib
import re
import zipfile

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec

FILES = {"model.int8.onnx": 32 << 20, "tokenizer.json": 1 << 20,
         "contract.json": 128 << 10, "BASE_MODEL_CARD.md": 128 << 10}
TOKENIZER = "b177f8e2180f8c6e966217bafa371a76523c1d079a1a83e089ffcb2296845231"
PUBLISHER = "db086b51b39dec2298ec05aced3d3a86585f279b90987ae2e7080f11daecbeb4"
VERSION = r"(?:0|[1-9][0-9]{0,3})(?:\.(?:0|[1-9][0-9]{0,3})){1,2}"


def pack(source, dest, version, keyfile, *, publisher=PUBLISHER):
    repo = pathlib.Path(__file__).resolve().parents[2]
    if repo in dest.resolve().parents or repo in keyfile.resolve().parents:
        raise ValueError("Keep both signing keys and signed artifacts outside the source checkout")
    if not re.fullmatch(VERSION, version):
        raise ValueError("Invalid model version")
    with zipfile.ZipFile(source) as z:
        names = z.namelist()
        if len(names) != 4 or set(names) != set(FILES):
            raise ValueError("Supply the four-file payload, not a signed envelope")
        payload = {}
        for name, limit in FILES.items():
            i = z.getinfo(name)
            if not 0 < i.file_size <= limit:
                raise ValueError("Invalid payload size")
            with z.open(i) as f:
                data = f.read(limit + 1)
            if len(data) != i.file_size:
                raise ValueError("Invalid payload")
            payload[name] = data
    if hashlib.sha256(payload["tokenizer.json"]).hexdigest() != TOKENIZER:
        raise ValueError("Tokenizer incompatible with keeper-nlu-v1")
    manifest = ("QKEEPER-SIGNED-1\nkeeper-nlu-v1\n" + version + "\n" + "".join(
        f"{name} {len(data)} {hashlib.sha256(data).hexdigest()}\n"
        for name, data in payload.items())).encode("ascii")
    # OpenSSL-compatible SEC1 or PKCS#8 PEM. Prompt only for encrypted keys.
    pem = keyfile.read_bytes()
    try:
        key = serialization.load_pem_private_key(pem, password=None)
    except TypeError:
        import getpass
        key = serialization.load_pem_private_key(pem, password=getpass.getpass("Signing key passphrase: ").encode())
    if not isinstance(key, ec.EllipticCurvePrivateKey) or not isinstance(key.curve, ec.SECP256R1):
        raise ValueError("Expected P-256 owner key")
    spki = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    if hashlib.sha256(spki).hexdigest() != publisher:
        raise ValueError("This key does not match the QBiX public key pinned in the app")
    signature = key.sign(manifest, ec.ECDSA(hashes.SHA256()))
    if dest.exists():
        raise FileExistsError("Output already exists; choose a different name")
    with dest.open("xb") as out:
        try:
            with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
                z.writestr("manifest.txt", manifest)
                z.writestr("manifest.sig", signature)
                for name, data in payload.items():
                    z.writestr(name, data)
        except Exception:
            out.close()
            dest.unlink()
            raise


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for name in ("input", "output", "key"):
        p.add_argument("--" + name, type=pathlib.Path, required=True)
    p.add_argument("--version", required=True)
    a = p.parse_args()
    pack(a.input, a.output, a.version, a.key)
