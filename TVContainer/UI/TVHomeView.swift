import SwiftUI
import UIKit

struct TVHomeView: View {
    @EnvironmentObject private var library: TVLibrary
    @State private var selectedTab = 0
    @State private var installURL = ""
    @State private var showProjects = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TabView(selection: $selectedTab) {
            TVAppsView(showProjects: $showProjects).tabItem { Label("应用", systemImage: "square.grid.2x2") }.tag(0)
            TVInstallView(url: $installURL).tabItem { Label("从网址安装", systemImage: "arrow.down.circle") }.tag(1)
            TVSettingsView().tabItem { Label("设置", systemImage: "gearshape") }.tag(2)
#if DEBUG
            TVCrashLogsView().tabItem { Label("Logs", systemImage: "doc.text.magnifyingglass") }.tag(3)
#endif
        }
        .disabled(showProjects)
        .overlay {
            ZStack {
                if showProjects {
                    Color.black.opacity(0.65).ignoresSafeArea()
                        .transition(.opacity)
                    TVWorthCheckingOutView()
                        .frame(width: 1400, height: 800)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 32))
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
                        .onExitCommand { showProjects = false }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(showProjects)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.18) : .spring(response: 0.32, dampingFraction: 0.88), value: showProjects)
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
            selectedTab = 1
        }
    }
}

struct TVAppsView: View {
    @EnvironmentObject private var library: TVLibrary
    @State private var pendingDeletion: TVGuest?
    @State private var info: TVGuest?
    @Binding var showProjects: Bool
    // 和 Apple TV 主屏幕一样：一行 5 个横向图标。
    private let columns = Array(repeating: GridItem(.fixed(300), spacing: 56), count: 5)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("TVHub 容器").font(.title2.bold())
                        Text("\(library.apps.count) 个应用").foregroundStyle(.secondary)
                        Spacer()
                        Button { showProjects = true } label: {
                            Image(systemName: "qrcode").font(.system(size: 24, weight: .medium)).frame(width: 28, height: 28)
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .accessibilityLabel("Worth checking out").accessibilityIdentifier("worthCheckingOut")
                    }
                    if library.apps.isEmpty {
                        VStack(spacing: 24) {
                            Image(systemName: "appletv").font(.system(size: 80))
                            Text("还没有应用").font(.title2.bold())
                            Text("在手机上打开 TVHub，从「商城」或「应用」把 App 传进来。")
                                .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity, minHeight: 420)
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 64) {
                            ForEach(library.apps) { app in
                                Button { library.launch(app) } label: { TVAppTile(app: app) }
                                    .buttonStyle(.borderless)
                                    .disabled(library.busy)
                                    // 长按（按住确认键）出编辑菜单，跟 Apple TV 主屏幕一样。
                                    .contextMenu {
                                        Button("打开", systemImage: "play.fill") { library.launch(app) }
                                        Button("应用信息", systemImage: "info.circle") { info = app }
                                        Button("删除应用", systemImage: "trash", role: .destructive) { pendingDeletion = app }
                                    }
                            }
                        }
                    }
                    Label("在应用里按返回键退到最上层、或长按播放/暂停键 2 秒，就会回到这里。长按应用图标可以删除。",
                          systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }.padding(.horizontal, 80).padding(.vertical, 50)
            }
            .navigationDestination(item: $info) { TVAppDetailView(app: $0) }
            .modifier(TVDeleteAppConfirmation(app: $pendingDeletion))
        }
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
                    TVSettingsGroup("存储空间", icon: "internaldrive") {
                        Text("电视空间不足时，tvOS 可能会清掉容器里的应用和数据。请保留原始 IPA，重要数据另外备份。").foregroundStyle(.secondary)
                    }
                    Text("TVHub 容器 · 基于 TVContainer / LiveContainer（AGPL-3.0）· tvOS 17+").font(.caption).foregroundStyle(.secondary)
                }.padding(80).frame(maxWidth: 1400, alignment: .leading)
            }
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
