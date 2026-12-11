#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <signal.h>
#import "../../LiveContainer/LCSharedUtils.h"
#import "../../LiveContainer/utils.h"
#import "../Runtime/TVPlatform.h"

// Preserve native guest focus and Back/Select behavior. A long Play/Pause press,
// or a Back press the guest leaves unhandled (it would exit to the Home Screen),
// returns to the library; UIKit routes all other presses to the guest.
@interface TVRemoteReturn : NSObject
+ (instancetype)shared;
- (void)returnToLibrary:(UILongPressGestureRecognizer *)gesture;
- (void)returnNow;
- (void)returnNow:(NSString *)trigger;
@end
static BOOL returning = NO;
static NSDate *lastMenu;
// 最近一次按下返回键的时间（不管应用自己有没有处理）。用来认出「长按返回回到桌面」。
static NSDate *lastMenuDown;

// 「再按一次返回键」的提示条，显示 2 秒后淡出。
static void showExitHint(void) {
    UIWindow *window = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class])
            for (UIWindow *w in ((UIWindowScene *)scene).windows) if (w.isKeyWindow) window = w;
    if (!window) return;
    [[window viewWithTag:0x7476] removeFromSuperview];
    UIVisualEffectView *hint = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    hint.tag = 0x7476;
    hint.layer.cornerRadius = 28;
    hint.clipsToBounds = YES;
    UILabel *label = [UILabel new];
    label.text = @"再按一次返回键，回到 TVHub 容器";
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:30 weight:UIFontWeightSemibold];
    [label sizeToFit];
    CGSize size = CGSizeMake(label.bounds.size.width + 80, 76);
    hint.frame = CGRectMake((window.bounds.size.width - size.width) / 2, window.bounds.size.height - size.height - 90, size.width, size.height);
    label.center = CGPointMake(size.width / 2, size.height / 2);
    [hint.contentView addSubview:label];
    hint.userInteractionEnabled = NO;
    hint.alpha = 0;
    [window addSubview:hint];
    [UIView animateWithDuration:0.2 animations:^{ hint.alpha = 1; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.3 animations:^{ hint.alpha = 0; } completion:^(BOOL done) { [hint removeFromSuperview]; }];
    });
}

