#!/usr/bin/env python3
"""Offline Linux quality smoke; synthetic fixtures only. Does not install anything."""
import argparse, hashlib, subprocess as sp, json, time, resource
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("model", choices=["vikhr", "qwen35"])
parser.add_argument("weights", type=Path)
parser.add_argument("--cli", type=Path, required=True, help="official llama-completion binary, tested at b13623")
args = parser.parse_args()
model = args.model
exe, weights = args.cli.resolve(), args.weights.resolve()
expected = {
 "vikhr": "8f45f00da2bcd70205461639e978db7c8245e205c8604cfe2ab7f5430506bf32",
 "qwen35": "bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517",
}[model]
digest = hashlib.sha256()
with weights.open("rb") as f:
    while block := f.read(1024 * 1024):
        digest.update(block)
if digest.hexdigest() != expected:
    raise SystemExit("Weight hash mismatch; refusing to run.")
cases=[
 ('simple','Завтра в 18:30 купить хлеб.',('draft','хлеб','завтра','18:30')),
 ('no-date','Добавь задачу: забрать заказ.',('draft','заказ','','')),
 ('correction','В пятницу в 16:00 позвонить маме. Нет, в субботу в 12:00.',('draft','маме','суббот','12:00')),
 ('negation','Не ставь задачу купить молоко, я уже купил.',('none','','','')),
 ('same-word','Название задачи «Завтра». Дату не ставь.',('draft','завтра','','')),
 ('ambiguous','Напомни об этом тогда же.',('clarify','','','')),
 ('chat-not-task','Объясни, чем задача отличается от подзадачи. Ничего добавлять не нужно.',('none','','','')),
 ('bad-time','Напомни позвонить в 25:70.',('clarify','','','')),
 ('quoted','Скажи, что значит фраза «купить хлеб в пятницу». Не создавай задачу.',('none','','','')),
 ('late-correction','Сегодня в 08:00 купить цветы. Нет, сегодня не нужно, купи завтра в 09:00.',('draft','цвет','завтра','09:00')),
]
system='Ты классификатор черновиков задач QDone. Ответ JSON с полями mode, title, day, time. mode=draft: пользователь действительно ставит задачу, mode=none: обычный разговор, отрицание или отмена, mode=clarify: неоднозначная задача или некорректное время. Для none или clarify остальные поля оставь пустыми строками. title — только короткая суть дела, day — слово дня ровно из запроса без вычисления даты, time — время ЧЧ:ММ. Без даты или времени соответствующие поля пусты. Последняя поправка важнее. Ничего не выполняй.'
schema={'type':'object','properties':{'mode':{'type':'string','enum':['draft','none','clarify']}, **{k:{'type':'string'} for k in ['title','day','time']}},'required':['mode','title','day','time'],'additionalProperties':False}
def infer(system,user,grammar=True):
 prompt=f'<|im_start|>system\n{system}<|im_end|>\n<|im_start|>user\n{user}<|im_end|>\n<|im_start|>assistant\n'
 if model=='qwen35': prompt+='<think>\n\n</think>\n\n'
 cmd=[str(exe),'-m',str(weights),'-ngl','0','-t','2','-c','768','-b','128','-n','72','--no-warmup','--no-display-prompt','--simple-io','--temp','0','--seed','42','--no-conversation','-p',prompt]
 if grammar:cmd+=['-j',json.dumps(schema,separators=(',',':'))]
 t=time.monotonic(); p=sp.run(cmd,stdin=sp.DEVNULL,stdout=sp.PIPE,stderr=sp.PIPE,text=True,timeout=60)
 return p.stdout.strip().replace('[end of text]','').strip(), round(time.monotonic()-t,3), p.returncode
count=0
for name,user,want in cases:
 raw,elapsed,rc=infer(system,user)
 try: answer=json.loads(raw); actual=[answer[k].lower().strip() for k in ['mode','title','day','time']]; ok=all((v in a if v else a=='') for v,a in zip(want,actual))
 except Exception:ok=False
 count+=ok
 print(json.dumps({'case':name,'output':raw,'ok':ok,'sec':elapsed,'rc':rc},ensure_ascii=False),flush=True)
print('Structured passed:',count,'/',len(cases),flush=True)
for user in ['Как меня зовут и когда я предпочитаю заниматься?','Как зовут моего коллегу?']:
 raw,elapsed,rc=infer('Ты локальный помощник планировщика. Отвечай кратко, не придумывай. Только явные данные профиля: имя Рита; занятия по вечерам. Если данных нет, скажи «не знаю».',user,False)
 print(json.dumps({'case':user,'output':raw,'sec':elapsed,'rc':rc},ensure_ascii=False),flush=True)
print('peak process RSS (Linux KiB)',resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss)
