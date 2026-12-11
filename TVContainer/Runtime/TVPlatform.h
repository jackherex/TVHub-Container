#import <Foundation/Foundation.h>

// The same cache root is used by the installer and the pre-UIKit bootstrap.
NSURL *TVStorageRoot(void);
NSDictionary *TVReadSigningIdentity(void);
BOOL TVSaveSigningIdentity(NSData *certificate, NSString *password, NSError **error);
BOOL TVSaveSigningIdentityIfAbsent(NSData *certificate, NSString *password, NSError **error);
BOOL TVRemoveSigningIdentity(NSError **error);
BOOL TVRelaunch(void (^completion)(NSError *error));
/// 正在换进程（已经主动 suspend 退后台）：容器里的应用拦截 suspend 时要放行。
BOOL TVRelaunching(void);
/// 记一条「回到容器」的诊断记录（最近 10 条，显示在容器的设置页）。
void TVReturnLog(NSString *event);
NSString * _Nullable TVTopShelfLaunchFolder(NSURL *url);
void TVLaunchGuestFolder(NSString *folder, void (^completion)(NSError *error));
