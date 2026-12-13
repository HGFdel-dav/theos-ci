#import "LocalSystemKeyboardUnifierABI.h"
#include <stdlib.h>
#include <string.h>
static const char *local_systemkeyboardunifier_unqualify(const char *t) {
    if(!t)return "";
    while(*t && strchr("rnNoORV",*t))t++;
    return t;
}
static BOOL local_systemkeyboardunifier_encodingMatches(const char *actual,const char *expected) {
    actual=local_systemkeyboardunifier_unqualify(actual);
    expected=local_systemkeyboardunifier_unqualify(expected);
    /* Object class annotations are not part of the argument calling convention. Blocks are. */
    if(strcmp(expected,"@")==0)return actual[0]=='@' && actual[1]!='?';
    if(strcmp(expected,"B")==0)return strcmp(actual,"B")==0 || strcmp(actual,"c")==0;
    return strcmp(actual,expected)==0;
}
BOOL local_systemkeyboardunifier_methodMatches(Class cls,SEL sel,BOOL classMethod,const char *result,NSArray<NSString *> *args) {
    if(!cls||!sel)return NO;
    Method m=classMethod?class_getClassMethod(cls,sel):class_getInstanceMethod(cls,sel);
    if(!m||method_getNumberOfArguments(m)!=args.count+2)return NO;
    char *r=method_copyReturnType(m);
    BOOL ok=local_systemkeyboardunifier_encodingMatches(r,result);free(r);
    for(NSUInteger i=0;ok&&i<args.count;i++) {
        char *a=method_copyArgumentType(m,(unsigned int)i+2);
        ok=local_systemkeyboardunifier_encodingMatches(a,args[i].UTF8String);free(a);
    }
    return ok;
}
BOOL local_systemkeyboardunifier_canCall(id object,SEL sel,const char *result,NSArray<NSString *> *args) {
    if(!object)return NO;
    return local_systemkeyboardunifier_methodMatches(object_getClass(object),sel,NO,result,args);
}
