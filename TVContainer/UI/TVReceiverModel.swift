import SwiftUI
import UIKit

struct TVReceiverPrompt: Identifiable {
    enum Kind { case pair, ipa, certificate, certificateApproval }
    let id: UUID
    let kind: Kind
    let title: String
    let message: String
    var action: String { kind == .pair ? "配对" : kind == .ipa ? "安装" : "导入" }
}

@MainActor
final class TVReceiverModel: ObservableObject {
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "sideTVStoreTCPEnabled"); reconcile() }
    }
    @Published private(set) var prompt: TVReceiverPrompt?
    @Published var fingerprintsHidden = false
    let server: TVTCPReceiver
    private weak var library: TVLibrary?
    private var active = false
    private var transfer: UUID?
    private var decision: CheckedContinuation<(Bool, String), Never>?

    /// Must match DEFAULT_PORT in the phone app (native/atv_core/src/container.rs).
    static let defaultPort: UInt16 = 47120

    init() {
        // TVHub: receiving is on by default so pairing from the phone works
        // right after the first launch. The user can still switch it off.
        enabled = UserDefaults.standard.object(forKey: "sideTVStoreTCPEnabled") as? Bool ?? true
        server = TVTCPReceiver(deviceName: TVReceiverDeviceName() ?? "",
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unavailable",
            defaultPort: TVReceiverModel.defaultPort)
        server.pair = { [weak self] id, name, fingerprint in
            guard let self, self.enabled, self.active, self.transfer == nil,
                  self.library?.busy == false, self.library?.error == nil, self.prompt == nil else { return false }
            let message = "「\(name)」请求配对。请先核对两边显示的指纹一致再同意。\n\n手机：\(TVReceiverKeychain.displayFingerprint(fingerprint))\n\nApple TV：\(TVReceiverKeychain.displayFingerprint(self.server.fingerprint))"
            return await self.ask(.init(id: id, kind: .pair, title: "和手机配对？", message: message)).0
        }
        server.reserve = { [weak self] id, header in
            guard let self, self.active, self.enabled, let library = self.library else { return "容器还没准备好接收文件，请在电视上打开它。" }
            guard !library.busy, library.error == nil, self.transfer == nil, self.prompt == nil else { return "容器正忙，请等当前操作完成再试。" }
            if header.action == "uploadIPA" && !TVInstaller.hasCertificate() { return "请先导入签名证书。" }
            self.transfer = id; library.busy = true
            library.status = "正在接收 \(header.filename)…"
            return nil
        }
        server.upload = { [weak self] id, header, file in
            guard let self else { return .failure("TVContainer is unavailable.") }
            return await self.importUpload(id: id, header: header, file: file)
        }
        server.query = { [weak self] id, header in
            guard let self else { return .failure("容器不可用。") }
            return await self.answer(id: id, header: header)
        }
        server.release = { [weak self] id in
            guard let self, self.transfer == id else { return }
            self.transfer = nil; self.library?.busy = false
            if self.library?.status.hasPrefix("正在接收") == true { self.library?.status = "传输结束。" }
        }
        server.disconnected = { [weak self] id in
            guard let self else { return }
            if self.prompt?.id == id { self.resolve(approved: false) }
        }
    }
    func attach(_ library: TVLibrary) { self.library = library; reconcile() }
    func setActive(_ active: Bool) { self.active = active; reconcile() }
    func changePort(_ port: UInt16?) {
        resolve(approved: false)
        server.configurePort(port)
        reconcile()
    }
    private func reconcile() {
        if enabled && active && library != nil {
            server.updateDeviceName(TVReceiverDeviceName() ?? "")
            server.start()
        }
        else { resolve(approved: false); server.stop() }
    }
    func forgetPeers() {
        resolve(approved: false); server.stop()
        do { try server.keychain.forgetPeers(); reconcile() }
        catch { library?.error = error.localizedDescription }
    }
    private func ask(_ request: TVReceiverPrompt) async -> (Bool, String) {
        guard prompt == nil, enabled, active, !Task.isCancelled else { return (false, "") }
        return await withCheckedContinuation { continuation in
            decision = continuation; prompt = request
            DispatchQueue.main.asyncAfter(deadline: .now() + (request.kind == .certificate ? 180 : 60)) { [weak self] in
                if self?.prompt?.id == request.id { self?.resolve(approved: false) }
            }
        }
    }
    func resolve(approved: Bool, password: String = "") {
        let continuation = decision
        decision = nil; prompt = nil
        continuation?.resume(returning: (approved, approved ? password : ""))
    }
    /// TVHub: list / info / delete requested by the paired phone.
    /// ⚠️ Deletion is confirmed on the phone before it is sent; the TLS peer is
    /// already approved, so no second prompt on the TV.
    private func answer(id: UUID, header: TVUploadHeader) async -> TVTransferResponse {
        guard enabled, active, let library else { return .failure("容器还没准备好，请在电视上打开它。") }
        switch header.action {
        case "listApps":
            library.reload()
            return .init(ok: true, message: "", apps: library.apps.map {
                TVRemoteApp(id: $0.id, name: $0.name, bundleId: $0.bundleID, version: $0.version)
            })
        case "info":
            library.reload()
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            return .init(ok: true, message: "", info: TVRemoteInfo(appVersion: version, deviceName: server.deviceName,
                certificateInstalled: TVInstaller.hasCertificate(), appCount: library.apps.count))
        case "deleteApp":
            guard !library.busy, transfer == nil, prompt == nil else { return .failure("容器正忙，请稍后再试。") }
            guard let app = library.apps.first(where: { $0.bundleID == header.bundleId }) else { return .failure("容器里没有这个应用。") }
            guard library.remove(app) else { return .failure(library.error ?? "删除失败。") }
            library.status = "已删除 \(app.name)。"
            return .init(ok: true, message: "已删除。")
        case "launchApp":
            // 手机商城的「打开」：直接打开容器里的这个应用，像 App Store 装完点打开一样。
            guard !library.busy, transfer == nil else { return .failure("容器正忙，请稍后再试。") }
            library.reload()
            guard let app = library.apps.first(where: { $0.bundleID == header.bundleId }) else { return .failure("容器里没有这个应用。") }
            // ⚠️ 打开应用会让容器进程重启。先把回复发出去再打开，不然手机收不到结果、以为失败了。
            Task { @MainActor in try? await Task.sleep(nanoseconds: 500_000_000); library.launch(app) }
            return .init(ok: true, message: "正在打开。")
        case "appIcon":
            // 手机「应用」页显示图标。一次只回一个缩略图：回复上限 16 KB，整个列表带图标放不下。
            guard let app = library.apps.first(where: { $0.bundleID == header.bundleId }) else { return .failure("容器里没有这个应用。") }
            guard let icon = app.icon, let data = TVIconThumbnail.jpeg(icon) else { return .init(ok: true, message: "") }
            return .init(ok: true, message: "", icon: data.base64EncodedString())
        default:
            return .failure("不支持的请求。")
        }
    }

    private func importUpload(id: UUID, header: TVUploadHeader, file: URL) async -> TVTransferResponse {
        guard transfer == id, enabled, active, let library, !Task.isCancelled else { return .failure("Transfer cancelled.") }
        do {
            if header.action == "uploadIPA" {
                library.status = "正在检查应用…"
                let name = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                    TVInstaller.incomingAppName(file) { name, error in
                        if let error { continuation.resume(throwing: error) }
                        else if let name { continuation.resume(returning: name) }
                        else { continuation.resume(throwing: TVTransferFailure("The IPA contains no readable app.")) }
                    }
                }
                guard enabled, active, !Task.isCancelled else { throw CancellationError() }
                // ⚠️ 发送方是已在电视上确认过、证书指纹固定的那部手机（TLS 双向认证），用户也是在手机上主动点的安装，
                //    每个应用再在电视上确认一次只是多按一下（用户反馈「好麻烦」）。超过 2 GiB 的仍然提醒，因为可能装失败。
                let approved = await library.confirmLargeInstallation(size: header.size, name: name)
                guard approved, !Task.isCancelled else { library.status = "已取消安装。"; return .failure("在电视上取消了安装。") }
                library.status = "正在准备并签名应用…"
                UserDefaults.standard.set(true, forKey: "SigningInProgress")
                defer { UserDefaults.standard.removeObject(forKey: "SigningInProgress") }
                // Once confirmed, retain the source until the native installer
                // finishes, even if the connection or listener is stopped.
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    TVInstaller.installArchive(file) { error in
                        if let error { continuation.resume(throwing: error) }
                        else { continuation.resume() }
                    }
                }
                library.reload(); library.status = "应用已安装。"
                return .init(ok: true, message: "已装进容器。")
            }
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            guard data.first == 0x30 else { throw TVTransferFailure("收到的不是 PKCS#12 签名证书。") }
            let replacing = TVInstaller.hasCertificate()
            // TVHub sends the password with the request. The paired, pinned phone
            // asks its user before sending, so a first import needs no TV prompt.
            // ⚠️ 替换已有证书仍要在电视上确认：换掉后旧证书签的应用要重新签。没带密码的也要在电视上输入密码。
            let hasPassword = header.password != nil
            let approved: (Bool, String) = (!replacing && hasPassword) ? (true, "") : await ask(.init(id: id, kind: hasPassword ? .certificateApproval : .certificate,
                title: replacing ? "替换签名证书？" : "导入签名证书？",
                message: replacing ? "手机发来了新的签名证书，会替换电视上现有的证书。证书保存在这台 Apple TV 的钥匙串里。"
                    : "手机发来了签名证书。证书保存在这台 Apple TV 的钥匙串里，容器用它给里面的应用签名。"))
            guard approved.0, !Task.isCancelled else { library.status = "已取消导入证书。"; return .failure("在电视上取消了导入。") }
            let password = header.password ?? approved.1
            if replacing { try TVInstaller.importCertificate(data, password: password) }
            else { try TVInstaller.importCertificateIfAbsent(data, password: password) }
            library.reload(); library.status = "签名证书已导入。"
            return .init(ok: true, message: "签名证书已导入。")
        } catch is CancellationError {
            library.status = "传输已取消。"
            return .failure("传输已取消。")
        } catch {
            library.status = "传输失败。"
            return .failure(error.localizedDescription)
        }
    }
}

