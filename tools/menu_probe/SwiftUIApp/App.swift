import SwiftUI
@main struct ProbeApp: App {
    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.environment["PROBE_SUSPENDER"] != nil {
                // 模拟「自己处理返回键、调用 suspend 退到桌面」的应用。
                NavigationStack { List { Button("Item A") {} } }
                    .onExitCommand { UIApplication.shared.perform(NSSelectorFromString("suspend")) }
            } else {
                NavigationStack { List { Button("Item A") {}; Button("Item B") {} }.navigationTitle("Probe") }
            }
        }
    }
}
