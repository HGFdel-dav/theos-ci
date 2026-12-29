#include "PXVisibleActivityPolicy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    unsigned cases = 0;
    for (unsigned native = 0; native < 2; ++native)
    for (unsigned caller = 0; caller < 2; ++caller)
    for (unsigned main = 0; main < 2; ++main)
    for (unsigned unlocked = 0; unlocked < 2; ++unlocked)
    for (unsigned evidence = 0; evidence < 256; ++evidence) {
        bool expected = native || (caller && main && unlocked && evidence == PXVARequired);
        assert(PXVisibleActivityDecision(native, caller, main, unlocked, evidence) == expected);
        ++cases;
    }
    const uintptr_t bases[] = {0x100000000, 0x1adf80000, 0x7fff00000000};
    for (unsigned i = 0; i < 3; ++i) {
        uintptr_t b = bases[i], t = b + 0x11ed4c, c = b + 0x131bdc;
        assert(PXVisibleActivityTargetRange(t,c,b,b,b+0xa2d000));
        assert(!PXVisibleActivityTargetRange(t+4,c,b,b,b+0xa2d000));
        assert(!PXVisibleActivityTargetRange(t,c+4,b,b,b+0xa2d000));
        assert(!PXVisibleActivityTargetRange(t,c,b,b,c+23));
        assert(!PXVisibleActivityTargetRange(t,c,b,t+1,b+0xa2d000));
        assert(!PXVisibleActivityTargetRange(t,c,b,b+0xa2d000,b));
        cases += 6;
    }
    assert(!PXVisibleActivityTargetRange(1,2,0,1,24));
    assert(!PXVisibleActivityTargetRange(1,2,1,1,23));
    printf("%u visible-activity policy/range assertions passed\n",cases+2);
    unsigned clips = 0;
    for (int x = -5; x <= 15; ++x)
    for (int y = -5; y <= 15; ++y)
    for (int w = 1; w <= 4; ++w)
    for (int h = 1; h <= 4; ++h) {
        PXVAVisibleRect r = {x,y,w,h};
        bool expected = x+w>0 && y+h>0 && x<10 && y<10;
        assert(PXVisibleActivityClip(&r, (PXVAVisibleRect){0,0,10,10}) == expected);
        if (expected) assert(r.x>=0 && r.y>=0 && r.x+r.width<=10 && r.y+r.height<=10);
        ++clips;
    }
    PXVAVisibleRect r = {0,0,10,10};
    assert(!PXVisibleActivityClip(NULL,r));
    assert(!PXVisibleActivityClip(&r,(PXVAVisibleRect){NAN,0,10,10}));
    assert(!PXVisibleActivityClip(&r,(PXVAVisibleRect){0,0,INFINITY,10}));
    assert(!PXVisibleActivityClip(&r,(PXVAVisibleRect){0,0,0,10}));
    assert(PXVisibleActivityClip(&r,(PXVAVisibleRect){2,2,6,6}));
    assert(!PXVisibleActivityClip(&r,(PXVAVisibleRect){9,9,1,1}));
    unsigned snapshots = 0;
    for (unsigned serial = 0; serial < 2; ++serial)
    for (unsigned generation = 0; generation < 2; ++generation)
    for (unsigned stable = 0; stable < 2; ++stable)
    for (unsigned bridge = 0; bridge < 2; ++bridge)
    for (unsigned canvas = 0; canvas < 2; ++canvas) {
        assert(PXVisibleActivityFresh(42,serial?42:43,7,generation?7:8,stable,bridge,canvas) ==
                (serial && generation && stable && bridge && canvas));
        ++snapshots;
    }
    assert(!PXVisibleActivityFresh(0,0,7,7,true,true,true));
    printf("%u clip cases, 6 clip edges, %u reentrant snapshot cases passed\n", clips, snapshots+1);
    return 0;
}
