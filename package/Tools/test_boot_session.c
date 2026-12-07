#include "STBootSessionCore.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned checks;
#define T(x) do{checks++;if(!(x)){fprintf(stderr,"BOOT_CORE_FAIL line=%d\n",__LINE__);return 73;}}while(0)
int main(void){
 const char a[]="01D8EAC7-C513-424D-84AB-5ECD2E769D91",b[]="01D8EAC7-C513-424D-84AB-5ECD2E769D92";
 T(STBSValidUUID(a,sizeof(a)));T(STBSSameUUID(a,37,a,37));T(!STBSSameUUID(a,37,b,37));
 T(STBSLegacyHold(NULL,0,a,37));T(STBSLegacyHold(a,37,a,37));T(!STBSLegacyHold(a,37,b,37));
 T(STBSLegacyHold(a,37,NULL,0));T(STBSLegacyHold("bad",4,a,37));
 for(size_t n=0;n<40;n++)if(n!=37)T(!STBSValidUUID(a,n));
 char c[37];
 for(size_t i=0;i<37;i++){
  memcpy(c,a,37);c[i]=i==36?'X':0;T(!STBSValidUUID(c,37));
 }
 for(size_t i=0;i<36;i++){
  memcpy(c,a,37);c[i]='g';T(!STBSValidUUID(c,37));
 }
 memcpy(c,a,37);c[14]='1';T(!STBSValidUUID(c,37));memcpy(c,a,37);c[19]='0';T(!STBSValidUUID(c,37));
 T(!STBSValidUUID(NULL,37));puts("BOOT_CORE_PASS actual_shared_C_no_device");printf("checks=%u\n",checks);return 0;
}
