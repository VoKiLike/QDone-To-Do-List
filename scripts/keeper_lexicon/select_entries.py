import gzip,json,collections,re,unicodedata,hashlib
from pathlib import Path
src=Path('raw-wiktextract-data.jsonl.gz')
re_word=re.compile(r'[а-яё]+(?:-[а-яё]+)*\Z')
def norm(w):
 return unicodedata.normalize('NFC',w.lower().replace('\u0301','').replace('\u0300',''))
def valid(w):return len(w)<=64 and bool(re_word.fullmatch(w))
def register(x):
 ts=set(x.get('tags',[]))
 f=int(bool(ts&{'colloquial','informal'}))|2*int(bool(ts&{'slang','jargon','argot'}))|4*int(bool(ts&{'vulgar','derogatory','offensive','profanity','obscene'}))
 for c in x.get('categories',[]):
  c=c.lower().partition('/')[0]
  if c in {'разговорные выражения','народно-разговорное','просторечные выражения'}: f|=1
  if 'жаргон' in c or 'сленг' in c or 'сленгов' in c:f|=2
  if any(k in c for k in ('вульгар','бранные','обсцен')):f|=4
 return f
heads=collections.defaultdict(int);allreg=collections.defaultdict(int);lemma=collections.defaultdict(int);inf=collections.defaultdict(int);imp=collections.defaultdict(int);n=0;entrycounts=collections.Counter()
for ln in gzip.open(src):
 if b'"lang_code": "ru"' not in ln:continue
 o=json.loads(ln)
 if o.get('lang_code')!='ru': continue
 n+=1
 w=norm(o['word']);f=register(o)
 for s in o.get('senses',[]):f|=register(s)
 if valid(w) and f:
  heads[w]|=f;allreg[w]|=f;entrycounts['marked_entry']+=1
 if valid(w) and o.get('pos')=='verb' and not set(o.get('tags',[]))&{'participle','gerund','form-of'} and w.endswith(('ть','ти','чь','ться','тись','чься')):
  inf[w]|=8|f
 if not f and o.get('pos')!='verb':continue
 # Inflection keeps POSSIBLE lexical register, not assertion about specific sense of surface form.
 for v in o.get('forms',[]):
  if not isinstance(v.get('form'),str):continue
  s=norm(v['form'])
  if not valid(s):continue
  if f:allreg[s]|=f
  if o.get('pos')=='verb' and 'imperative' in v.get('tags',[]):imp[s]|=16|f
def union(*ds):
 a=collections.defaultdict(int)
 for d in ds:
  for w,f in d.items():a[w]|=f
 return a
def write(name,d):
 payload=''.join(f'{w}\t{d[w]}\n'for w in sorted(d)).encode()
 b=gzip.compress(payload,compresslevel=9,mtime=0);p=Path(name);p.write_bytes(b)
 print(name,len(d),len(payload),len(b),hashlib.sha256(b).hexdigest(),flush=True)
 return dict(forms=len(d),raw_bytes=len(payload),gzip_bytes=len(b),sha256=hashlib.sha256(b).hexdigest(),bit_counts={str(i):sum(bool(v&i) for v in d.values()) for i in [1,2,4,8,16]},register_union=sum(bool(v&7)for v in d.values()))
merged=union(allreg,inf,imp)
strict=union(heads,inf)
summary={'source_sha256':hashlib.sha256(src.read_bytes()).hexdigest(),'russian_entries':n,'marked_headwords':len(heads),'headword_flags':{str(i):sum(bool(v&i)for v in heads.values())for i in [1,2,4]},'marked_headwords_including_forms':len(allreg),'form_flags':{str(i):sum(bool(v&i)for v in allreg.values())for i in [1,2,4]},'attested_infinitives':len(inf),'attested_imperatives':len(imp),'outputs':{}}
summary['outputs']['compact']=write('keeper_ru_lexicon.tsv.gz',strict)
summary['outputs']['all']=write('keeper_ru_lexicon_full.tsv.gz',merged)
summary['outputs']['infinitives']=write('keeper_ru_infinitives.tsv.gz',inf)
summary['outputs']['marked_heads']=write('keeper_ru_register_heads.tsv.gz',heads)
Path('counts.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2))
