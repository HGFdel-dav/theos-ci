// Real production header calls with synthetic dependency data; no kernel I/O.
#include "STSafetyCore.h"
#include "STBandPathCore.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned checks,scenarios;
#define T(c,tag) do{checks++;if(!(c)){fprintf(stderr,"COMPAT_FAIL %s\n",tag);exit(73);}}while(0)
static const uint64_t oldWords[11]={0x21000000,0xfffffff007004000ULL,0xfffffff028004000ULL,0xfffffff000000000ULL,0x200000000ULL,0x800000000ULL,0x100000000ULL,0,0,0,0};
static void constants(void) {
    uint64_t w[11],v[11];STCoreConstants out;
    memcpy(w,oldWords,sizeof(w));
    T(STCoreConstantsDecode(w,11,&out)&&out.layout==2,"old-layout-preserved");scenarios++;
    w[4]=0;T(STCoreConstantsDecode(w,11,&out)&&out.layout==2&&out.virtSize==0,"optional-zero-not-invented");scenarios++;
    const uint64_t sizes[]={1,0xffffff,0x10000000001ULL,UINT64_MAX};
    for(size_t i=0;i<sizeof(sizes)/sizeof(*sizes);i++) {
        w[4]=sizes[i];T(!STCoreConstantsDecode(w,11,&out),"invalid-nonzero-size-rejected");scenarios++;
    }
    memcpy(w,oldWords,sizeof(w));w[4]=0;
    const size_t fields[]={0,1,2,3,5,6};
    for(size_t i=0;i<sizeof(fields)/sizeof(*fields);i++) {
        uint64_t save=w[fields[i]];w[fields[i]]=fields[i]==0?1:0;
        T(!STCoreConstantsDecode(w,11,&out),"other-field-rejected");w[fields[i]]=save;scenarios++;
    }
    w[2]+=0x4000;T(!STCoreConstantsDecode(w,11,&out),"base-relation-rejected");w[2]-=0x4000;scenarios++;
    memset(v,0,sizeof(v));v[0]=w[0];v[1]=w[1];v[4]=w[2];v[5]=w[3];v[6]=w[4];v[7]=w[5];v[8]=w[6];
    T(STCoreConstantsDecode(v,11,&out)&&out.layout==3&&out.virtSize==0,"new-layout-zero");scenarios++;
    v[6]=0x1000000;T(STCoreConstantsDecode(v,11,&out)&&out.virtSize==0x1000000,"new-layout-reported-bound");scenarios++;
    v[6]=1;T(!STCoreConstantsDecode(v,11,&out),"new-layout-invalid-size");scenarios++;
    T(!STCoreConstantsDecode(w,10,&out)&&!STCoreConstantsDecode(NULL,11,&out)&&!STCoreConstantsDecode(w,11,NULL),"short-null-refused");scenarios++;
    memset(v,0,sizeof(v));T(!STCoreConstantsDecode(v,11,&out),"neither-layout-refused");scenarios++;
}
static void paths(void) {
    const char *const good[]={
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Minis.app/Minis",
      "/private/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Minis.app/Minis",
      "/rootfs/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Minis.app/Minis",
      "/rootfs/private/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Minis.app/Minis",
      "/var/containers/Bundle/Application/F10493D9-67CA-4B82-BEB9-B48C16E2075C/wxkb.app/wxkb",
      "/private/var/containers/Bundle/Application/57da1401-157b-411f-b0ab-e83515cb4193/中文.app/主程序"};
    for(size_t i=0;i<sizeof(good)/sizeof(*good);i++) {
        char copy[4096];strcpy(copy,good[i]);T(STBPClassify(copy)==STBPMain,"valid-alias");
        T(!strcmp(copy,good[i]),"raw-path-never-rewritten");scenarios++;
    }
    const char *const bad[]={NULL,"","relative/path","/", "/var//containers/Bundle/Application/x.app/x",
      "/var/containers/Bundle/Application/../57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Demo",
      "/var/containers/Bundle/Application/./57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Demo",
      "/var/containers/Bundle/Application/not-a-uuid/Demo.app/Demo",
      "/var/containers/Bundle/Application/G7DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Demo",
      "/var/containers/Bundle/Application/57DA1401_157B-411F-B0AB-E83515CB4193/Demo.app/Demo",
      "/Applications/Demo.app/Demo","/System/Library/App.app/App","/rootfs/rootfs/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Demo",
      "/var/containers/Bundle/Application/.jbroot-1234567890123456/Demo.app/Demo",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/PlugIns/Widget.appex/Widget",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/PlugIns/Helper",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.appex/Demo",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/.app/Demo",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.APP/Demo",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/..",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Demo\n",
      "/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Back\\Slash"};
    for(size_t i=0;i<sizeof(bad)/sizeof(*bad);i++){T(STBPClassify(bad[i])!=STBPMain,"bad-path-rejected");scenarios++;}
    char huge[4097];memset(huge,'a',sizeof(huge));huge[0]='/';huge[4096]=0;T(STBPClassify(huge)!=STBPMain,"path-limit");scenarios++;
    T(!strcmp(STBPReason(STBPUUID),"path-container-invalid"),"reason-uuid");
    T(!strcmp(STBPReason(STBPPrefix),"path-prefix-unsupported"),"reason-prefix");
}
int main(int argc,char **argv) {
    if(argc==2) {
        const char *bad=NULL;
        if(!strcmp(argv[1],"uuid"))bad="/var/containers/Bundle/Application/G7DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Demo";
        else if(!strcmp(argv[1],"unsafe"))bad="/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Dem\no";
        else if(!strcmp(argv[1],"shape"))bad="/var/containers/Bundle/Application/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/PlugIns/Helper";
        else if(!strcmp(argv[1],"prefix"))bad="/Applications/57DA1401-157B-411F-B0AB-E83515CB4193/Demo.app/Demo";
        else return 72;
        T(STBPClassify(bad)!=STBPMain,"targeted-path-rejected");
        printf("COMPAT_TARGET_PASS %s\n",argv[1]);return 0;
    }
    constants();paths();printf("COMPAT0620_PASS %u scenarios %u checks; PRODUCTION_HEADERS_SYNTHETIC_DATA_NO_DEVICE\n",scenarios,checks);return 0;
}
