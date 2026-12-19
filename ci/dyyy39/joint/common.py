from pathlib import Path
import re, hashlib, subprocess, sys
import os
REPO=Path(os.environ['DYYY39_SOURCE_ROOT']).resolve()
SOURCE=REPO/'debs/DYYY'
TOK=re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]')
def body(text,signature):
    starts=[m.start() for m in re.finditer(re.escape(signature),text)]
    starts=[n for n in starts if text.find('{',n)<text.find(';',n) or text.find(';',n)<0]
    if len(starts)!=1:raise ValueError((signature,len(starts)))
    n=starts[0];opening=text.index('{',n);level=0
    for t in TOK.finditer(text,opening):
        if t[0]=='{':level+=1
        elif t[0]=='}':
            level-=1
            if not level:return text[n:t.end()]
    raise ValueError('unterminated '+signature)
def hook(text,name,signature):
    start=text.index('%hook '+name+'\n')
    end=text.index('\n%end',start)
    return body(text[start:end],signature)
def sha(data):return hashlib.sha256(data).hexdigest()
def code(text):return re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'',' ',text)
