/* Runs only on the approved CI runner, not on iSH or the device. */
#include <assert.h>
#include <stdio.h>
#include "../KeyboardPrewarmHost/KeyboardPrewarmHostPolicy.h"
int main(void) {
    unsigned checks=0;
    for (unsigned mask=0;mask<512;mask++) {
        int a[9];for(unsigned i=0;i<9;i++) a[i]=(mask>>i)&1;
        int wanted=a[0]&&!a[1]&&a[2]&&a[3]&&a[4]&&a[5]&&a[6]&&a[7]&&a[8];
        assert(kpw_two_host_allow(a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7],a[8])==wanted);checks++;
    }
    assert(kpw_two_host_timely(0,0.075));assert(!kpw_two_host_timely(0,0.076));
    assert(!kpw_two_host_timely(1,0.9));assert(kpw_two_host_fresh(0,0.250));assert(!kpw_two_host_fresh(0,0.251));
    unsigned generation=7,ticket=generation,read=1,request=read;
    generation++;read++; /* A real input/background event invalidates both. */
    assert(!kpw_two_host_ticket(ticket,generation));assert(request!=read);
    int spent=0,calls=0;
    for(unsigned pass=0;pass<10;pass++) {
        if(kpw_two_host_allow(1,spent,1,1,1,1,1,1,1)) {spent=1;calls++;}
    }
    assert(calls==1);
    printf("HOST_POLICY_C_PASS checks=%u; pure C only, not UIKit\n",checks+8);
    return 0;
}
