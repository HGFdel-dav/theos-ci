#pragma once
#import "LocalSystemKeyboardUnifierSchema.h"
static inline BOOL local_systemkeyboardunifier_appearanceColorKey(NSString *key){
 return [@[@"lightBackgroundColor",@"darkBackgroundColor",@"nativeCandidateGradientStartHex",@"nativeCandidateGradientEndHex"] containsObject:key];
}
static inline NSString *local_systemkeyboardunifier_appearanceColorHex(double r,double g,double b,double a){
 double components[]={r,g,b,a};
 for(unsigned i=0;i<4;i++)if(!isfinite(components[i])||components[i]<0||components[i]>1)return nil;
 return [NSString stringWithFormat:@"#%02X%02X%02X%02X",(unsigned)lround(r*255),(unsigned)lround(g*255),(unsigned)lround(b*255),(unsigned)lround(a*255)];
}
/* Used on explicit confirmation only. No switch or neighboring setting changes. */
static inline BOOL local_systemkeyboardunifier_validAppearanceColor(NSString *key,NSString *text){
 return local_systemkeyboardunifier_appearanceColorKey(key)&&local_systemkeyboardunifier_validPreference(key,text);
}
