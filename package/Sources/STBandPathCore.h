// SPDX-License-Identifier: MIT
// Main-App path shape, not file/PID identity or a protection authorization.
// No filesystem canonicalization; keep the proc_pidpath bytes for rechecks.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

typedef enum {
    STBPMain=0, STBPUnsafeText, STBPPrefix, STBPUUID, STBPShape
} STBPResult;
static inline const char *STBPReason(STBPResult r) {
    static const char *const names[]={"main-app-path","path-unsafe-text","path-prefix-unsupported","path-container-invalid","path-main-shape-invalid"};
    return (unsigned)r<sizeof(names)/sizeof(*names)?names[r]:"path-main-shape-invalid";
}
static inline unsigned char STBPLower(unsigned char c) { return c>='A'&&c<='Z'?(unsigned char)(c-'A'+'a'):c; }
static inline bool STBPSuffix(const char *p,size_t n,const char *suffix,bool folded) {
    size_t s=strlen(suffix);if(n<s)return false;
    for(size_t i=0;i<s;i++) {
        unsigned char a=(unsigned char)p[n-s+i],b=(unsigned char)suffix[i];
        if((folded?STBPLower(a):a)!=(folded?STBPLower(b):b))return false;
    }
    return true;
}
static inline bool STBPUUIDValid(const char *p,size_t n) {
    if(n!=36)return false;
    for(size_t i=0;i<n;i++) {
        unsigned char c=(unsigned char)p[i];
        if(i==8||i==13||i==18||i==23){if(c!='-')return false;}
        else if(!((c>='0'&&c<='9')||(c>='A'&&c<='F')||(c>='a'&&c<='f')))return false;
    }
    return true;
}
static inline STBPResult STBPClassify(const char *path) {
    if(!path||path[0]!='/')return STBPUnsafeText;
    size_t n=0;while(n<4096&&path[n])n++;
    if(!n||n>=4096||path[n-1]=='/')return STBPUnsafeText;
    // Reject instead of normalizing dot/empty/control/backslash components.
    size_t start=1;
    for(size_t i=1;i<=n;i++) {
        unsigned char c=(unsigned char)path[i];
        if(i<n&&(c<32||c==127||c=='\\'))return STBPUnsafeText;
        if(!c||c=='/') {
            size_t k=i-start;
            if(!k||(k==1&&path[start]=='.')||(k==2&&path[start]=='.'&&path[start+1]=='.'))return STBPUnsafeText;
            start=i+1;
        }
    }
    // RootHide's documented rootfs view is one /rootfs prefix, never an
    // arbitrary hidden-root path or a recursive prefix-stripping fallback.
    const char *const prefixes[]={"/var/containers/Bundle/Application/","/private/var/containers/Bundle/Application/",
        "/rootfs/var/containers/Bundle/Application/","/rootfs/private/var/containers/Bundle/Application/"};
    const char *tail=NULL;
    for(size_t i=0;i<sizeof(prefixes)/sizeof(*prefixes);i++) {
        size_t k=strlen(prefixes[i]);if(!strncmp(path,prefixes[i],k)){tail=path+k;break;}
    }
    if(!tail)return STBPPrefix;
    const char *a=strchr(tail,'/');if(!a)return STBPShape;
    if(!STBPUUIDValid(tail,(size_t)(a-tail)))return STBPUUID;
    const char *b=strchr(a+1,'/');if(!b||!b[1]||strchr(b+1,'/'))return STBPShape;
    size_t app=(size_t)(b-a-1);
    if(app<=4||!STBPSuffix(a+1,app,".app",false))return STBPShape;
    return STBPMain;
}
