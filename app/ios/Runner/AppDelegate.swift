import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // The audio bridge is not a pub plugin: it lives in Runner so it can link the
    // engine's C ABI directly.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DhwoniAudioPlugin") {
      DhwoniAudioPlugin.register(with: registrar)
    }
  }
}
