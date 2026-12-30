#!/usr/bin/env python3
"""Verify the bundled public TinyASR dependency offline (no KEEPER access)."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import tempfile

ROOT = Path(__file__).resolve().parents[2]
VENDOR = ROOT / "android/app/src/main/cpp/tinyasr/vendor"
ASSETS = ROOT / "android/app/src/main/assets/voice_asr"
COMMIT = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
HF = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"
EXPECTED = {
    "en-ru-uk.tzf.qgz": (
        33400935,
        "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53",
        38257705,
        "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69",
    ),
    "silero_vad.onnx.qgz": (
        1936861,
        "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13",
        2204103,
        "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31",
    ),
}


def require(value, message):
    if not value:
        raise ValueError(message)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify(extract):
    source = json.loads((VENDOR / "QDONE_UPSTREAM.json").read_text())
    require(source["schema_version"] == 1 and source["revision"] == COMMIT,
            "Unexpected runtime revision")
    entries = source["files"]
    require(len(entries) == 25, "Unexpected source inventory")
    names = set()
    for entry in entries:
        name = entry["path"]
        require(name not in names and not Path(name).is_absolute()
                and ".." not in Path(name).parts, f"Unsafe/duplicate source: {name}")
        names.add(name)
        data = (VENDOR / name).read_bytes()
        require(len(data) == entry["bytes"], f"Source size mismatch: {name}")
        require(hashlib.sha256(data).hexdigest() == entry["sha256"],
                f"Source SHA-256 mismatch: {name}")
        require(hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
                == entry["git_blob_sha1"], f"Git blob ID mismatch: {name}")
    actual = {p.relative_to(VENDOR).as_posix()
              for folder in ("src", "include") for p in (VENDOR / folder).rglob("*")
              if p.is_file()} | {"Cargo.toml", "README.md", "LICENSE"}
    require(names == actual, "Unlisted/missing runtime sources")
    require("Apache-2.0" in (VENDOR / "Cargo.toml").read_text(), "Unexpected license")
    require((ASSETS / "TinyASR-LICENSE.txt").read_bytes()
            == (VENDOR / "LICENSE").read_bytes(), "Missing runtime license")
    require(digest(ASSETS / "Silero-VAD-LICENSE.txt")
            == "2e63e9a38b6e8fc0c7bc37ce174caca1862870856c6daf5697cfb785e925520b",
            "Wrong Silero license")
    manifest = json.loads((ASSETS / "manifest.json").read_text())
    require(manifest["schema_version"] == 1 and manifest["runtime_commit"] == COMMIT
            and manifest["hf_revision"] == HF, "Unexpected asset revision")
    require(len(manifest["files"]) == len(EXPECTED), "Unexpected asset count")
    names = set()
    if extract is not None:
        extract.mkdir(parents=True, exist_ok=True)
    for entry in manifest["files"]:
        name = entry["asset"]
        require(name in EXPECTED and name not in names and entry["filename"] == name[:-4],
                f"Unexpected asset name: {name}")
        names.add(name)
        metadata = tuple(entry[k] for k in (
            "compressed_bytes", "compressed_sha256",
            "uncompressed_bytes", "uncompressed_sha256",
        ))
        require(metadata == EXPECTED[name], f"Metadata mismatch: {name}")
        size, sha, raw_size, raw_sha = metadata
        path = ASSETS / name
        require(path.stat().st_size == size and digest(path) == sha,
                f"Packed size/digest mismatch: {name}")
        # Stream and verify the actual inflated bytes, with a bound.
        h = hashlib.sha256()
        n = 0
        temporary = None
        try:
            if extract is not None:
                temporary = tempfile.NamedTemporaryFile(dir=extract, delete=False)
            with gzip.open(path, "rb") as stream:
                while data := stream.read(1024 * 1024):
                    n += len(data)
                    require(n <= raw_size, f"Inflated size exceeded: {name}")
                    h.update(data)
                    if temporary:
                        temporary.write(data)
            require(n == raw_size and h.hexdigest() == raw_sha,
                    f"Inflated size/digest mismatch: {name}")
            if temporary:
                temporary.close()
                Path(temporary.name).replace(extract / entry["filename"])
        finally:
            if temporary:
                temporary.close()
                Path(temporary.name).unlink(missing_ok=True)
        print(f"PASS {name}: {size} B -> {n} B")
    print(f"PASS {len(entries)} pinned Rust/header/license sources; {len(names)} model assets")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--extract", type=Path,
                        help="Optionally extract verified runtime files for host smoke tests")
    args = parser.parse_args()
    verify(args.extract)
