// 实验：tvOS 上「重新打开自己」的几种做法，哪种能让系统真的再把应用打开。
// 每次启动把计数 +1 显示出来；PROBE_RELAUNCH=方法名 时，启动 2 秒后用该方法重启自己（系统重新拉起的进程没有这个环境变量，不会循环）。
#import <UIKit/UIKit.h>
#include <signal.h>
@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (void)openApplicationWithBundleIdentifier:(NSString *)b configuration:(id)c completionHandler:(void (^)(BOOL, NSError *))h;
- (void)openApplicationWithBundleIdentifier:(NSString *)b usingConfiguration:(id)c completionHandler:(void (^)(BOOL, NSError *))h;
- (BOOL)openApplicationWithBundleID:(NSString *)b;
@end
static void lsOpen(void (^done)(BOOL, NSError *)) {
    id ws = [NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace];
    id cfg = [NSClassFromString(@"_LSOpenConfiguration") new];
    NSString *me = NSBundle.mainBundle.bundleIdentifier;
    if ([ws respondsToSelector:@selector(openApplicationWithBundleIdentifier:configuration:completionHandler:)])
        [ws openApplicationWithBundleIdentifier:me configuration:cfg completionHandler:done];
    else
        [ws openApplicationWithBundleIdentifier:me usingConfiguration:cfg completionHandler:done];
}
static void relaunch(NSString *m) {
    if ([m isEqual:@"ls_kill"]) {           // 容器现在的做法
        lsOpen(^(BOOL ok, NSError *e) { dispatch_async(dispatch_get_main_queue(), ^{ if (ok) kill(getpid(), SIGKILL); }); });
    } else if ([m isEqual:@"ls_exit"]) {    // 同样请求，但正常退出而不是被杀
        lsOpen(^(BOOL ok, NSError *e) { dispatch_async(dispatch_get_main_queue(), ^{ if (ok) exit(0); }); });
    } else if ([m isEqual:@"ls_delay_kill"]) { // 请求后等 1 秒再结束
        lsOpen(^(BOOL ok, NSError *e) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ kill(getpid(), SIGKILL); }); });
    } else if ([m isEqual:@"suspend_then_ls"]) { // 先退到后台，再请求打开自己，然后结束
        [UIApplication.sharedApplication performSelector:NSSelectorFromString(@"suspend")];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            lsOpen(^(BOOL ok, NSError *e) { dispatch_async(dispatch_get_main_queue(), ^{ kill(getpid(), SIGKILL); }); });
        });
    } else if ([m hasPrefix:@"nowait_"]) {   // 发出请求后不等回复，过 N 毫秒就结束
        int ms = [[m substringFromIndex:7] intValue];
        lsOpen(^(BOOL ok, NSError *e) {});
        if (ms == 0) kill(getpid(), SIGKILL);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)ms * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ kill(getpid(), SIGKILL); });
    } else if ([m hasPrefix:@"suspend_nowait"]) { // 先退到后台，等 N 毫秒，再发请求并立刻结束
        int ms = m.length > 15 ? [[m substringFromIndex:15] intValue] : 800;
        [UIApplication.sharedApplication performSelector:NSSelectorFromString(@"suspend")];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)ms * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            lsOpen(^(BOOL ok, NSError *e) {});
            kill(getpid(), SIGKILL);
        });
    } else if ([m isEqual:@"openurl_self"]) {   // 用自己的网址打开自己，然后结束
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"probe-relaunch://x"] options:@{} completionHandler:^(BOOL ok) { kill(getpid(), SIGKILL); }];
    } else if ([m isEqual:@"kill_only"]) {  // 对照：只结束不请求
        kill(getpid(), SIGKILL);
    }
}
@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    NSInteger n = [NSUserDefaults.standardUserDefaults integerForKey:@"launches"] + 1;
    [NSUserDefaults.standardUserDefaults setInteger:n forKey:@"launches"];
    [NSUserDefaults.standardUserDefaults synchronize];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *vc = [UIViewController new];
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(100, 100, 800, 100)];
    l.text = [NSString stringWithFormat:@"launch %ld", (long)n];
    l.accessibilityIdentifier = @"count";
    [vc.view addSubview:l];
    self.window.rootViewController = vc;
    [self.window makeKeyAndVisible];
    NSString *m = NSProcessInfo.processInfo.environment[@"PROBE_RELAUNCH"];
    if ([NSProcessInfo.processInfo.environment[@"PROBE_RESET"] length]) [NSUserDefaults.standardUserDefaults setInteger:1 forKey:@"launches"], l.text = @"launch 1";
    if (m.length) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ relaunch(m); });
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); } }
