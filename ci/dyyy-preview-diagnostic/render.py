"""Load actual diagnostic headers into the generated fake-UIKit host replay."""
from pathlib import Path
from layout_trace import observe,once
HERE=Path(__file__).resolve().parent

def transform_for(mode,mutant=None):
 if mode not in ('baseline','off','on','cases'):raise ValueError('unknown diagnostic mode')
 def transform(text,source):
  text=observe(text)
  if mode=='baseline':return text
  core=(source/'DYYYPreviewDiagnosticCore.h').read_text()
  adapter=(source/'DYYYPreviewDiagnostic.h').read_text()
  if mutant=='drop-reason':
   core=once(core,'r->reason=reason; r->category=reason/100;','r->reason=0; r->category=0;')
  elif mutant=='unlimited-budget':
   core=once(core,'b->batches>=DYYY_PREVIEW_DIAG_MAX_BATCHES','b->batches>=9999')
  elif mutant=='ignore-disabled':
   adapter=once(adapter,'gDYYYPreviewDiagTestMainThread && gDYYYPreviewDiagTestEnabled','gDYYYPreviewDiagTestMainThread')
  elif mutant is not None:raise ValueError('unknown compiled mutation')
  adapter=once(adapter,'#include "DYYYPreviewDiagnosticCore.h"',core)
  harness=(HERE/'capture.inc').read_text()
  marker='@interface DYYYFullscreenCoordinator:NSObject\n'
  text=once(text,marker,'#define DYYY_PREVIEW_DIAGNOSTIC_TEST 1\n'+adapter+'\n'+harness+'\n'+marker)
  if mode=='cases':
   # Keep all old test functions compiled, and run a dedicated new-case entry.
   import re
   calls='Smoke();FeedAsync();FeedSnapshot();YieldCases();PortraitCases();TransitionCases();LiveMapping();LiveRejects();EndWithoutTable();LiveQueuedGuards();FieldCases();HomeCases();EdgeCases();OverlayCases();Stress26();Preview27();'
   text=once(text,calls,'D28RunDiagnosticCases();')
   text=once(text,'static void Preview27(void);','static void Preview27(void);\nstatic void D28RunDiagnosticCases(void);')
   text+='\n'+(HERE/'cases.inc').read_text()
  else:
   init='D28Prepare('+('1' if mode=='on' else '0')+');'
   entry='static int RunCases(void){' if 'static int RunCases(void){' in text else 'int main(void){'
   text=once(text,entry,entry+init)
   text=once(text,'D28PrintLayout();printf(', 'D28PrintCapture();D28PrintLayout();printf(')
  return text
 return transform
