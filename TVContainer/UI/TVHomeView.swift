import SwiftUI
import UIKit

/// 「按返回键显示顶部导航栏」：各页最上层用它接住返回键。
private struct TVShowNavKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    var showTVNav: (() -> Void)? {
        get { self[TVShowNavKey.self] }
        set { self[TVShowNavKey.self] = newValue }
    }
}

/// ⚠️ 用户要求像 Apple TV 原生 App：顶部导航栏平时不显示，内容铺满；在页面最上层按返回键才出现，
///    焦点落到导航栏上，往下回到内容时导航栏收起；导航栏显示时再按返回才退出容器。
///    「从网址安装」页按用户要求去掉（电视上输网址很难用，应用都从手机传）；tvcontainer://install 链接仍然弹出安装页。
struct TVHomeView: View {
    @EnvironmentObject private var library: TVLibrary
    @State private var selectedTab = 0
    @State private var installURL = ""
    @State private var showInstall = false
    @State private var showNav = false
    @FocusState private var navFocus: Int?

    private var tabs: [(Int, String, String)] {
        var t = [(0, "应用", "square.grid.2x2"), (2, "设置", "gearshape")]
#if DEBUG
        t.append((3, "Logs", "doc.text.magnifyingglass"))
#endif
        return t
    }

    /// 退到桌面，和系统按返回退出一样（Flutter 等也是这样退出的）。
    private func exitContainer() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            UIApplication.shared.perform(NSSelectorFromString("suspend"))
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                switch selectedTab {
                case 2: TVSettingsView()
#if DEBUG
                case 3: TVCrashLogsView()
#endif
                default: TVAppsView()
                }
            }
            .padding(.top, showNav ? 90 : 0)
            .environment(\.showTVNav, {
                if showNav { return exitContainer() }
                withAnimation(.easeOut(duration: 0.2)) { showNav = true }
                navFocus = selectedTab
            })
            if showNav {
                HStack(spacing: 12) {
                    ForEach(tabs, id: \.0) { tab in
                        Button { selectedTab = tab.0 } label: { Label(tab.1, systemImage: tab.2) }
                            .focused($navFocus, equals: tab.0)
                    }
                }
                .padding(.top, 30)
                .focusSection()
                // ⚠️ 导航栏显示时按返回 = 退出容器。不接住的话 SwiftUI 只是把焦点丢掉（导航栏收起、什么都没选中），
                //    要再按一次才退出（tvOS 26.5 模拟器 tools/menu_probe NavProbe 实测）。
                .onExitCommand { exitContainer() }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: navFocus) { _, focus in
            // 焦点停在哪个标签就切到哪页（原生标签栏也是这样）；离开导航栏就收起。
            if let focus { selectedTab = focus } else { withAnimation(.easeOut(duration: 0.2)) { showNav = false } }
        }
        .onAppear { if library.apps.isEmpty { showNav = true } }
        .sheet(isPresented: $showInstall) { TVInstallView(url: $installURL) }
        .alert("TVHub 容器", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button("好") { library.error = nil }
        } message: { Text(library.error ?? "") }
        .onOpenURL { url in
            if let folder = TVTopShelfLaunchFolder(url) {
                selectedTab = 0
                library.launchFromTopShelf(folder)
                return
            }
            guard url.scheme?.lowercased() == "tvcontainer", url.host == "install",
                  let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value else { return }
            installURL = value
            showInstall = true
        }
    }
}

struct TVAppsView: View {
    @EnvironmentObject private var library: TVLibrary
    @Environment(\.showTVNav) private var showNav
    @State private var pendingDeletion: TVGuest?
    @State private var info: TVGuest?
    // 和 Apple TV 主屏幕一样：一行 5 个横向图标。
    private let perRow = 5
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 64) {
                    // ⚠️ 用户要求去掉顶部的「TVHub 容器 · N 个应用」标题和底部的操作提示，只留应用图标。
                    if library.apps.isEmpty {
                        VStack(spacing: 24) {
                            Image(systemName: "appletv").font(.system(size: 80))
                            Text("还没有应用").font(.title2.bold())
                            Text("在手机上打开 TVHub，从「商城」或「应用」把 App 传进来。")
                                .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity, minHeight: 420)
                    } else {
                        // ⚠️ 不用 LazyVGrid：焦点从第一行第 2 个往下，正下方没有图标就下不去，要先按左再按下
                        //    （用户实测）。每一行是一个 focusSection，往下会进到下一行里离得最近的图标。
                        ForEach(rows, id: \.first!.id) { row in
                            HStack(spacing: 56) {
                                ForEach(row) { app in
                                    Button { library.launch(app) } label: { TVAppTile(app: app) }
                                        .buttonStyle(.borderless)
                                        .frame(width: 300)
                                        .disabled(library.busy)
                                        // 长按（按住确认键）出编辑菜单，跟 Apple TV 主屏幕一样。
                                        .contextMenu {
                                            Button("打开", systemImage: "play.fill") { library.launch(app) }
                                            Button("应用信息", systemImage: "info.circle") { info = app }
                                            Button("删除应用", systemImage: "trash", role: .destructive) { pendingDeletion = app }
                                        }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .focusSection()
                        }
                    }
                }.padding(.horizontal, 80).padding(.vertical, 60)
            }
            .onExitCommand(perform: showNav)
            .navigationDestination(item: $info) { TVAppDetailView(app: $0) }
            .modifier(TVDeleteAppConfirmation(app: $pendingDeletion))
        }
    }

    private var rows: [[TVGuest]] {
        stride(from: 0, to: library.apps.count, by: perRow).map { Array(library.apps[$0..<min($0 + perRow, library.apps.count)]) }
    }
}

