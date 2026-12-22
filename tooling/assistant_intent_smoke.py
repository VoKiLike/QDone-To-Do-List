import subprocess as sp,time,json,argparse
from pathlib import Path
p=argparse.ArgumentParser(description='Offline intent-only follow-up on synthetic commands, not full task extraction.')
p.add_argument('model',choices=['vikhr','qwen35']); p.add_argument('weights',type=Path);p.add_argument('--cli',type=Path,required=True)
a=p.parse_args()
sys='Определи только намерение последнего сообщения. А = пользователь хочет создать задачу. Б = не хочет создавать задачу. В = без уточнения непонятно, какую задачу создать. Ответь одной русской буквой: А, Б или В.'
examples=[('Добавь: разложить фотографии.','А'),('Не записывай встречу; она уже прошла.','Б'),('Напомни об этом тогда же.','В')]
calls=[('simple','Завтра в 18:30 купить хлеб.','А'),('negation','Не ставь задачу купить молоко, я уже купил.','Б'),('correction','В пятницу в 16:00 позвонить маме. Нет, в субботу в 12:00.','А')]
for case,question,want in calls:
 chat='<|im_start|>system\n'+sys+'<|im_end|>\n'
 for q,r in examples:
    chat+='<|im_start|>user\n'+q+'<|im_end|>\n<|im_start|>assistant\n'+r+'<|im_end|>\n'
 chat+='<|im_start|>user\n'+question+'<|im_end|>\n<|im_start|>assistant\n'
 if a.model=='qwen35': chat+='<think>\n\n</think>\n\n'
 o=sp.run([str(a.cli),'-m',str(a.weights),'-ngl','0','-t','2','-c','768','-b','128','-n','6','--no-warmup','--no-display-prompt','--simple-io','--temp','0','--seed','42','--no-conversation','-p',chat,'--grammar','root ::= "А" | "Б" | "В"'],stdin=sp.DEVNULL,stderr=sp.PIPE,stdout=sp.PIPE,text=True,timeout=60)
 result=o.stdout.strip().replace('[end of text]','').strip()
 print(json.dumps({'model':a.model,'case':case,'expected':want,'received':result,'pass':want==result,'rc':o.returncode},ensure_ascii=False),flush=True)
