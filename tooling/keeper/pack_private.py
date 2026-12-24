"""Pack only deployment files for the offline KEEPER Lite Preview; never use the public repository as output."""
from pathlib import Path
import argparse, hashlib, os, tempfile, zipfile

FILES = {
    "model.int8.onnx": ("task_lite/model/model.int8.onnx", 13671534, "264c2dc56cd1d9c897fc238cdc55715986789277754272990eb7e25a96f84b32"),
    "tokenizer.json": ("task_lite/model/tokenizer.json", 468145, "b177f8e2180f8c6e966217bafa371a76523c1d079a1a83e089ffcb2296845231"),
    "contract.json": ("task_lite/model/contract.json", 14594, "7b87382a729b9210604a56ce09da36140f6f437913386bc69f3d861e4dd691d3"),
    "BASE_MODEL_CARD.md": ("base/v4/model/BASE_MODEL_CARD.md", 2451, "7d9f9442e41d06708dfa56bd194bfc7b57b18cf5b93094ee0f2cbcb21df8b1d2"),
}

# Exact release allowlist; keep in sync with KeeperPack.java.
NEW_FILES = {
    "model.int8.onnx": ("v11/frozen/model/model.int8.onnx", 14025645, "0f92bd56dbcf5c64eaaa81a2043b816b135e34e1ece8612b2f5f0cce75862151"),
    "tokenizer.json": ("v11/frozen/model/tokenizer.json", 468145, "b177f8e2180f8c6e966217bafa371a76523c1d079a1a83e089ffcb2296845231"),
    "contract.json": ("v11/frozen/model/contract.json", 14657, "7832cc98e57ac3b05c5f4c83e8e6117862713d673760c5ad3de7379fa226d41e"),
    "BASE_MODEL_CARD.md": FILES["BASE_MODEL_CARD.md"],
}
RELEASES = {"0.9": FILES, "0.11": NEW_FILES}

def pack(workspace, output, version="0.9"):
    if output.resolve().is_relative_to(Path(__file__).resolve().parents[2]):
        raise ValueError("Choose an output outside the QDone repository.")
    if output.exists():
        raise FileExistsError(output)
    fd, temp = tempfile.mkstemp(dir=output.parent)
    os.close(fd)
    try:
        with zipfile.ZipFile(temp, "w", zipfile.ZIP_DEFLATED) as z:
            for name, (path, size, digest) in RELEASES[version].items():
                source = workspace / path
                if source.stat().st_size != size:
                    raise ValueError(f"{name}: wrong length")
                data = source.read_bytes()
                if hashlib.sha256(data).hexdigest() != digest:
                    raise ValueError(f"{name}: wrong revision")
                z.writestr(name, data)
        os.replace(temp,output)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)

if __name__ == "__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("workspace", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("--version", choices=RELEASES, default="0.9")
    a=p.parse_args()
    pack(a.workspace,a.output,a.version)
    print(f"{a.output}: {a.output.stat().st_size} bytes, private preview only")