/// 一个应用的图标：横向圆角图，获得焦点时放大浮起、名字出现在下面（Apple TV 主屏幕的样子）。
struct TVAppTile: View {
    let app: TVGuest
    @Environment(\.isFocused) private var focused
    var body: some View {
        VStack(spacing: 14) {
            Group {
                if let icon = app.icon {
                    Image(uiImage: icon).resizable().interpolation(.high).scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(white: 0.28), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                        Text(String(app.name.prefix(1))).font(.system(size: 72, weight: .semibold)).foregroundStyle(.white)
                    }
                }
            }
            .frame(width: 300, height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .hoverEffect(.highlight)
            Text(app.name).font(.callout).lineLimit(1).frame(width: 300)
                .opacity(focused ? 1 : 0)
        }
        .accessibilityElement(children: .combine)
    }
}

struct TVAppDetailView: View {
    let app: TVGuest
    @EnvironmentObject private var library: TVLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDeletion: TVGuest?
    @FocusState private var launchFocused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            if let icon = app.icon {
                Image(uiImage: icon).resizable().scaledToFit()
                    .frame(width: 300, height: 300 / app.artworkAspectRatio)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                Image(systemName: "app.fill").font(.system(size: 90)).foregroundStyle(.blue)
            }
            Text(app.name).font(.largeTitle.bold())
            Text("\(app.bundleID) · \(app.version)").foregroundStyle(.secondary)
            HStack(spacing: 36) {
                Button("打开", systemImage: "play.fill") { library.launch(app) }
                    .focused($launchFocused).disabled(library.busy)
                Button("删除应用", systemImage: "trash", role: .destructive) { pendingDeletion = app }.disabled(library.busy)
            }
            Text("按播放/暂停键打开。在应用里长按播放/暂停键 2 秒可回到容器。")
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: 1000, alignment: .leading)
        }
        .padding(80).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .onAppear { launchFocused = true }
        .onPlayPauseCommand { library.launch(app) }
        .modifier(TVDeleteAppConfirmation(app: $pendingDeletion) { dismiss() })
    }
}

private struct TVDeleteAppConfirmation: ViewModifier {
    @EnvironmentObject private var library: TVLibrary
    @Binding var app: TVGuest?
    var onDeleted: () -> Void = {}

    func body(content: Content) -> some View {
        content.alert(app.map { "删除「\($0.name)」？" } ?? "删除应用？", isPresented: Binding(
            get: { app != nil }, set: { if !$0 { app = nil } }), presenting: app) { guest in
            Button("删除应用和数据", role: .destructive) {
                if library.remove(guest) { onDeleted() }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("会删除这个应用和它保存在电视上的数据。") }
    }
}

struct TVOperationStatus: View {
    @EnvironmentObject private var library: TVLibrary
    var body: some View {
        if !library.status.isEmpty {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 24) {
                    if library.busy && !library.downloading { ProgressView() }
                    Text(library.status).foregroundStyle(.secondary)
                    if library.downloading { Button("取消下载") { library.cancelDownload() } }
                }
                if library.downloading {
                    TVDownloadProgressView(progress: library.downloadProgress)
                }
            }
        }
    }
}

