import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        DiagnosticLogStore.shared.startSession()
        CrashReporter.install()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        DiagnosticLogStore.shared.append("[启动] App 启动 version=\(version)，自动启动=\(SettingsStore.shared.autoStartOnLaunch ? "开" : "关")")
        // 首次启动时若 Documents/IdentityImport 里有证书，自动导入到 Keychain，CarPlay 才能启动。
        if (try? AccessoryIdentityStore.load()) == nil {
            if (try? AccessoryIdentityStore.loadFromBundle()) == nil {
                do {
                    _ = try AccessoryIdentityStore.importFromDocuments()
                    DiagnosticLogStore.shared.append("[启动] 已从 Documents/IdentityImport 导入 MFi 身份")
                } catch {
                    DiagnosticLogStore.shared.append("[启动] 未找到 MFi 身份：\(error.localizedDescription)")
                }
            } else {
                DiagnosticLogStore.shared.append("[启动] 使用 App 内置的 MFi 身份")
            }
        } else {
            DiagnosticLogStore.shared.append("[启动] 使用 Keychain 中的 MFi 身份")
        }
        RideRecorder.shared.prepare()
        LocationService.shared.setBackgroundRecordingEnabled(SettingsStore.shared.backgroundRecording)
        VehicleStore.shared.removeBuiltInPresetsIfNeeded()
        VehicleOutputPreferenceStore().migrateLegacy(to: VehicleStore.shared.selectedVehicle.id)
        VehicleStore.shared.migrateLegacyInstrumentModels()
        let vehicleID = VehicleStore.shared.selectedVehicle.id
        TelemetryService.shared.applyLeanMount(LeanMountPreferences().mount(for: vehicleID))
        VehicleStore.shared.applyBindingForSelectedVehicle()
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
        RideRecorder.shared.checkpoint()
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
        Theme.shared.apply(to: window)
        if #available(iOS 17.0, *) {
            scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (scene: UIWindowScene, _: UITraitCollection) in
                guard scene.activationState != .background else { return }
                Theme.shared.updateSystemAppearance(scene.traitCollection.userInterfaceStyle)
            }
        }
        window.rootViewController = MainTabBarController()
        window.makeKeyAndVisible()
        self.window = window
    }

    // iOS 16 trait observation fallback; on newer iOS only observe the appearance trait.
    func windowScene(_ windowScene: UIWindowScene, didUpdate previousCoordinateSpace: UICoordinateSpace,
                     interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
                     traitCollection previousTraitCollection: UITraitCollection) {
        if #available(iOS 17.0, *) { return }
        let style = windowScene.traitCollection.userInterfaceStyle
        guard windowScene.activationState != .background, style != previousTraitCollection.userInterfaceStyle else { return }
        Theme.shared.updateSystemAppearance(style)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        RenderState.setBackground(false)
        if let scene = scene as? UIWindowScene {
            Theme.shared.updateSystemAppearance(scene.traitCollection.userInterfaceStyle)
        }
        DiagnosticLogStore.shared.markForeground()
        DiagnosticLogStore.shared.flush()
    }

    func sceneDidBecomeActive(_ scene: UIScene) { CarPlayService.shared.foregrounded() }

    func sceneWillResignActive(_ scene: UIScene) { CarPlayService.shared.resigningActive() }

    func sceneDidEnterBackground(_ scene: UIScene) {
        RideRecorder.shared.checkpoint()
        CarPlayService.shared.backgrounded()
        RenderState.setBackground(true)
        DiagnosticLogStore.shared.markBackground()
        DiagnosticLogStore.shared.flush()
    }

    func sceneWillTerminate(_ scene: UIScene) {
        DiagnosticLogStore.shared.markCleanExit()
        DiagnosticLogStore.shared.flush()
    }
}
