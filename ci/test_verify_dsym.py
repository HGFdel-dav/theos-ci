#!/usr/bin/env python3
"""Positive and negative tests for dSYM basename-to-target mapping."""
from pathlib import Path
import ast
D=Path(__file__).resolve().parent
p=D/'verify_dsym.py';tree=ast.parse(p.read_text())
node=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='validate_rows')
const=next(n for n in tree.body if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='DWARF_TO_TARGET' for t in n.targets))
mod=ast.Module(body=[const,node],type_ignores=[]);ns={};exec(compile(mod,str(p),'exec'),ns)
f=ns['validate_rows'];expected={'tool':'aa'*16,'prefs':'bb'*16}
good=[{'name':'swaptune','uuid':'aa'*16},{'name':'SwapTunePrefs','uuid':'bb'*16}]
r=f(expected,good);assert {x['key'] for x in r}=={'tool','prefs'}
def reject(x):
 try:f(expected,x)
 except AssertionError:return
 raise AssertionError('bad dSYM set accepted')
reject([good[0]])
reject(good+[good[1]])
reject([good[0],{'name':'Unknown','uuid':'bb'*16}])
reject([good[0],{'name':'SwapTunePrefs','uuid':'cc'*16}])
try:f({'tool':'aa'*16},good)
except AssertionError:pass
else:raise AssertionError('wrong target keyset accepted')
print('DSYM_MAP_POSITIVE_AND_5_NEGATIVES_PASS')
