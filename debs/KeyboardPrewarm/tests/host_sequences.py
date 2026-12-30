"""Bounded sequence and responder models; not the Objective-C/UIKit runtime."""
from host import run
import itertools,json
class Model:
    def __init__(self):
        self.g=0;self.r=0;self.spent=False;self.enabled=False;self.active=True
        self.pressure=False;self.calls=0;self.window=1;self.jobs=[];self.reads=[]
    def reload(self):
        self.r+=1;self.g+=1;self.enabled=False
        self.reads.append((self.r,True));return self.r
    def finish(self,request,enabled):
        if request!=self.r:return
        self.enabled=enabled
        if enabled and not self.spent and self.active and not self.pressure:self.jobs.append((self.g,self.window))
    def input(self):
        if not self.spent:self.r+=1;self.g+=1;self.spent=True
    def environment(self,pressure=False):
        self.r+=1;self.g+=1;self.enabled=False;self.spent=True
        self.pressure=self.pressure or pressure
    def attempt(self,ticket,window,target=True,clear=True,fresh=True,timely=True,reenter=None):
        if not run('ticket',ticket,self.g):return
        if not run('allow',self.enabled,self.spent,self.active,fresh,timely,not self.pressure,target,clear,window==self.window):return
        self.spent=True;self.calls+=1
        if reenter:reenter()
    def deliver(self):
        for request,value in list(self.reads):self.finish(request,value)
        for ticket,window in list(self.jobs):self.attempt(ticket,window)
        assert self.calls<=1
checks=0
def check(value):
    global checks
    assert value;checks+=1
# First read pending, including a non-input-area touch: reject stale read.
m=Model();r=m.reload();m.input();m.finish(r,True);m.deliver();check(m.calls==0)
# Off completes before an older enabled read; the old reply cannot re-enable.
m=Model();old=m.reload();new=m.reload();m.finish(new,False);m.finish(old,True);check(not m.enabled and not m.jobs)
# Stale active callback after background and foreground cannot be reused.
m=Model();r=m.reload();m.finish(r,True);ticket,w=m.jobs[-1];m.active=False;m.environment();m.active=True;m.attempt(ticket,w);check(m.calls==0)
# Actual normal editing independent of a touch invalidates both generations.
m=Model();r=m.reload();m.finish(r,True);m.input();m.deliver();check(m.calls==0)
# Warning and apparent recovery do not restore eligibility.
m=Model();r=m.reload();m.finish(r,True);m.environment(True);m.pressure=False;r=m.reload();m.finish(r,True);m.deliver();check(m.calls==0)
# Two ready callbacks, including synchronous reentry, consume one attempt.
m=Model();r=m.reload();m.finish(r,True);g,w=m.jobs[-1]
m.attempt(g,w,reenter=lambda:m.attempt(g,w));m.deliver();check(m.calls==1)
# Target changes/unknown, latest window changes, responder appears or read ages.
for what in ('target','clear','fresh','timely','window'):
    m=Model();r=m.reload();m.finish(r,True);g,w=m.jobs[-1];kw={}
    if what=='window':m.window=2
    else:kw[what]=False
    m.attempt(g,w,**kw);check(m.calls==0)
# If another responder wins synchronously, only our dummy may be cleaned.
class Field:
    def __init__(self):self.first=False;self.attached=True;self.resigns=0
    def resign(self,fail=False):
        self.resigns+=1
        if fail:raise RuntimeError('resign failure model')
        self.first=False
    def remove(self):self.attached=False;self.first=False
for reenter,resign_fails in itertools.product((False,True),repeat=2):
    own=Field();user=Field();own.first=True
    if reenter:own.first=False;user.first=True
    clean=True
    try:
        if own.first:own.resign(resign_fails)
    except RuntimeError:clean=False
    try:own.remove()
    except RuntimeError:clean=False
    check(not own.attached and user.resigns==0 and user.first==reenter)
    if resign_fails and not reenter:check(not clean)
# Enumerate bounded interleavings. These are state-model cases, not iOS cases.
sequences=0
for seq in itertools.product(('reload','input','background','warning','return','deliver'),repeat=4):
    m=Model()
    for event in seq:
        if event=='reload':m.reload()
        elif event=='input':m.input()
        elif event=='background':m.active=False;m.environment()
        elif event=='warning':m.environment(True)
        elif event=='return':m.active=True
        else:m.deliver()
    m.deliver();sequences+=1
print(json.dumps({'named_sequence_model_assertions':checks,'bounded_model_sequences':sequences,'native_app_runtime':False}))
