// SPDX-License-Identifier: MIT
#ifndef ST_BOOT_SESSION_CORE_H
#define ST_BOOT_SESSION_CORE_H
#include <stdbool.h>
#include <stddef.h>
#include <string.h>
// XNU8020 UUID strings: uppercase random-v4, 36 ASCII bytes plus NUL.
static inline bool STBSValidUUID(const char *value,size_t bytes) {
    if(!value||bytes!=37||value[36]!=0)return false;
    for(size_t i=0;i<36;i++) {
        if(i==8||i==13||i==18||i==23){if(value[i]!='-')return false;}
        else if(!((value[i]>='0'&&value[i]<='9')||(value[i]>='A'&&value[i]<='F')))return false;
    }
    return value[14]=='4'&&(value[19]=='8'||value[19]=='9'||value[19]=='A'||value[19]=='B');
}
static inline bool STBSSameUUID(const char *a,size_t an,const char *b,size_t bn) {
    return STBSValidUUID(a,an)&&STBSValidUUID(b,bn)&&memcmp(a,b,37)==0;
}
// An observation is NOT ownership: never adopt legacy writes. Only a later
// verified kernel session can make the entire observed legacy tree historical.
static inline bool STBSLegacyHold(const char *observed,size_t n,const char *current,size_t cn) {
    if(!STBSValidUUID(current,cn))return true;
    if(!observed)return true;
    if(!STBSValidUUID(observed,n))return true;
    return STBSSameUUID(observed,n,current,cn);
}
#endif
