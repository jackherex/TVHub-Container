#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../../LiveContainer/LCSharedUtils.h"
#import "../../LiveContainer/utils.h"

// Preserve native guest focus and Back/Select behavior. A long Play/Pause press,
// or a Back press the guest leaves unhandled (it would exit to the Home Screen),
// returns to the library; UIKit routes all other presses to the guest.
@interface TVRemoteReturn : NSObject
+ (instancetype)shared;
- (void)returnToLibrary:(UILongPressGestureRecognizer *)gesture;
- (void)returnNow;
@end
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
- (void)tv_pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    if (!hasMenuPress(presses)) return [self tv_pressesBegan:presses withEvent:event];
    NSSet *rest = withoutMenu(presses);
    if (rest.count) [self tv_pressesBegan:rest withEvent:event];
}
- (void)tv_pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    if (!hasMenuPress(presses)) return [self tv_pressesEnded:presses withEvent:event];
    NSSet *rest = withoutMenu(presses);
    if (rest.count) [self tv_pressesEnded:rest withEvent:event];
    [TVRemoteReturn.shared returnNow];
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
@implementation UIWindow(TVContainerRemote)
- (void)tv_makeKeyAndVisible {
    addReturnGesture(self);
    [self tv_makeKeyAndVisible];
}
@end
__attribute__((constructor)) static void installTVRemoteHooks(void) {
    swapApplication(@selector(pressesBegan:withEvent:), @selector(tv_pressesBegan:withEvent:));
    swapApplication(@selector(pressesEnded:withEvent:), @selector(tv_pressesEnded:withEvent:));
    swapApplication(@selector(pressesCancelled:withEvent:), @selector(tv_pressesCancelled:withEvent:));
    method_exchangeImplementations(class_getInstanceMethod(UIWindow.class, @selector(makeKeyAndVisible)),
                                   class_getInstanceMethod(UIWindow.class, @selector(tv_makeKeyAndVisible)));
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
            if ([scene isKindOfClass:UIWindowScene.class])
                for (UIWindow *window in ((UIWindowScene *)scene).windows) addReturnGesture(window);
    });
}