struct TVReceiverPromptModifier: ViewModifier {
    @EnvironmentObject private var receiver: TVReceiverModel
    @State private var password = ""
    func body(content: Content) -> some View {
        content.alert(receiver.prompt?.title ?? "TVHub", isPresented: Binding(
            get: { receiver.prompt != nil }, set: { if !$0 { receiver.resolve(approved: false); password = "" } }),
            presenting: receiver.prompt) { prompt in
                if prompt.kind == .certificate {
                    SecureField("证书密码（可以为空）", text: $password)
                        .textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Button(prompt.action) { receiver.resolve(approved: true, password: password); password = "" }
                Button("取消", role: .cancel) { receiver.resolve(approved: false); password = "" }
            } message: { prompt in Text(prompt.message) }
            .onChange(of: receiver.prompt?.id) { _, _ in password = "" }
    }
}

struct TVReceiverSettings: View {
    @ObservedObject var receiver: TVReceiverModel
    @ObservedObject private var server: TVTCPReceiver
    @State private var forget = false
    @State private var editPort = false
    @State private var portText = ""
    @State private var portError: String?
    init(receiver: TVReceiverModel) { self.receiver = receiver; server = receiver.server }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Toggle("接收手机发来的应用", isOn: $receiver.enabled)
            Label(server.status, systemImage: server.running ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(server.running ? .green : .red)
            Label(server.connected ? "手机已连接" : "手机未连接",
                  systemImage: server.connected ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(server.connected ? .green : .red)
            Text("设备：\(server.deviceName.isEmpty ? "未知" : server.deviceName)")
            Text("端口：\(server.port.map(String.init) ?? "—")").monospacedDigit()
            if receiver.enabled {
                Text(server.port == nil ? "接收端启动后这里会显示端口。" : "手机会自动找到这个端口；找不到时，在手机上手动填这个端口。")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 24) {
                Button("更改端口") {
                    portText = server.requestedPort.map(String.init) ?? ""
                    portError = nil; editPort = true
                }
                Button("自动选择端口") { portError = nil; receiver.changePort(nil) }
            }
            .disabled(!receiver.enabled)
            if let portError { Text(portError).foregroundStyle(.red) }
            Text("更改端口会中断正在进行的传输。重启后沿用上次成功的端口。")
                .font(.caption).foregroundStyle(.secondary)
            if !server.fingerprint.isEmpty {
                Text("连接指纹：\(receiver.fingerprintsHidden ? String(repeating: "•••••••• ", count: 8).trimmingCharacters(in: .whitespaces) : TVReceiverKeychain.displayFingerprint(server.fingerprint))")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Text("传应用时请让容器停在这个界面。在手机上打开 TVHub →「应用」→「连接容器」。手机和电视要在同一个 Wi-Fi。")
                .foregroundStyle(.secondary)
            Text("第一次连接时，电视会弹出配对请求，核对指纹后同意即可。之后每次导入证书都会在电视上再确认一次。")
                .foregroundStyle(.secondary)
            Button("忘记已配对的手机") { forget = true }
        }
        .alert("更改端口", isPresented: $editPort) {
            TextField("1–65535", text: $portText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("使用这个端口") {
                let value = portText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty, value.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                      let port = UInt16(value), port > 0 else {
                    portError = "请输入 1 到 65535 之间的整数。"; return
                }
                portError = nil; receiver.changePort(port)
            }
            Button("取消", role: .cancel) {}
        } message: { Text("端口范围 1–65535。正在进行的传输会中断。") }
        .alert("忘记已配对的手机？", isPresented: $forget) {
            Button("忘记", role: .destructive) { receiver.forgetPeers() }
            Button("取消", role: .cancel) {}
        } message: { Text("手机下次连接需要重新配对。签名证书会保留。") }
    }
}

/// 给手机看的应用图标缩略图：160×96（和电视上一样是横向），JPEG，压到 9 KB 以内（base64 后仍在 16 KB 帧里）。
enum TVIconThumbnail {
    static func jpeg(_ image: UIImage) -> Data? {
        let size = CGSize(width: 160, height: 96)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let thumb = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let s = max(size.width / image.size.width, size.height / image.size.height)
            let w = image.size.width * s, h = image.size.height * s
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
        for q in [0.8, 0.6, 0.4, 0.25] as [CGFloat] {
            if let d = thumb.jpegData(compressionQuality: q), d.count <= 9 * 1024 { return d }
        }
        return nil
    }
}
