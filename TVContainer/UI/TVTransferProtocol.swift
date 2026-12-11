import Foundation

struct TVTransferFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct TVUploadHeader: Codable, Equatable {
    static let largeIPAWarningThreshold: Int64 = 2 * 1024 * 1024 * 1024
    let version: Int
    let action: String
    let filename: String
    let size: Int64
    // TVHub extensions (all optional, so protocol-1 senders still decode).
    /// deleteApp / launchApp: the guest's bundle identifier.
    var bundleId: String? = nil
    /// uploadP12: the PKCS#12 password, sent over the mutually authenticated TLS
    /// channel so the user does not have to type it with the Siri Remote.
    var password: String? = nil

    /// Actions that carry no payload and are answered directly.
    static let queryActions: Set<String> = ["listApps", "info", "deleteApp", "launchApp", "appIcon"]
    var isQuery: Bool { Self.queryActions.contains(action) }

    func validate() throws {
        guard version == 1 else { throw TVTransferFailure("不支持的传输协议版本。") }
        if isQuery {
            guard size == 0 else { throw TVTransferFailure("查询请求不能带文件。") }
            if action == "deleteApp" || action == "launchApp" || action == "appIcon" {
                guard let bundleId, !bundleId.isEmpty, bundleId.utf8.count <= 255 else { throw TVTransferFailure("缺少要操作的应用。") }
            }
            return
        }
        guard action == "uploadIPA" || action == "uploadP12" else { throw TVTransferFailure("Unsupported transfer action.") }
        guard !filename.isEmpty, filename.utf8.count <= 200,
              !filename.contains("/"), !filename.contains("\\"), filename != ".", filename != "..",
              filename.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw TVTransferFailure("Invalid transfer filename.")
        }
        let limit: Int64 = action == "uploadIPA" ? .max : 4 * 1024 * 1024
        guard size > 0, size <= limit else { throw TVTransferFailure("The incoming file exceeds the allowed size or is empty.") }
        // The action chooses the importer. Validate actual contents there rather
        // than rejecting a valid IPA/P12 because a sender renamed its file.
    }
}

struct TVRemoteApp: Codable, Equatable {
    let id: String
    let name: String
    let bundleId: String
    let version: String
}

struct TVRemoteInfo: Codable, Equatable {
    let appVersion: String
    let deviceName: String
    let certificateInstalled: Bool
    let appCount: Int
}

struct TVTransferResponse: Codable, Equatable {
    let ok: Bool
    let message: String
    var apps: [TVRemoteApp]? = nil
    var info: TVRemoteInfo? = nil
    /// appIcon: a small JPEG thumbnail, base64. Kept well under the 16 KB frame limit.
    var icon: String? = nil
    static func failure(_ message: String) -> Self { .init(ok: false, message: message) }
}

enum TVTransferProtocol {
    static let maximumHeaderLength = 16 * 1024
    static func length(_ bytes: Data) throws -> Int {
        guard bytes.count == 4 else { throw TVTransferFailure("Incomplete frame length.") }
        let length = bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard length > 0, length <= maximumHeaderLength else { throw TVTransferFailure("Invalid JSON frame length.") }
        return Int(length)
    }
    static func frame<T: Encodable>(_ message: T) throws -> Data {
        let json = try JSONEncoder().encode(message)
        guard !json.isEmpty, json.count <= maximumHeaderLength else { throw TVTransferFailure("JSON message is too large.") }
        let length = UInt32(json.count)
        var result = Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255), UInt8((length >> 8) & 255), UInt8(length & 255)])
        result.append(json)
        return result
    }
    static func header(_ bytes: Data) throws -> TVUploadHeader {
        guard !bytes.isEmpty, bytes.count <= maximumHeaderLength else { throw TVTransferFailure("Invalid request header.") }
        let header: TVUploadHeader
        do { header = try JSONDecoder().decode(TVUploadHeader.self, from: bytes) }
        catch { throw TVTransferFailure("Invalid JSON request header.") }
        try header.validate()
        return header
    }
    static func displayName(_ input: String) -> String {
        String(String.UnicodeScalarView(input.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(120)))
    }
}
