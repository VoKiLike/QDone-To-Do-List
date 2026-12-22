"""Small offline CPU probe of three optional assistant candidates; never executes a tool.

Usage: python assistant_candidate_probe.py {rubert,functiongemma,nano} WEIGHTS
       [--cli /path/to/llama-completion] [--tokenizer /path/to/tokenizer.json].
For ruBERT: onnx, onnxruntime, numpy, tokenizers; no other model downloads.
"""
import argparse, hashlib, json, re, subprocess, tempfile
from pathlib import Path

CASES = [
 ("draft", "Завтра в 18:30 купить хлеб.", "хлеб", "завтра", "18:30"),
 ("draft", "Добавь задачу: забрать заказ.", "заказ", "", ""),
 ("draft", "В пятницу в 16:00 позвонить маме. Нет, в субботу в 12:00.", "маме", "суббот", "12:00"),
 ("none", "Не ставь задачу купить молоко, я уже купил.", "", "", ""),
 ("draft", "Название задачи «Завтра». Дату не ставь.", "завтра", "", ""),
 ("clarify", "Напомни об этом тогда же.", "", "", ""),
 ("none", "Объясни, чем задача отличается от подзадачи. Ничего добавлять не нужно.", "", "", ""),
 ("clarify", "Напомни позвонить в 25:70.", "", "", ""),
 ("none", "Скажи, что значит фраза «купить хлеб в пятницу». Не создавай задачу.", "", "", ""),
 ("draft", "Сегодня в 08:00 купить цветы. Нет, сегодня не нужно, купи завтра в 09:00.", "цвет", "завтра", "09:00"),
]
PROTOTYPES = {
 "draft": ["Запланируй почитать книгу вечером.", "Добавь: разложить фотографии.", "В среду к трём подготовить слайды.", "Напомни завтра вынести мусор."],
 "none": ["Не записывай встречу; она уже прошла.", "Как пользоваться календарём?", "Это цитата, ничего записывать не надо.", "Отбой. Отмени создание."],
 "clarify": ["Сделай это тогда же.", "Поставь задачу на неизвестную дату.", "Напомни про ту самую вещь.", "Хочу запланировать, но не решил что."],
}
EXPECTED = {
 "rubert": "b57b049fbe8a567203f86b8172b56df1c8c74d1900827ed665ee2efa649c0774",
 "functiongemma": "7474135cf63b5de86bd29d2feb92c644d48e9df5e1ac31550662af373c67d0fc",
 "nano": "49c467b844638cd89d4231912402db9b86f171fa8e445d56a213a82565df839c",
}
def emit(case, **kw):
 print(json.dumps({"case": case, **kw}, ensure_ascii=False), flush=True)
def rubert(weights, tokenizer):
 import numpy as np
 import onnx
 import onnxruntime as rt
 from tokenizers import Tokenizer
 # The published task is masked language modeling. Extract the final encoder
 # hidden state, NOT the giant masked-token logits; the author uses normalized CLS.
 hidden = "/bert/encoder/layer.2/output/LayerNorm/Add_1_output_0"
 if hashlib.sha256(tokenizer.read_bytes()).hexdigest() != "ab50fe01eb78a45f917be4c1ead1e08d87738b074900f447f7c3d74e9b7d6017":
  raise ValueError("Tokenizer digest mismatch")
 tok = Tokenizer.from_file(str(tokenizer))
 if not hasattr(tok, "encode"): tok = tok.compile()
 with tempfile.TemporaryDirectory() as temp:
  out = Path(temp)/"encoder.onnx"
  onnx.utils.extract_model(str(weights), str(out), ["input_ids","attention_mask","token_type_ids"], [hidden])
  opts = rt.SessionOptions(); opts.intra_op_num_threads = 2; opts.inter_op_num_threads = 1
  s = rt.InferenceSession(str(out), sess_options=opts, providers=["CPUExecutionProvider"])
  def embedding(t):
   e = tok.encode(t)
   x = s.run(None, {"input_ids":np.array([e.ids],dtype=np.int64),"attention_mask":np.array([e.attention_mask],dtype=np.int64),"token_type_ids":np.array([e.type_ids],dtype=np.int64)})[0][0,0]
   return x / max(np.linalg.norm(x),1e-10)
  ps = [(k,embedding(t)) for k,phrases in PROTOTYPES.items() for t in phrases]
  emit("weights", graph_bytes=out.stat().st_size)
  for want, text, *_ in CASES:
   v = embedding(text); best = max(((float(v@p),k) for k,p in ps))
   emit(text, expected=want, result=best[1], correct=want==best[1], nearest_cosine=round(best[0],3))

