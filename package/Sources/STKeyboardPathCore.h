// SPDX-License-Identifier: MIT
// Exact keyboard-extension path shape only. No filesystem canonicalization.
#pragma once
#include "STBandPathCore.h"

typedef enum { STKPKeyboard=0, STKPUnsafeText, STKPPrefix, STKPUUID, STKPShape } STKPResult;
typedef struct { size_t parentLength, extensionLength; } STKPParts;
static inline const char *STKPReason(STKPResult r) {
    static const char *const names[]={"keyboard-path","keyboard-path-unsafe-text","keyboard-path-prefix-unsupported",
        "keyboard-path-container-invalid","keyboard-path-shape-invalid"};
    return (unsigned)r<sizeof(names)/sizeof(*names)?names[r]:"keyboard-path-shape-invalid";
}
static inline STKPResult STKPClassify(const char *path,STKPParts *parts) {
    if(parts)*parts=(STKPParts){0,0};
    if(!path||path[0]!='/')return STKPUnsafeText;
    size_t n=0;while(n<4096&&path[n])n++;
    if(!n||n>=4096||path[n-1]=='/')return STKPUnsafeText;
    size_t start=1;
    for(size_t i=1;i<=n;i++) {
        unsigned char c=(unsigned char)path[i];
        if(i<n&&(c<32||c==127||c=='\\'))return STKPUnsafeText;
        if(!c||c=='/') {
            size_t k=i-start;
            if(!k||(k==1&&path[start]=='.')||(k==2&&path[start]=='.'&&path[start+1]=='.'))return STKPUnsafeText;
            start=i+1;
        }
    }
    const char *const prefixes[]={"/var/containers/Bundle/Application/","/private/var/containers/Bundle/Application/",
        "/rootfs/var/containers/Bundle/Application/","/rootfs/private/var/containers/Bundle/Application/"};
    const char *tail=NULL;
    for(size_t i=0;i<sizeof(prefixes)/sizeof(*prefixes);i++) {
        size_t k=strlen(prefixes[i]);if(!strncmp(path,prefixes[i],k)){tail=path+k;break;}
    }
    if(!tail)return STKPPrefix;
    const char *a=strchr(tail,'/');if(!a)return STKPShape;
    if(!STBPUUIDValid(tail,(size_t)(a-tail)))return STKPUUID;
    const char *b=strchr(a+1,'/');if(!b)return STKPShape;
    size_t app=(size_t)(b-a-1);
    if(app<=4||!STBPSuffix(a+1,app,".app",false)||strncmp(b,"/PlugIns/",9))return STKPShape;
    const char *extension=b+9,*c=strchr(extension,'/');
    if(!c||!c[1]||strchr(c+1,'/'))return STKPShape;
    size_t appex=(size_t)(c-extension);
    if(appex<=6||!STBPSuffix(extension,appex,".appex",false))return STKPShape;
    if(parts)*parts=(STKPParts){(size_t)(b-path),(size_t)(c-path)};
    return STKPKeyboard;
}
