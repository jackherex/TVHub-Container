import UIKit

struct TVGuest: Identifiable, Hashable {
    // 按文件夹 id 判等（图标图片不参与），供「应用信息」页导航用。
    static func == (a: TVGuest, b: TVGuest) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    let id: String
    let name: String
    let bundleID: String
    let version: String
    let icon: UIImage?

    var artworkAspectRatio: CGFloat {
        guard let icon, icon.size.width > 0, icon.size.height > 0 else { return 5 / 3 }
        return icon.size.width / icon.size.height
    }
}
