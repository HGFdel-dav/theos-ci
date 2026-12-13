#include "LocalSystemKeyboardUnifierCloudCore.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static unsigned groups=0;
int main(void){
 char out[97];uint8_t request[128];uint16_t word[128];size_t units;
 uint16_t x[]={'N','I',' ','H','A','O',39,0x2019,0xfc,0xdc};
 assert(local_systemkeyboardunifier_normalizePinyin(x,10,out,sizeof(out))==7);assert(!strcmp(out,"nihaovv"));groups++;
 uint16_t bad[]={'n',0x4f60};assert(!local_systemkeyboardunifier_normalizePinyin(bad,2,out,97));assert(!*out);groups++;
 uint16_t spaces[]={32,39,0x2019};assert(!local_systemkeyboardunifier_normalizePinyin(spaces,3,out,97));groups++;
 uint16_t big[129];for(int i=0;i<129;i++)big[i]='a';assert(!local_systemkeyboardunifier_normalizePinyin(big,129,out,97));assert(!local_systemkeyboardunifier_normalizePinyin(big,97,out,97));assert(local_systemkeyboardunifier_normalizePinyin(big,96,out,97)==96);groups++;
 assert(!local_systemkeyboardunifier_normalizePinyin(big,10,out,10));groups++;
 const uint8_t expected[]={12,0,5,0,0,0,0,1,2,'n','i',13};
 size_t n=local_systemkeyboardunifier_sogouRequest("ni",2,request,128);assert(n==sizeof(expected)&&!memcmp(request,expected,n));groups++;
 assert(!local_systemkeyboardunifier_sogouRequest("Ni",2,request,128));assert(!local_systemkeyboardunifier_sogouRequest("ni",2,request,11));assert(!local_systemkeyboardunifier_sogouRequest("a&",2,request,128));groups++;
 uint8_t data[40]={0};data[18]=1;data[20]=4;data[22]=0x60;data[23]=0x4f;data[24]=0x7d;data[25]=0x59;
 assert(local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));assert(units==2&&word[0]==0x4f60&&word[1]==0x597d);groups++;
 for(size_t cut=0;cut<26;cut++){assert(!local_systemkeyboardunifier_sogouWord(data,cut,word,128,&units));assert(!units);}groups++;
 data[18]=0;assert(!local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));data[18]=33;assert(!local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));data[18]=1;groups++;
 data[20]=3;assert(!local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));data[20]=4;assert(!local_systemkeyboardunifier_sogouWord(data,26,word,1,&units));groups++;
 data[22]=10;data[23]=0;assert(!local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));groups++;
 data[22]=0;data[23]=0xd8;assert(!local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));data[24]=0;data[25]=0xdc;assert(local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));groups++;
 data[22]=32;data[23]=0;data[24]=32;data[25]=0;assert(!local_systemkeyboardunifier_sogouWord(data,26,word,128,&units));groups++;
 LKUCloudGate g={0};uint64_t t=local_systemkeyboardunifier_cloudBegin(&g,1,2,3,false,true);assert(t==1);assert(local_systemkeyboardunifier_cloudAccept(&g,t,1,2,3,false,true));assert(!local_systemkeyboardunifier_cloudAccept(&g,t,1,2,3,false,true));groups++;
 t=local_systemkeyboardunifier_cloudBegin(&g,1,2,3,false,true);uint64_t newer=local_systemkeyboardunifier_cloudBegin(&g,1,2,3,false,true);assert(!local_systemkeyboardunifier_cloudAccept(&g,t,1,2,3,false,true));assert(local_systemkeyboardunifier_cloudAccept(&g,newer,1,2,3,false,true));groups++;
 for(int i=0;i<5;i++){t=local_systemkeyboardunifier_cloudBegin(&g,1,2,3,false,true);assert(!local_systemkeyboardunifier_cloudAccept(&g,t,i==0?9:1,i==1?9:2,i==2?9:3,i==3,i!=4));assert(!local_systemkeyboardunifier_cloudAccept(&g,t,1,2,3,false,true));}groups++;
 t=local_systemkeyboardunifier_cloudBegin(&g,1,2,3,false,true);local_systemkeyboardunifier_cloudCancel(&g);assert(!local_systemkeyboardunifier_cloudAccept(&g,t,1,2,3,false,true));groups++;
 assert(!local_systemkeyboardunifier_cloudBegin(&g,1,2,3,true,true));assert(!local_systemkeyboardunifier_cloudBegin(&g,1,2,3,false,false));assert(!local_systemkeyboardunifier_cloudBegin(&g,0,2,3,false,true));groups++;
 g.next=UINT64_MAX;assert(!local_systemkeyboardunifier_cloudBegin(&g,1,2,3,false,true));groups++;
 printf("PASS cloud-production-core %u scenario groups; no networking\n",groups);return 0;
}
