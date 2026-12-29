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

  /// Large screens turn with the phone, the others stand upright. iOS 27 asks here instead of asking the app delegate.
  @available(iOS 27.0, *)
  override func supportedInterfaceOrientations(for scene: UIWindowScene) -> UIInterfaceOrientationMask {
    Screen.turns(scene) ? .all : .portrait
  }

  /// The same news as below, for the versions before iOS 26. Nothing above to call here either.
  override func windowScene(
    _ scene: UIWindowScene, didUpdate previous: UICoordinateSpace, interfaceOrientation: UIInterfaceOrientation, traitCollection: UITraitCollection
  ) {
    if #available(iOS 26.0, *) { return }
    if #available(iOS 16.0, *) { scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    Screen.told?()
  }

  /// Opening and closing an iPhone Duo moves the app to another screen, with other rules about turning.
  @available(iOS 26.0, *)
  override func windowScene(_ scene: UIWindowScene, didUpdateEffectiveGeometry previous: UIWindowScene.Geometry) {
    // Flutter only declares this one: there is nothing above to call.
    scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    Screen.told?()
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
