import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        DiagnosticLogStore.shared.startSession()
        CrashReporter.install()
        // 首次启动时若 Documents/IdentityImport 里有证书，自动导入到 Keychain，CarPlay 才能启动。
        if (try? AccessoryIdentityStore.load()) == nil {
            _ = try? AccessoryIdentityStore.importFromDocuments()
        }
        RideRecorder.shared.prepare()
        LocationService.shared.setBackgroundRecordingEnabled(SettingsStore.shared.backgroundRecording)
        VehicleStore.shared.applyBindingForSelectedVehicle()
        Theme.shared.apply(nil)
        UIApplication.shared.isIdleTimerDisabled = false
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "RideDeck", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func applicationWillTerminate(_ application: UIApplication) {
        DiagnosticLogStore.shared.markCleanExit()
        DiagnosticLogStore.shared.flush()
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = MainTabBarController()
        Theme.shared.apply(window)
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        RenderState.setBackground(false)
        DiagnosticLogStore.shared.markForeground()
        DiagnosticLogStore.shared.flush()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        RenderState.setBackground(true)
        DiagnosticLogStore.shared.markBackground()
        DiagnosticLogStore.shared.flush()
    }

    func sceneWillTerminate(_ scene: UIScene) {
        DiagnosticLogStore.shared.markCleanExit()
        DiagnosticLogStore.shared.flush()
    }
}
