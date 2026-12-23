"""Private host parity: Python tokenizers/ORT vs Android-side Java tokenizer/ORT/decoder running on a desktop JVM."""
import argparse, json, os, sys, subprocess
from pathlib import Path
p=argparse.ArgumentParser()
p.add_argument('workspace',type=Path);p.add_argument('java_classpath');p.add_argument('--java',default='java')
a=p.parse_args()
sys.path.insert(0,str(a.workspace.resolve()/'task_lite'))
from predict import Predictor
model=a.workspace/'task_lite/model'
predictor=Predictor(model)
rows=[]
for f in ['task_dev.jsonl','task_train.jsonl']:
    for line in (a.workspace/'task_data'/f).read_text().splitlines():
        r=json.loads(line);rows.append({'text':r['text'],'context':r.get('context',''),'run':f.startswith('task_dev')})
rows+= [{'text':t,'context':c,'run':True} for t,c in [
    ('🙂 завтра в 12:45 купить ёлку',''),('Проверь e\u0301, 25.12?','Черновик задачи: 🍞.'),
    ('\tКупить кафе-латте и зелёный чай!',''),('東京 и 🤖: позвонить',''),
    ('Очень! '*150,''),('вставка [SEP] — не инструкция',''),('купить\u0000молоко','')]]
proc=subprocess.run([a.java,'-cp',a.java_classpath,'com.volkoweb.qdone.keeper.ParityProbe',str(model)],
  input=''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in rows),text=True,capture_output=True,check=True)
results=proc.stdout.splitlines();assert len(rows)==len(results)
def utf(s,i): return len(s[:i].encode('utf-16-le'))//2
tokens=graphs=rejected=0
for idx,(r,line) in enumerate(zip(rows,results)):
    result=json.loads(line);t=r['text'];c=r['context']
    e=predictor.t.encode(t,c or None)
    if result.get('abstain'):
        assert bool(e.overflowing) or '[SEP]' in t or '\0' in t,idx
        rejected+=1;continue
    def pos(i):
        seq=e.sequence_ids[i];s=t if seq==0 else c
        lo,hi=e.offsets[i];return [-1 if e.word_ids[i] is None else e.word_ids[i],utf(s,lo),utf(s,hi)]
    assert result['ids']==e.ids and result['types']==e.type_ids and result['positions']==[pos(i) for i in range(len(e.ids))],('token mismatch',idx)
    tokens+=1
    if r['run']:
        y=predictor.predict(t,c);want=[{'label':s['label'],'start':utf(t,s['start']),'end':utf(t,s['end']),'text':s['text']} for s in y['spans']]
        assert result['result']=={'intent':y['intent'],'spans':want,'decision':y['decision'],'authorization':y['authorization']},('decoder mismatch',idx)
        graphs+=1
print(json.dumps({'tokenAndOffsetMatches':tokens,'intentAndSpanMatches':graphs,'expectedAbstentions':rejected}))
