import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    private func destination(_ contexts: Set<UIOpenURLContext>) -> String? {
        for context in contexts {
            let url = context.url
            guard url.scheme == "gugaschedule", let host = url.host else { continue }
            if host == "timetable" || host == "exams" { return host }
        }
        return nil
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
