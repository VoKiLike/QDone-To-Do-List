# Offline Russian imperative-form lexicon

Contributors to [Russian Wiktionary](https://ru.wiktionary.org/) (see the history of the individual entries). Machine extraction: Tatu Ylönen, [Kaikki.org / Wiktextract](https://kaikki.org/ruwiktionary/rawdata.html); Wiktionary dump of 2026-12-02, extracted 2026-12-18, Wiktextract revisions 859b685 and 76598f8. This data and the QBiX filtering and binary adaptation are distributed under [Creative Commons Attribution–ShareAlike 4.0 International](https://creativecommons.org/licenses/by-sa/4.0/); full text in CC-BY-SA-4.0.txt. No endorsement implied. This license applies to the data, not the app or the KEEPER neural weights.

The original structured data comes from [Russian Wiktionary via Kaikki](https://kaikki.org/ruwiktionary/raw-wiktextract-data.jsonl.gz), SHA-256 27f3424d94d37a7103b7704e265b3e6bc1f39909cfe5903b855886ad5c2226e9. The live URL can change; reproducing this version requires those exact bytes.

Changes by QBiX: keep only attested Russian imperative forms; lowercase, strip combining accents, retain ё; exclude selected non-verb headword homographs, potentially offensive terms, conversational and destructive markers. Keep only single Cyrillic forms of 2–40 letters; deduplicate. The result is a flattened minimal acyclic automaton with 138,659 forms, 17,756 states and a 250,408-byte binary. No definitions, quotations, authors’ names or personal data in the binary. This is morphology, not 138,659 slang terms, not a language model, and not a guarantee of how every homograph will be used.

Rebuild offline from the verified source in an empty working directory:
1. Place the above archive there as raw-wiktextract-data.jsonl.gz. Check its SHA-256.
2. Run the repository scripts/keeper_lexicon/select_entries.py followed by scripts/keeper_lexicon/select_imperatives.py with Python 3; both read/write the working directory. Expected ruimperative.txt.gz SHA-256: 77078faa4ad5bafcd2e8284105a86d16dbc45a29451f374b257c53bd69d7edc3.
3. Run python scripts/pack_keeper_imperatives.py ruimperative.txt.gz ru_imperatives.qvi (use the actual path to the script). Expected binary SHA-256: cbb56dd93e5c97b0bde70fbb2475d0dff2dd9d46a06010d2313a9f731037c5ab. Only the binary and notices ship.

The app reads the compact binary lazily, only for an explicitly cued fresh task whose model-proposed title and other fields are grounded in the original message. A dictionary hit cannot create, correct or save a task on its own. Edits, quotes, alternatives and unsafe operations have separate rules. If the optional dictionary is unavailable, the original strict path remains.
