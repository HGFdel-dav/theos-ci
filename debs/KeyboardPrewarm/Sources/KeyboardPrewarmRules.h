#pragma once
// No user-visible operation may derive from a Daily decision.
static inline int kpw_two_mayShow(int launch, double age, int attempts, int ready, int busy) {
    return launch && age >= 3 && age <= 23 && attempts < 3 && ready && !busy;
}
// An active scene can open a field before any target mode is listed.
// 0 = wait for scene, 1 = open without preselection, 2 = preselect then open.
static inline int kpw_two_windowPlan(int scene,int found) {
    return !scene ? 0 : (found ? 2 : 1);
}
static inline int kpw_two_reselect(int shown,int owned,int matched,int sent) {
    return shown && owned && !matched && !sent;
}
static inline int kpw_two_ready(int own, int shown, int matches, int pid) {
    return own && shown && matches && pid > 0;
}
static inline int kpw_two_allowRead(int active,int silent,int bootDone,int home,int typing,
                                   int constrained,int pid,double now,double resume) {
    return active && silent && bootDone && home && !typing && !constrained && pid == 0 && now >= resume;
}
static inline int kpw_two_allowPreflight(int active,int silent,int bootDone,int foreground,int typing,
                                          int constrained,int pid,double now,double resume) {
    return active && silent && bootDone && foreground && !typing && !constrained && pid==0 && now>=resume;
}
static inline int kpw_two_allowForegroundFallback(int locked,int protectedData,int homeKnown,int isHome) {
    return !locked && protectedData && homeKnown && !isHome;
}
static inline int kpw_two_wait(int failed) {
    return failed == 0 ? 900 : (failed >= 3 ? 3600 : 300);
}
static inline int kpw_two_chunk(double offset, double length, int wanted) {
    return offset >= 0 && wanted > 0 && wanted <= 65536 && offset <= length && wanted <= length - offset;
}
