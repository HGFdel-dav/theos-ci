#include <assert.h>
#include "../Sources/KeyboardPrewarmRules.h"
int main(void) {
    for (int i=0;i<64;i++) for (int p=-1;p<2;p++) {
        assert(kpw_two_allowRead(i&1,i&2,i&4,i&8,i&16,i&32,p,900,900)==(i==15 && !p));
        assert(!kpw_two_allowRead(i&1,i&2,i&4,i&8,i&16,i&32,p,899,900));
    }
    assert(!kpw_two_windowPlan(0,0) && !kpw_two_windowPlan(0,1));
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
