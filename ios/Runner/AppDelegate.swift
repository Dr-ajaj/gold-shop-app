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
    let channel = FlutterMethodChannel(
      name: "goldshop/free_version",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "expirationDate":
        result(AppDelegate.provisionExpiryMillis())
      case "openUrl":
        guard let s = call.arguments as? String, let url = URL(string: s),
          UIApplication.shared.canOpenURL(url)
        else { result(false); return }
        UIApplication.shared.open(url) { ok in result(ok) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// ExpirationDate of embedded.mobileprovision (ms since epoch), nil if absent.
  static func provisionExpiryMillis() -> NSNumber? {
    guard let path = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
      let data = FileManager.default.contents(atPath: path),
      let text = String(data: data, encoding: .isoLatin1),
      let start = text.range(of: "<?xml"),
      let end = text.range(of: "</plist>")
    else { return nil }
    let xml = String(text[start.lowerBound..<end.upperBound])
    guard let plistData = xml.data(using: .isoLatin1),
      let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil)
        as? [String: Any],
      let date = plist["ExpirationDate"] as? Date
    else { return nil }
    return NSNumber(value: Int64(date.timeIntervalSince1970 * 1000))
  }
}
