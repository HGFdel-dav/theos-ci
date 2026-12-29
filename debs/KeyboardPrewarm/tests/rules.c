#include <assert.h>
#include "../Sources/KeyboardPrewarmRules.h"
#include "../Sources/KeyboardPrewarmRecovery.h"
static void recoveryCases(void) {
    KPWRecovery r={0};
    assert(!kpw_two_normal(&r,1));
    kpw_two_memoryWarning(&r,2,1);
    assert(kpw_two_unsafe(&r,400,0));
    assert(kpw_two_due(&r,400,1,0,0,0,0)==-1);
    assert(kpw_two_normal(&r,401));
    assert(!kpw_two_normal(&r,409));
    assert(kpw_two_due(&r,411,1,0,0,0,0)==431);
    assert(kpw_two_unsafe(&r,430.999,0));
    assert(!kpw_two_unsafe(&r,431,0));
    kpw_two_memoryWarning(&r,440,1);
    assert(kpw_two_normal(&r,441));
    kpw_two_memoryWarning(&r,470,1);
    kpw_two_memoryWarning(&r,471,0);
    assert(kpw_two_unsafe(&r,680,0));
    kpw_two_thermalWarning(&r,681);
    assert(kpw_two_normal(&r,682));
    assert(kpw_two_due(&r,682,1,0,0,0,0)==861);
    assert(kpw_two_unsafe(&r,860,0));
    assert(kpw_two_unsafe(&r,861,1));
    assert(!kpw_two_unsafe(&r,861,0));
    kpw_two_memoryWarning(&r,900,0);
    assert(kpw_two_due(&r,905,1,0,0,0,0)==1080);
    assert(kpw_two_unsafe(&r,1079.999,0));
    assert(!kpw_two_unsafe(&r,1080,0));
    assert(!kpw_two_normal(&r,1081));
    assert(kpw_two_due(&r,1090,1,0,1900,1150,1100)==1900);
    assert(kpw_two_due(&r,1090,0,0,1900,1150,1100)==-1);
    assert(kpw_two_due(&r,1900,1,1,0,0,0)==-1);
    assert(kpw_two_due(&r,1900,1,0,0,0,0)==1903);
    assert(kpw_two_preflightDelay(100,0,0,0,0,0)>0.249 && kpw_two_preflightDelay(100,0,0,0,0,0)<0.251);
    assert(kpw_two_preflightDelay(100,1,0,0,0,0)==-1);
    assert(kpw_two_preflightDelay(100,0,100.5,0,0,0)>0.49 && kpw_two_preflightDelay(100,0,100.5,0,0,0)<0.51);
    assert(kpw_two_preflightDelay(100,0,130,0,0,0)==30);
    assert(kpw_two_preflightDelay(100,0,130.01,0,0,0)==-1);
    assert(kpw_two_preflightDelay(100,0,0,0,0,1000)==-1);
    assert(kpw_two_preflightDelay(100,0,0,101,0,0)>0.99 && kpw_two_preflightDelay(100,0,0,101,0,0)<1.01);
}
int main(void) {
    recoveryCases();
    for (int i=0;i<64;i++) for (int p=-1;p<2;p++) {
        assert(kpw_two_allowRead(i&1,i&2,i&4,i&8,i&16,i&32,p,900,900)==(i==15 && !p));
        assert(!kpw_two_allowRead(i&1,i&2,i&4,i&8,i&16,i&32,p,899,900));
    }
    for (int i=0;i<64;i++) for (int p=-1;p<2;p++) {
        int ok=(i==15 && p==0);
        assert(kpw_two_allowPreflight(i&1,i&2,i&4,i&8,i&16,i&32,p,900,900)==ok);
        assert(!kpw_two_allowPreflight(i&1,i&2,i&4,i&8,i&16,i&32,p,899,900));
    }
    assert(!kpw_two_windowPlan(0,0) && !kpw_two_windowPlan(0,1));
    for (int mask=0;mask<16;mask++) {
        int expected=!(mask&1) && (mask&2) && (mask&4) && !(mask&8);
        assert(kpw_two_allowForegroundFallback(mask&1,mask&2,mask&4,mask&8)==expected);
    }
    assert(kpw_two_windowPlan(1,0)==1 && kpw_two_windowPlan(1,1)==2);
    for (int mask=0;mask<16;mask++) {
        assert(kpw_two_reselect(mask&1,mask&2,mask&4,mask&8)==(mask==3));
    }
    assert(!kpw_two_ready(1,1,1,-1));assert(!kpw_two_ready(0,1,1,42));assert(kpw_two_ready(1,1,1,42));
    assert(kpw_two_mayShow(1,3,0,1,0));assert(!kpw_two_mayShow(0,3,0,1,0));
    assert(!kpw_two_mayShow(1,3,3,1,0));assert(!kpw_two_mayShow(1,24,0,1,0));
    assert(kpw_two_wait(3)==3600 && kpw_two_wait(0)==900);
    assert(!kpw_two_chunk(3,1024,1024) && kpw_two_chunk(3,1024,1021));
    return 0;
}
