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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HyflixDevice") {
      FlutterMethodChannel(name: "hyflix/device", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          guard call.method == "memoryMiB" else { return result(FlutterMethodNotImplemented) }
          result(Int(ProcessInfo.processInfo.physicalMemory >> 20))
        }
    }
  }
}
