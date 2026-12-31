"""Pack sorted, deduplicated UTF-8 RU imperative forms into a minimal acyclic trie.
Input .txt.gz, 1 word per line. Usage: python scripts/pack_keeper_imperatives.py words.txt.gz out.qvi
The English code is not part of the CC BY-SA dictionary. See assets/linguistics/NOTICE.md.
"""
import gzip
import re
import struct
import sys
from pathlib import Path


def symbol(c):
    return 32 if c == "ё" else ord(c) - ord("а")


def pack(words):
    root, end = {}, -1
    count = 0
    for word in words:
        if not re.fullmatch(r"[а-яё]{2,40}", word):
            continue
        node = root
        for c in word:
            node = node.setdefault(symbol(c), {})
        if end not in node:
            node[end] = None
            count += 1
    states, intern = [], {}
    def visit(node):
        key = (end in node, tuple((c, visit(child)) for c, child in sorted(node.items()) if c != end))
        if key not in intern:
            intern[key] = len(states)
            states.append(key)
        return intern[key]
    start = visit(root)
    offsets, edges = [], []
    for terminal, outgoing in states:
        offsets.append(len(edges) | (int(terminal) << 31))
        for letter, target in outgoing:
            assert target < (1 << 24)
            edges.append(letter << 24 | target)
    offsets.append(len(edges))
    return count, b"QVI1" + struct.pack("<II", len(states), start) + b"".join(
        struct.pack("<I", i) for seq in [offsets, edges] for i in seq)


if __name__ == "__main__":
    with gzip.open(sys.argv[1], "rt", encoding="utf-8") as src:
        count, data = pack(w.strip() for w in src)
    Path(sys.argv[2]).write_bytes(data)
    print(f"{count} forms, {len(data)} bytes")
