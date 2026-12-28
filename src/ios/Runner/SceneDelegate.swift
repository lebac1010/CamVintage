import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: options)
    if let s = options.shortcutItem { Arrivals.shared.put(["what": s.type]) }
    if !options.urlContexts.isEmpty { Arrivals.shared.open(options.urlContexts.map(\.url)) }
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: contexts)
    Arrivals.shared.open(contexts.map(\.url))
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    Arrivals.shared.collect()
  }

  override func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
    Arrivals.shared.put(["what": item.type])
    completionHandler(true)
  }
}
