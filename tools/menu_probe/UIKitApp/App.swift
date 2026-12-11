import UIKit
@main class AppDelegate: UIResponder, UIApplicationDelegate {}
class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        let w = UIWindow(windowScene: scene as! UIWindowScene)
        let vc = UIViewController(); vc.view.backgroundColor = .darkGray
        let b = UIButton(type: .system); b.setTitle("Item", for: .normal); b.frame = CGRect(x: 200, y: 300, width: 300, height: 80); vc.view.addSubview(b)
        w.rootViewController = UINavigationController(rootViewController: vc); w.makeKeyAndVisible(); window = w
    }
}
