// 和 TVContainer/Guest/TVRemoteHooks.m 同样的拦截逻辑（实验用，PROBE_HOOK=1 才装）。
// 「回到容器」在这里换成界面上显示 RETURNED，提示条显示 HINT。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
static NSDate *lastMenu;
static void mark(NSString *ident, NSString *text) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            NSInteger tag = [ident isEqualToString:@"returned"] ? 4242 : 4243;
            UILabel *l = (UILabel *)[w viewWithTag:tag];
            if (!l) { l = [[UILabel alloc] initWithFrame:CGRectMake(100, tag == 4242 ? 100 : 200, 600, 80)]; l.tag = tag; [w addSubview:l]; }
            l.text = text; l.accessibilityIdentifier = ident;
        }
}
static void returnNow(void) { mark(@"returned", @"RETURNED"); }
static BOOL hasMenu(NSSet<UIPress *> *p) { for (UIPress *x in p) if (x.type == UIPressTypeMenu) return YES; return NO; }
static NSSet *noMenu(NSSet<UIPress *> *p) { return [p objectsPassingTest:^BOOL(UIPress *x, BOOL *s) { return x.type != UIPressTypeMenu; }]; }
@implementation UIApplication (Probe)
- (void)probe_pressesBegan:(NSSet<UIPress *> *)p withEvent:(UIPressesEvent *)e {
    if (!hasMenu(p)) return [self probe_pressesBegan:p withEvent:e];
    NSSet *r = noMenu(p); if (r.count) [self probe_pressesBegan:r withEvent:e];
}
- (void)probe_pressesEnded:(NSSet<UIPress *> *)p withEvent:(UIPressesEvent *)e {
    if (!hasMenu(p)) return [self probe_pressesEnded:p withEvent:e];
    NSSet *r = noMenu(p); if (r.count) [self probe_pressesEnded:r withEvent:e];
    if (lastMenu && -lastMenu.timeIntervalSinceNow < 2.0) { lastMenu = nil; returnNow(); }
    else { lastMenu = [NSDate date]; mark(@"hint", @"HINT"); }
}
- (void)probe_pressesCancelled:(NSSet<UIPress *> *)p withEvent:(UIPressesEvent *)e {
    if (!hasMenu(p)) return [self probe_pressesCancelled:p withEvent:e];
    NSSet *r = noMenu(p); if (r.count) [self probe_pressesCancelled:r withEvent:e];
}
- (void)probe_suspend { returnNow(); }
@end
static void swap(SEL o, SEL n) {
    Class c = UIApplication.class; Method om = class_getInstanceMethod(c, o), nm = class_getInstanceMethod(c, n);
    if (class_addMethod(c, o, method_getImplementation(nm), method_getTypeEncoding(nm))) class_replaceMethod(c, n, method_getImplementation(om), method_getTypeEncoding(om));
    else method_exchangeImplementations(om, nm);
}
__attribute__((constructor)) static void install(void) {
    if (!getenv("PROBE_HOOK")) return;
    swap(@selector(pressesBegan:withEvent:), @selector(probe_pressesBegan:withEvent:));
    swap(@selector(pressesEnded:withEvent:), @selector(probe_pressesEnded:withEvent:));
    swap(@selector(pressesCancelled:withEvent:), @selector(probe_pressesCancelled:withEvent:));
    SEL suspend = NSSelectorFromString(@"suspend");
    if (class_getInstanceMethod(UIApplication.class, suspend)) swap(suspend, @selector(probe_suspend));
}
