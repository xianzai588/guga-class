import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    private func destination(_ contexts: Set<UIOpenURLContext>) -> String? {
        contexts.lazy.map { $0.url }.first {
            $0.scheme == "gugaschedule" && ($0.host == "timetable" || $0.host == "exams")
        }?.host
    }

    override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        (UIApplication.shared.delegate as? AppDelegate)?.initialDestination = destination(connectionOptions.urlContexts)
        super.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let target = destination(contexts) {
            (UIApplication.shared.delegate as? AppDelegate)?.navigation?.invokeMethod(target, arguments: nil)
        } else {
            super.scene(scene, openURLContexts: contexts)
        }
    }
}