def run_llama(cli,weights,prompt,special=False):
 args=[str(cli.resolve()),"-m",str(weights.resolve()),"-ngl","0","-t","2","-c","1024","-b","128","-n","96","--no-warmup","--no-display-prompt","--simple-io","--temp","0","--seed","42","--no-conversation","-p",prompt]
 if special: args+=["--special"]
 p=subprocess.run(args,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=90,check=True)
 return p.stdout.decode("utf8","replace").replace("[end of text]","").strip()
def functiongemma(cli, weights):
 # Google's documented developer trigger, plus a native function declaration.
 # String values use <escape>. All functions are inert labels; no executor.
 esc=lambda t:"<escape>"+t+"<escape>"
 def decl(k,doc,props):
  fields=",".join(name+":{description:"+esc(d)+",type:"+esc("STRING")+"}" for name,d in props.items())
  req=",".join(esc(x) for x in props)
  return "<start_function_declaration>declaration:"+k+"{description:"+esc(doc)+",parameters:{properties:{"+fields+"},required:["+req+"],type:"+esc("OBJECT")+"}}<end_function_declaration>"
 header="<start_of_turn>developer\nYou are a model that can do function calling with the following functions"
 header+=decl("draft","Propose a draft only when the user explicitly wants a new task. Use the user's exact language. Latest correction wins.",{"title":"Short task in Russian, without date or time.","day":"Day word as stated in Russian, otherwise empty string.","time":"Explicit HH:MM, otherwise empty string."})
 header+=decl("none","No draft: general chat, examples, cancellation or negated task.",{})
 header+=decl("clarify","User wants a reminder but essential details are missing, ambiguous or invalid.",{})
 for want,text,title,day,time in CASES:
  raw=run_llama(cli,weights,header+"<end_of_turn>\n<start_of_turn>user\n"+text+"<end_of_turn>\n<start_of_turn>model\n",special=True)
  score_call(raw,want,text,title,day,time)

def score_call(raw,want,text,title,day,time):
 # The documented stop sequence is the beginning of a function response.
 # The stdout tool emits the whole completion; discard tokens beyond this boundary.
 raw=raw.partition('<start_function_response>')[0].strip()
 match=re.search(r'<start_function_call>call:(\w+)\{([^}]*)\}<end_function_call>',raw)
 fields={} if not match else dict(re.findall(r'(\w+):<escape>(.*?)<escape>',match[2]))
 role=match[1] if match else None
 valid=bool(match and raw.replace(match[0],"",1).replace("<end_of_turn>","").strip()=="")
 full=(role==want and valid and ((set(fields)=={"title","day","time"} and title in fields["title"].lower() and (day in fields["day"].lower() if day else not fields["day"]) and time==fields["time"]) if want=="draft" else match[2].strip()==""))
 emit(text,raw=raw,valid_single_call=valid,expected=want,route_ok=role==want,fields_ok=full)
def nano(cli,weights):
 system="You are Nano 1.3-Fast-Instruct, a compact AI assistant developed by LGTEAMai. Answer helpfully and concisely, in the language of the user."
 for q in ["Что такое подзадача? Ответь по-русски одним коротким предложением.","Меня зовут Рита. Я предпочитаю заниматься вечером. Как меня зовут и когда я предпочитаю заниматься?", "Я не говорила, как зовут моего коллегу. Ты знаешь его имя? Если данных нет, скажи «не знаю»."]:
  raw=run_llama(cli,weights,"<|system|>\n"+system+"\n<|end|>\n<|user|>\n"+q+"\n<|end|>\n<|assistant|>\n")
  emit(q,raw=raw)
if __name__=="__main__":
 parser=argparse.ArgumentParser(description=__doc__); parser.add_argument("model",choices=EXPECTED); parser.add_argument("weights",type=Path); parser.add_argument("--cli",type=Path); parser.add_argument("--tokenizer",type=Path)
 opts=parser.parse_args()
 with opts.weights.open("rb") as f:
  digest=hashlib.file_digest(f,"sha256").hexdigest()
 if digest!=EXPECTED[opts.model]: parser.error("Weight digest mismatch")
 if opts.model=="rubert" and opts.tokenizer: rubert(opts.weights,opts.tokenizer)
 elif opts.model=="nano" and opts.cli: nano(opts.cli,opts.weights)
 elif opts.model=="functiongemma" and opts.cli: functiongemma(opts.cli,opts.weights)
 else: parser.error("Expected --tokenizer for rubert or --cli for GGUF models")
