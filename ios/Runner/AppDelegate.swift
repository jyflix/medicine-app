import AudioToolbox
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var bell: SystemSoundID = 0

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets medicine reminders show while the app is open.
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    keepHealthDataOutOfBackups()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The app keeps everything in Application Support: prescriptions, dose history, the basket. It
  /// stays on this phone, as on Android, where backups are switched off in the manifest.
  private func keepHealthDataOutOfBackups() {
    let files = FileManager.default
    guard var folder = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    else { return }
    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    var rules = URLResourceValues()
    rules.isExcludedFromBackup = true
    try? folder.setResourceValues(rules)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // The other side of it is lib/core/services/bell.dart.
    let channel = FlutterMethodChannel(
      name: "pharmacy/bell", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "ring":
        result(self?.ring() ?? false)
      case "stayAwake":
        UIApplication.shared.isIdleTimerDisabled = call.arguments as? Bool ?? false
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Rings for new work as loud as the phone rings, and not at all with its side switch on
  /// silent. An app cannot see that switch, so the answer is only whether it has the sound.
  private func ring() -> Bool {
    if bell == 0, let sound = Bundle.main.url(forResource: "new_work", withExtension: "wav") {
      AudioServicesCreateSystemSoundID(sound as CFURL, &bell)
    }
    if bell != 0 { AudioServicesPlayAlertSound(bell) }
    return bell != 0
  }
}
