// Syntax-only contract fixture, never linked/run. Required scalar outputs must
// remain nonnull, optional diagnostics/range outputs and unknown keys nullable.
#import "STProbe.h"
void STProbeContractFixture(void) {
    NSString * _Nullable canonical=STKnobCanonicalName(nil);
    STItem * _Nullable unknown=STProbeNamed(nil);
    (void)canonical;(void)unknown;
    (void)STKnobIsWritable(@"kern.memorystatus_freeze_pages_min",NULL);
    (void)STKnobRange(@"kern.memorystatus_freeze_pages_min",NULL,NULL,NULL);
    long long value=0;
    (void)STKnobIntegerValue(@"kern.memorystatus_freeze_pages_min",&value,NULL);
#ifdef ST_PROBE_EXPECT_INVALID_NONNULL
    // Compiler must reject: actual function dereferences its value output.
    (void)STKnobIntegerValue(@"kern.memorystatus_freeze_pages_min",NULL,NULL);
#endif
}
