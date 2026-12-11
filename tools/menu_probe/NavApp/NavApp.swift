import SwiftUI
private struct ShowNavKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues { var showNav: (() -> Void)? { get { self[ShowNavKey.self] } set { self[ShowNavKey.self] = newValue } } }
@main struct NavApp: App { var body: some Scene { WindowGroup { Home() } } }
func focusedThing() -> String {
    let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    return String(describing: w?.focusSystem?.focusedItem.map { type(of: $0) })
}
struct Home: View {
    @State var tab = 0; @State var nav = false; @FocusState var navFocus: Int?
    var body: some View {
        ZStack(alignment: .top) {
            Group { if tab == 2 { Text("settings").accessibilityIdentifier("settingsPage") } else { Grid() } }
                .padding(.top, nav ? 90 : 0)
                .environment(\.showNav, { if nav { NSLog("PROBEAPP exit"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { UIApplication.shared.perform(NSSelectorFromString("suspend")) } } else { NSLog("PROBEAPP show"); nav = true; navFocus = tab } })
            if nav {
                HStack { ForEach([0, 2], id: \.self) { t in Button(t == 0 ? "应用" : "设置") { tab = t }.focused($navFocus, equals: t).accessibilityIdentifier("tab\(t)") } }
                    .padding(.top, 30).focusSection()
                    .onExitCommand { NSLog("PROBEAPP nav exit"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { UIApplication.shared.perform(NSSelectorFromString("suspend")) } }
            }
        }
        .onAppear { if ProcessInfo.processInfo.environment["PROBE_SUSPEND"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSLog("PROBEAPP direct suspend"); UIApplication.shared.perform(NSSelectorFromString("suspend")) } } }
        .onChange(of: navFocus) { _, f in
            NSLog("PROBEAPP navFocus \(String(describing: f)) now=\(focusedThing())")
            if let f { tab = f; return }
            nav = false
        }
    }
}
struct Grid: View {
    @Environment(\.showNav) var showNav
    let apps = Array(0..<6)
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 64) {
            ForEach(Array(stride(from: 0, to: apps.count, by: 5)), id: \.self) { start in
                HStack(spacing: 56) { ForEach(apps[start..<min(start + 5, apps.count)], id: \.self) { i in
                    Button { } label: { Color.gray.frame(width: 300, height: 170) }.buttonStyle(.borderless).accessibilityIdentifier("app\(i)") } }
                    .frame(maxWidth: .infinity, alignment: .leading).focusSection()
            } }.padding(.horizontal, 80).padding(.vertical, 60) }
            .onExitCommand(perform: showNav)
    }
}

struct MenuCatcher: UIViewRepresentable {
    var enabled: Bool; var action: () -> Void
    final class V: UIView {
        var action: () -> Void = {}
        lazy var tap: UITapGestureRecognizer = { let t = UITapGestureRecognizer(target: self, action: #selector(fire)); t.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]; return t }()
        @objc func fire() { action() }
        override func didMoveToWindow() { super.didMoveToWindow(); if let w = window, tap.view !== w { w.addGestureRecognizer(tap) } }
    }
    func makeUIView(context: Context) -> V { V() }
    func updateUIView(_ v: V, context: Context) { v.action = action; v.tap.isEnabled = enabled }
}
