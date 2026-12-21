static UILabel *Label(NSString *text){UILabel *l=[UILabel new];l.text=text;return l;}
static void Reset(){
#ifdef DYYY_RESOURCE_NATIVE
 for(unsigned i=0;i<4;i++) values[i]=nil;
#else
 nAssoc=0;memset(associated,0,sizeof(associated));memset(values,0,sizeof(values));
#endif
}
static void expect(UILabel *l,NSString *wanted,const char *label){CHECK([l.text isEqualToString:wanted],label);}
int main(void){
 Reset();UILabel *l=Label(@"首页");DYYYApplyTabTitle(l,NO,YES);expect(l,@"首页","empty configuration keeps native");CHECK(l.writes==1,"no redundant same-title write");
 Reset();values[0]=@"首页";l=Label(@"首页");for(unsigned i=0;i<1000;i++)DYYYApplyTabTitle(l,NO,YES);expect(l,@"首页","same native custom title stable");CHECK(l.writes==1,"1000 identical title applications zero writes");CHECK(!l.superview.layoutRequests,"no async parent re-layout");
 Reset();values[0]=@"我的主页";l=Label(@"首页");DYYYApplyTabTitle(l,NO,YES);for(unsigned i=0;i<1000;i++)DYYYApplyTabTitle(l,NO,YES);expect(l,@"我的主页","custom title remains stable");CHECK(l.writes==2,"custom title applied once");
 values[0]=@"新标题";DYYYApplyTabTitle(l,NO,YES);expect(l,@"新标题","configuration update visible without rebuilding label");values[0]=nil;DYYYApplyTabTitle(l,NO,YES);expect(l,@"首页","clear restores original title");
 Reset();values[0]=@"朋友";values[1]=@"首页";UILabel *home=Label(@"首页"),*friend=Label(@"朋友");for(unsigned i=0;i<1000;i++){DYYYApplyTabTitle(home,NO,YES);DYYYApplyTabTitle(friend,NO,YES);}expect(home,@"朋友","home/friend swap no cascade");expect(friend,@"首页","friend/home swap no cascade");CHECK(home.writes==2&&friend.writes==2,"swapped titles not rewritten per layout");
 Reset();values[0]=@"HOME";values[1]=@"FRIEND";l=Label(@"首页");DYYYApplyTabTitle(l,NO,YES);l.text=@"朋友";DYYYApplyTabTitle(l,NO,YES);expect(l,@"FRIEND","native reuse into different tab identity");
 Reset();values[0]=@"朋友";l=Label(@"首页");UIView *button=[UIView new];button.accessibilityLabel=@"首页";l.superview=button;DYYYApplyTabTitle(l,NO,YES);l.text=@"朋友";DYYYApplyTabTitle(l,NO,YES);expect(l,@"朋友","native button identity preferred over rewritten text");values[0]=nil;DYYYApplyTabTitle(l,NO,YES);expect(l,@"首页","button identity clears swapped title");CHECK(button.layoutRequests==0,"parent gets no self-triggered layout");
 Reset();values[0]=@"HOME";values[1]=@"FRIEND";l=Label(@"朋友");button=[UIView new];button.accessibilityLabel=@"首页";l.superview=button;DYYYApplyTabTitle(l,NO,YES);expect(l,@"HOME","parent native identity wins conflicting label on first layout");
 Reset();values[0]=@"HOME";values[1]=@"FRIEND";home=Label(@"首页");friend=Label(@"朋友");DYYYApplyTabTitle(home,YES,YES);DYYYApplyTabTitle(friend,YES,YES);expect(home,@"HOME","feed homeOnly transforms home");expect(friend,@"朋友","feed homeOnly never changes friends");DYYYApplyTabTitle(home,YES,NO);expect(home,@"首页","disable feed custom title restores native");
 Reset();values[0]=@"HOME";l=Label(@"首页");DYYYApplyTabTitle(l,NO,YES);UILabel *replacement=Label(@"首页");DYYYApplyTabTitle(replacement,NO,YES);expect(replacement,@"HOME","replacement label receives current configuration");
 Reset();l=Label(@"陌生入口");values[0]=@"HOME";DYYYApplyTabTitle(l,NO,YES);expect(l,@"陌生入口","unknown title untouched");CHECK(l.writes==1,"unknown title no redundant write");
 Reset();l=Label(nil);DYYYApplyTabTitle(l,NO,YES);CHECK(l.text==nil&&l.writes==1,"nil native title untouched");
 Reset();values[0]=@"HOME";l=Label(@"首页");UIView *parent=[UIView new];parent.superview=parent;l.superview=parent;DYYYApplyTabTitle(l,NO,YES);expect(l,@"HOME","parent cycle lookup is bounded");
 printf("RESOURCE_TITLES_PASS checks=%u failures=%u\n",checks,failures);return failures?1:0;
}
