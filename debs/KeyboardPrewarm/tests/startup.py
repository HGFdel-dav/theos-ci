"""Static wiring and negative controls. No UIKit runtime or device required."""
from pathlib import Path
import re, plistlib

src=Path('Sources')
def read(part):return (src/('KeyboardPrewarm'+part+'.m')).read_text()
v=read('Visible'); c=read('Coordinator'); j=read('Journal'); cfg=read('Config')

def ordered(text,*parts):
    pos=0
    for part in parts:
        at=text.find(part,pos)
        assert at>=0,part
        pos=at+len(part)

def wiring(body):
    attempt=body.split('static void kpw_two_attempt(')[1].split('void kpw_two_launch(')[0]
    before=attempt.split('s.tries++;')[0]
    assert 'kpw_two_windowPlan(scene!=nil,target!=nil)' in before
    # Only the real wait-for-scene branch may delay and exit; switching never gates the field.
    assert re.findall(r'\bif\s*\(((?:[^()\n]|\([^()\n]*\))*)\)',before)==[
        '!kpw_two_continue(s,nil)','plan==0','++s.scenes<=10',
        '!kpw_two_continue(s,nil)','w.isKeyWindow','plan==2',
        'kpw_two_continue(s,nil) && !kpw_two_isTarget(s.bid)','!kpw_two_continue(s,nil)']
    assert before.count('return;')==4 and before.count('kpw_two_later(')==1
    ordered(attempt,'if (plan==0)','kpw_two_later(s,1,','return;', 'if (plan==2)',
            'kpw_two_select(target)','s.tries++;','initWithWindowScene:scene',
            'UIKeyboardDidShowNotification','field!=current.field','!field.isFirstResponder',
            'current.shown=YES','kpw_two_later(current,0,','kpw_two_repair(current,field,@"shown")',
            '[window makeKeyAndVisible]','0.2,^{kpw_two_focus(s,window,NO);',
            '1.2,','if (s.shown) kpw_two_repair','else kpw_two_focus(s,window,YES);',
            '2.5,','kpw_two_repair(s,field,@"closing")','kpw_two_isTarget(s.bid)',
            'kpw_two_clear(s);','kpw_two_pid','kpw_two_ready(own,shown,matches,pid)',
            'shown && !own','pid==0 && s.tries<3 && !s.blocked()')
    focus=body.split('static void kpw_two_focus(')[1].split('static void kpw_two_repair(')[0]
    assert 'target' not in focus and 'modeFound' not in focus
    ordered(focus,'kpw_two_continue(s,window)','resignFirstResponder','kpw_two_continue(s,window)',
            's.requesting=YES','becomeFirstResponder','s.requesting=NO')
    repair=body.split('static void kpw_two_repair(')[1].split('static void kpw_two_later(')[0]
    ordered(repair,'s!=session','field!=s.field','!s.shown','s.repairSent','kpw_two_continue(s,s.window)',
            'field.isFirstResponder && s.window.isKeyWindow', 'kpw_two_reselect(s.shown,owned,matched,s.repairSent)',
            'kpw_two_target(s.bid,stage)','!target || !kpw_two_continue(s,s.window) || !field.isFirstResponder',
            's.repairSent=YES','kpw_two_select(target)')
    assert 'if (!target) return NO;' in body
    assert body.count('becomeFirstResponder]')==1 and body.count('makeKeyAndVisible]')==1
    ordered(body,'removeObserver:s.observer','resignFirstResponder','s.window.hidden=YES','s.field=nil;s.window=nil;')

wiring(v)
