import gzip,json,re,unicodedata,hashlib
from pathlib import Path
src=Path('raw-wiktextract-data.jsonl.gz')
items={}
for ln in gzip.open('keeper_ru_lexicon_full.tsv.gz','rt'):
 w,b=ln.rstrip('\n').split('\t');f=int(b)
 if f&16 and not f&4:items[w]=f
orig=len(items)
# Exclude any word appearing as a nonverb headword (conservative: any POS other than verb).
# This excludes ambiguous homograph heads but cannot establish no other form-of homographs.
def norm(w): return unicodedata.normalize('NFC',w.lower().replace('\u0301','').replace('\u0300',''))
removed=set()
for ln in gzip.open(src):
 if b'"lang_code": "ru"' not in ln:continue
 o=json.loads(ln)
 if o.get('lang_code')=='ru' and o.get('pos')!='verb':
  w=norm(o['word'])
  if w in items:removed.add(w)
# Additionally remove known conversational and ambiguous words (only narrowing; still not exhaustive).
deny='будь будьте стань станьте имей имейте знай знайте пойми поймите верь верьте думай думайте смотри смотрите слушай слушайте считай считайте жди ждите скажи скажите расскажи расскажите май мой рой крой строй пой пей бей болей вей дуй ной лей ври живи живите убей убейте удали удалите уничтожь уничтожьте сотри сотрите сбрось сбросьте очисти очистите забудь забудьте отменяй отменяйте отмени отмените согласись соглашайся подтвердите подтверди сохрани сохраните прекрати прекратите останови остановите дай дайте делай делайте сделай сделайте покажи покажите'.split()
removed.update(w for w in deny if w in items)
payload=''.join(w+'\n'for w in sorted(set(items)-removed)).encode()
raw=gzip.compress(payload,compresslevel=9,mtime=0);p=Path('ruimperative.txt.gz');p.write_bytes(raw)
report={'source_all_imperatives':139689,'non_vulgar_imperatives_before_ambiguity_filter':orig,'excluded_homograph_heads_and_conservative_deny':len(removed),'rows':len(set(items)-removed),'raw_bytes':len(payload),'gzip_bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest(),'contains':{k:k in set(items)-removed for k in ('отнеси','возьми','положи','сбрось','мой','строй','печь','подмети','полей','пофикси','перекинь')}}
Path('imperative-counts.json').write_text(json.dumps(report,ensure_ascii=False,indent=2));print(report)
