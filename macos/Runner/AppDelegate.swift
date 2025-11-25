import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  var platformChannel: FlutterMethodChannel?
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    // Setup method channel to receive showFullScreenNotification calls from Dart
    if let controller = NSApplication.shared.windows.first?.contentViewController as? FlutterViewController,
       let messenger = controller.engine?.binaryMessenger {
      platformChannel = FlutterMethodChannel(name: "coram_deo/platform", binaryMessenger: messenger)
      platformChannel?.setMethodCallHandler({ call, result in
        if call.method == "showFullScreenNotification" {
          if let args = call.arguments as? [String: Any], let payload = args["payload"] as? String {
            // Bring app to front and forward payload to Flutter via the same channel
            NSApp.activate(ignoringOtherApps: true)
            // Forward payload to Dart so NotificationService can handle it
            self.platformChannel?.invokeMethod("onAlarmIntent", arguments: payload)
            result(nil)
            return
          }
        }
        result(FlutterMethodNotImplemented)
      })
    }
  }
}