@implementation TVRemoteReturn
+ (instancetype)shared {
    static TVRemoteReturn *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [TVRemoteReturn new]; });
    return instance;
}
- (void)returnToLibrary:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    [self returnNow];
}
- (void)returnNow {
    [self returnNow:@"长按播放键"];
}
- (void)returnNow:(NSString *)trigger {
    TVReturnLog([NSString stringWithFormat:@"%@ → 回容器", trigger]);
    returning = YES;
    [NSUserDefaults.lcUserDefaults setObject:@"ui" forKey:@"selected"];
    [NSUserDefaults.lcUserDefaults removeObjectForKey:@"selectedContainer"];
    [NSUserDefaults.lcUserDefaults synchronize];
    [LCSharedUtils launchToGuestAppWithClassicMode:0];
}
@end
static void addReturnGesture(UIWindow *window) {
    if (objc_getAssociatedObject(window, @selector(tv_makeKeyAndVisible))) return;
    UILongPressGestureRecognizer *gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:TVRemoteReturn.shared action:@selector(returnToLibrary:)];
    gesture.allowedPressTypes = @[@(UIPressTypePlayPause)];
    gesture.minimumPressDuration = 2;
    gesture.cancelsTouchesInView = NO;
    [window addGestureRecognizer:gesture];
    objc_setAssociatedObject(window, @selector(tv_makeKeyAndVisible), gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// ⚠️ 应用在自己的最顶层按返回（Menu）时，这一下没人处理，会一路传到 UIApplication，tvOS 就把整个进程退到桌面——
//    而应用是跑在容器进程里的，所以用户「退出应用」直接回了桌面，回不到容器（用户实测 TubeHaus）。
//    这里只拦截「应用自己没处理、已经传到 UIApplication 的返回键」，改成回到容器；应用内部的返回（退上一页）不受影响。
static BOOL hasMenuPress(NSSet<UIPress *> *presses) {
    for (UIPress *press in presses) if (press.type == UIPressTypeMenu) return YES;
    return NO;
}
static NSSet<UIPress *> *withoutMenu(NSSet<UIPress *> *presses) {
    return [presses objectsPassingTest:^BOOL(UIPress *press, BOOL *stop) { return press.type != UIPressTypeMenu; }];
}
@implementation UIApplication(TVContainerRemote)
- (void)tv_sendEvent:(UIEvent *)event {
    if (event.type == UIEventTypePresses)
        for (UIPress *press in ((UIPressesEvent *)event).allPresses)
            if (press.type == UIPressTypeMenu && press.phase == UIPressPhaseBegan) lastMenuDown = [NSDate date];
    [self tv_sendEvent:event];
}
- (void)tv_pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    if (!hasMenuPress(presses)) return [self tv_pressesBegan:presses withEvent:event];
    NSSet *rest = withoutMenu(presses);
    if (rest.count) [self tv_pressesBegan:rest withEvent:event];
}
- (void)tv_pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    if (!hasMenuPress(presses)) return [self tv_pressesEnded:presses withEvent:event];
    NSSet *rest = withoutMenu(presses);
    if (rest.count) [self tv_pressesEnded:rest withEvent:event];
    // ⚠️ 用户要求：退出前要二次确认。第一次只提示，2 秒内再按一次才回容器，免得误按丢掉应用里的进度。
    if (lastMenu && -lastMenu.timeIntervalSinceNow < 2.0) {
        lastMenu = nil;
        [TVRemoteReturn.shared returnNow:@"连按两次返回"];
    } else {
        lastMenu = [NSDate date];
        showExitHint();
    }
}
- (void)tv_pressesCancelled:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    if (!hasMenuPress(presses)) return [self tv_pressesCancelled:presses withEvent:event];
    NSSet *rest = withoutMenu(presses);
    if (rest.count) [self tv_pressesCancelled:rest withEvent:event];
}
@end
// ⚠️ UIApplication 可能没自己实现 presses*（继承自 UIResponder）。直接交换会改掉 UIResponder 的实现，
//    所有控件的按键都会被拦截。先把方法加到 UIApplication 上再换，只影响 UIApplication。
static void swapApplication(SEL original, SEL replacement) {
    Class cls = UIApplication.class;
    Method orig = class_getInstanceMethod(cls, original), repl = class_getInstanceMethod(cls, replacement);
    if (class_addMethod(cls, original, method_getImplementation(repl), method_getTypeEncoding(repl)))
        class_replaceMethod(cls, replacement, method_getImplementation(orig), method_getTypeEncoding(orig));
    else
        method_exchangeImplementations(orig, repl);
}
// ⚠️ 有些应用在最顶层自己处理返回键，然后调用私有的 -[UIApplication suspend] 把自己退到桌面
//    （按返回时上面的拦截收不到）。这时应用已经决定要退出了，直接回容器，不再二次确认。
@implementation UIApplication(TVContainerSuspend)
- (void)tv_suspend {
    // 换进程时容器自己会先 suspend 退后台（见 TVRelaunch），这一下要按系统原样执行，不能再当成「应用要退出」。
    if (TVRelaunching()) return [self tv_suspend];
    [TVRemoteReturn.shared returnNow:@"应用自己退出（suspend）"];
    // 3 秒后进程还活着 = 重启没成功：按应用本来的意思退到桌面，不能把用户卡在应用里。
    //（进了后台会被下面的兜底结束，下次打开容器显示主屏。）
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        TVReturnLog(@"3 秒内没有重启，退到桌面");
        returning = NO;
        [self tv_suspend];
    });
}
@end
// ⚠️ 兜底：应用还是被退到了桌面（比如按了电视键）。容器进程只是挂起，下次从桌面打开容器会直接回到这个应用，
//    用户反馈「打开容器又是刚才的软件」。所以应用一进后台，就记下「下次显示容器主屏」并结束进程。
//    先给应用 1 秒保存自己的数据（它们一般也在进入后台时保存）。
static void watchBackground(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (returning) { TVReturnLog(@"重启途中进了后台"); return; }
        // ⚠️ 有些应用在最顶层自己吃掉返回键，连按两次也退不出（用户实测），用户只好长按返回——系统直接回桌面。
        //    刚按过返回键（3 秒内）就进了后台 = 长按返回：当成「回容器」，在后台换进程会把容器重新打开。
        //    电视键（主屏幕键）系统不发给应用，不会走这里，按电视键仍然只是回桌面。
        if (lastMenuDown && -lastMenuDown.timeIntervalSinceNow < 3.0) {
            lastMenuDown = nil;
            [TVRemoteReturn.shared returnNow:@"长按返回回到桌面"];
            return;
        }
        TVReturnLog(@"应用进了后台 → 结束，下次打开显示容器主屏");
        [NSUserDefaults.lcUserDefaults setObject:@"ui" forKey:@"selected"];
        [NSUserDefaults.lcUserDefaults removeObjectForKey:@"selectedContainer"];
        [NSUserDefaults.lcUserDefaults synchronize];
        __block UIBackgroundTaskIdentifier task = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:^{ kill(getpid(), SIGKILL); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            (void)task;
            kill(getpid(), SIGKILL);
        });
    }];
}
@implementation UIWindow(TVContainerRemote)
- (void)tv_makeKeyAndVisible {
    addReturnGesture(self);
    [self tv_makeKeyAndVisible];
}
@end
__attribute__((constructor)) static void installTVRemoteHooks(void) {
    swapApplication(@selector(sendEvent:), @selector(tv_sendEvent:));
    swapApplication(@selector(pressesBegan:withEvent:), @selector(tv_pressesBegan:withEvent:));
    swapApplication(@selector(pressesEnded:withEvent:), @selector(tv_pressesEnded:withEvent:));
    swapApplication(@selector(pressesCancelled:withEvent:), @selector(tv_pressesCancelled:withEvent:));
    // suspend 是私有方法，系统版本里没有就不换。
    SEL suspend = NSSelectorFromString(@"suspend");
    if (class_getInstanceMethod(UIApplication.class, suspend)) swapApplication(suspend, @selector(tv_suspend));
    watchBackground();
    method_exchangeImplementations(class_getInstanceMethod(UIWindow.class, @selector(makeKeyAndVisible)),
                                   class_getInstanceMethod(UIWindow.class, @selector(tv_makeKeyAndVisible)));
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
            if ([scene isKindOfClass:UIWindowScene.class])
                for (UIWindow *window in ((UIWindowScene *)scene).windows) addReturnGesture(window);
    });
}