struct TVInstallView: View {
    @EnvironmentObject private var library: TVLibrary
    @Binding var url: String
    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Label("从网址安装", systemImage: "arrow.down.circle").font(.largeTitle.bold())
            Text("输入已解密的 tvOS IPA 的直接下载地址，或包含一个 IPA 的 ZIP。").foregroundStyle(.secondary)
            TextField("https://example.com/app.ipa", text: $url)
                .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(library.busy)
            Button("下载并安装", systemImage: "arrow.down.to.line") { library.install(url) }
                .disabled(library.busy || url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !library.certificateInstalled {
                Label("安装应用前要先导入签名证书（用手机发过来最方便）。", systemImage: "key").foregroundStyle(.orange)
            }
            TVOperationStatus()
            Spacer()
        }.padding(80).frame(maxWidth: 1400, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct TVSettingsView: View {
    @EnvironmentObject private var library: TVLibrary
    @Environment(\.showTVNav) private var showNav
    @EnvironmentObject private var receiver: TVReceiverModel
    @State private var certificateURL = ""
    @State private var password = ""
    @State private var confirmRemove = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    Text("设置").font(.largeTitle.bold())
                    TVSettingsGroup("和手机连接", icon: "network") {
                        TVReceiverSettings(receiver: receiver)
                    }
                    TVSettingsGroup("签名证书", icon: "key") {
                        Label(library.certificateInstalled ? "已导入签名证书" : "还没有签名证书",
                              systemImage: library.certificateInstalled ? "checkmark.seal.fill" : "exclamationmark.circle")
                            .foregroundStyle(library.certificateInstalled ? .green : .orange)
                        Text("最方便的方式：在手机上的 TVHub里点「把证书发到电视」。也可以在这里输入 P12 的下载地址。证书保存在这台 Apple TV 的钥匙串里。")
                            .foregroundStyle(.secondary)
                        TextField("https://example.com/certificate.p12", text: $certificateURL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(library.busy)
                        SecureField("证书密码（可以为空）", text: $password).disabled(library.busy)
                        HStack(spacing: 36) {
                            Button("下载证书", systemImage: "key.fill") {
                                library.importCertificate(certificateURL, password: password)
                                password = ""
                            }.disabled(library.busy || certificateURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            if library.certificateInstalled {
                                Button("移除证书", role: .destructive) { confirmRemove = true }.disabled(library.busy)
                            }
                        }
                        TVOperationStatus()
                    }
                    if let log = UserDefaults.standard.stringArray(forKey: "tvReturnLog"), !log.isEmpty {
                        // 诊断：应用里按返回、退出时容器做了什么（排查「退到桌面而不是回容器」）。
                        TVSettingsGroup("最近的返回记录", icon: "list.bullet.rectangle") {
                            ForEach(log.reversed(), id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
                        }
                    }
                    TVSettingsGroup("存储空间", icon: "internaldrive") {
                        Text("电视空间不足时，tvOS 可能会清掉容器里的应用和数据。请保留原始 IPA，重要数据另外备份。").foregroundStyle(.secondary)
                    }
                    NavigationLink { TVWorthCheckingOutView() } label: {
                        Label("相关开源项目", systemImage: "qrcode")
                    }
                    Text("TVHub 容器 · 基于 TVContainer / LiveContainer（AGPL-3.0）· tvOS 17+").font(.caption).foregroundStyle(.secondary)
                }.padding(80).frame(maxWidth: 1400, alignment: .leading)
            }
            .onExitCommand(perform: showNav)
            .alert("移除签名证书？", isPresented: $confirmRemove) {
                Button("移除", role: .destructive) { library.removeCertificate() }
                Button("取消", role: .cancel) {}
            } message: { Text("之后安装应用前要重新导入。") }
        }
        .background(TVSettingsRemoteControl { receiver.fingerprintsHidden.toggle() }.frame(width: 0, height: 0))
    }
}

private struct TVSettingsGroup<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(_ title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Label(title, systemImage: icon).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(36)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .focusSection()
    }
}

private struct TVSettingsRemoteControl: UIViewControllerRepresentable {
    let action: () -> Void
    func makeUIViewController(context: Context) -> Controller { Controller(action: action) }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.action = action }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.removeGesture() }

    final class Controller: UIViewController {
        var action: () -> Void
        private var gesture: UILongPressGestureRecognizer?
        init(action: @escaping () -> Void) { self.action = action; super.init(nibName: nil, bundle: nil) }
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard gesture == nil, let window = view.window else { return }
            let gesture = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            gesture.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
            gesture.minimumPressDuration = 2
            gesture.cancelsTouchesInView = false
            window.addGestureRecognizer(gesture)
            self.gesture = gesture
        }
        override func viewWillDisappear(_ animated: Bool) { removeGesture(); super.viewWillDisappear(animated) }
        func removeGesture() {
            if let gesture { gesture.view?.removeGestureRecognizer(gesture) }
            gesture = nil
        }
        @objc private func held(_ gesture: UILongPressGestureRecognizer) {
            if gesture.state == .began { action() }
        }
    }
}
