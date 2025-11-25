import Flutter
import UIKit
import UserNotifications
import CallKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var callProvider: CXProvider?
  private var currentCallUUID: UUID?
  private var methodChannel: FlutterMethodChannel?
  // Store a payload received before the Dart handler is ready
  private var initialNotificationPayload: String?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Ensure the UNUserNotificationCenter delegate is set so iOS will
    // deliver notification responses to the Flutter engine callbacks.
    UNUserNotificationCenter.current().delegate = self
    // Setup a method channel to receive calls from Dart and to invoke
    // Dart when CallKit actions occur. The FlutterViewController may not
    // be available immediately on cold-start, so attempt to create the
    // channel now and also schedule a short retry on the main queue.
    func createMethodChannelIfPossible() {
      if let controller = window?.rootViewController as? FlutterViewController {
        methodChannel = FlutterMethodChannel(name: "coram_deo/platform", binaryMessenger: controller.binaryMessenger)
        methodChannel?.setMethodCallHandler { [weak self] call, result in
          // Provide a way for Dart to query any stored initial payload
          if call.method == "getInitialNotification" {
            // If not present in memory, check UserDefaults as a fallback
            if let payload = self?.initialNotificationPayload {
              result(payload)
              self?.initialNotificationPayload = nil
              UserDefaults.standard.removeObject(forKey: "coram_deo.initialNotificationPayload")
              return
            }
            if let stored = UserDefaults.standard.string(forKey: "coram_deo.initialNotificationPayload") {
              result(stored)
              UserDefaults.standard.removeObject(forKey: "coram_deo.initialNotificationPayload")
              return
            }
            result(nil)
            return
          }

          if call.method == "showFullScreenNotification" {
            if let args = call.arguments as? [String: Any] {
              let id = args["id"] as? Int ?? 0
              let title = args["title"] as? String ?? ""
              let body = args["body"] as? String ?? ""
              let payload = args["payload"] as? String
              self?.showFullScreenAlarm(id: id, title: title, body: body, payload: payload)
              result(nil)
              return
            }
          }

          if call.method == "scheduleNativeAlarm" {
            if let args = call.arguments as? [String: Any] {
              let id = args["id"] as? Int ?? 0
              let trigger = (args["triggerAtMillis"] as? NSNumber)?.doubleValue ?? 0.0
              let title = args["title"] as? String ?? "CoramDeo"
              let body = args["body"] as? String ?? "Time for your daily verse"
              let payload = args["payload"] as? String
              let tone = args["tone"] as? String
              self?.scheduleNativeIOSAlarm(id: id, triggerAtMillis: trigger, title: title, body: body, payload: payload, tonePath: tone)
              result(nil)
              return
            }
          }

          if call.method == "cancelNativeAlarm" {
            if let args = call.arguments as? [String: Any] {
              let id = args["id"] as? Int ?? 0
              self?.cancelNativeIOSAlarm(id: id)
              result(nil)
              return
            }
          }

          result(FlutterMethodNotImplemented)
        }
      }
    }

    createMethodChannelIfPossible()
    // Retry once on the next runloop in case the controller wasn't ready yet
    DispatchQueue.main.async {
      createMethodChannelIfPossible()
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Log when a notification is delivered while the app is in foreground.
  // This helps verify that the UNUserNotificationCenter delegate is wired.
  override func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       willPresent notification: UNNotification,
                                       withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    print("AppDelegate: willPresent notification id=\(notification.request.identifier) content=\(notification.request.content.userInfo)")
    // Present alert/banner, sound and badge by default when in foreground.
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }

  // Log when the user interacts with a delivered notification.
  override func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
    print("AppDelegate: didReceive response id=\(response.notification.request.identifier) action=\(response.actionIdentifier) userInfo=\(response.notification.request.content.userInfo)")
    // Extract payload and store it so Dart can retrieve it even if its
    // method handler hasn't been registered yet. Also attempt to invoke
    // the Dart handler if the channel is available.
    var payloadString: String? = nil
    if let p = response.notification.request.content.userInfo["payload"] as? String {
      payloadString = p
    } else if let data = try? JSONSerialization.data(withJSONObject: response.notification.request.content.userInfo), let json = String(data: data, encoding: .utf8) {
      payloadString = json
    }
    if let payload = payloadString {
      // store for later retrieval
      initialNotificationPayload = payload
      UserDefaults.standard.set(payload, forKey: "coram_deo.initialNotificationPayload")
      if let channel = methodChannel {
        channel.invokeMethod("onAlarmIntent", arguments: payload)
      }
    }
    completionHandler()
  }

  private func createCallProvider() -> CXProvider {
    let config = CXProviderConfiguration(localizedName: "CoramDeo")
    config.includesCallsInRecents = false
    config.supportsVideo = false
    if let url = Bundle.main.url(forResource: "example_alarm", withExtension: "mp3") {
      config.ringtoneSound = url.lastPathComponent
    }
    let provider = CXProvider(configuration: config)
    provider.setDelegate(self, queue: nil)
    return provider
  }

  private func showFullScreenAlarm(id: Int, title: String, body: String, payload: String?) {
    if callProvider == nil {
      callProvider = createCallProvider()
    }
    let uuid = UUID()
    currentCallUUID = uuid
    let update = CXCallUpdate()
    update.remoteHandle = CXHandle(type: .generic, value: title)
    update.hasVideo = false
    update.localizedCallerName = title
    callProvider?.reportNewIncomingCall(with: uuid, update: update, completion: { error in
      // Try to notify Dart so the Flutter UI can show the ringing screen
      if let channel = self.methodChannel {
        var payloadToSend: String = payload ?? ""
        // Pass through payload; Dart will decide how to show UI
        channel.invokeMethod("onAlarmIntent", arguments: payloadToSend)
      }
    })
  }

  // Schedule a native iOS local notification. If `tonePath` is provided
  // and the file can be copied into the app's Library/Sounds directory,
  // the notification will reference that sound by filename so it plays
  // even when the app is backgrounded or terminated.
  private func scheduleNativeIOSAlarm(id: Int, triggerAtMillis: Double, title: String, body: String, payload: String?, tonePath: String?) {
    let center = UNUserNotificationCenter.current()

    // Log entry with parameters for diagnostics
    print("scheduleNativeIOSAlarm called: id=\(id) trigger=\(triggerAtMillis) title=\(title) tonePath=\(tonePath ?? "(none)")")

    // Prepare the sound. By default use the system default sound.
    var sound = UNNotificationSound.default
    var usedCustomSoundName: String? = nil
    if let tone = tonePath {
      // tonePath may be a file:// URL or a plain file path. Try to copy
      // it into Library/Sounds so UNNotificationSound can reference it
      // by filename.
      let fm = FileManager.default
      if let library = fm.urls(for: .libraryDirectory, in: .userDomainMask).first {
        let soundsDir = library.appendingPathComponent("Sounds")
        do {
          if !fm.fileExists(atPath: soundsDir.path) {
            try fm.createDirectory(at: soundsDir, withIntermediateDirectories: true, attributes: nil)
            print("scheduleNativeIOSAlarm: created Sounds directory at \(soundsDir.path)")
          }
          var srcURL: URL? = nil
          if tone.starts(with: "file://") {
            srcURL = URL(string: tone)
          } else {
            srcURL = URL(fileURLWithPath: tone)
          }
          if let src = srcURL {
            let ext = src.pathExtension.isEmpty ? "caf" : src.pathExtension
            let destName = "alarm_\(id)_\(UUID().uuidString).\(ext)"
            let destURL = soundsDir.appendingPathComponent(destName)
            // Remove any existing file at destination
            try? fm.removeItem(at: destURL)
            try fm.copyItem(at: src, to: destURL)
            sound = UNNotificationSound(named: UNNotificationSoundName(destName))
            usedCustomSoundName = destName
            print("scheduleNativeIOSAlarm: copied custom tone from \(src.path) to \(destURL.path) and will use \(destName)")
          } else {
            print("scheduleNativeIOSAlarm: invalid tone src URL for tonePath=\(tone)")
          }
        } catch {
          // fallback to default sound if copy fails
          print("scheduleNativeIOSAlarm: failed to copy custom tone=\(tone) error=\(error)")
        }
      } else {
        print("scheduleNativeIOSAlarm: unable to locate Library directory to copy tone")
      }
    } else {
      print("scheduleNativeIOSAlarm: no custom tonePath provided; using default sound")
    }

    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    if let p = payload {
      content.userInfo = ["payload": p]
    }
    content.categoryIdentifier = "ALARM_CATEGORY"
    content.sound = sound

    let triggerDate = Date(timeIntervalSince1970: triggerAtMillis / 1000.0)
    let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: triggerDate)
    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)

    let identifier = "alarm_\(id)"
    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    center.add(request) { error in
      if let e = error {
        print("scheduleNativeIOSAlarm error scheduling request id=\(identifier): \(e)")
      } else {
        if let custom = usedCustomSoundName {
          print("scheduleNativeIOSAlarm: scheduled notification id=\(identifier) at \(triggerDate) using custom sound=\(custom)")
        } else {
          print("scheduleNativeIOSAlarm: scheduled notification id=\(identifier) at \(triggerDate) using default sound")
        }
      }
    }
  }

  private func cancelNativeIOSAlarm(id: Int) {
    let center = UNUserNotificationCenter.current()
    let identifier = "alarm_\(id)"
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
    center.removeDeliveredNotifications(withIdentifiers: [identifier])
  }
}

extension AppDelegate: CXProviderDelegate {
  func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    // User answered the incoming call (tapped the accept UI). Notify Dart.
    if let channel = methodChannel, let uuid = currentCallUUID {
      let info: [String: Any] = ["action": "accept", "uuid": uuid.uuidString]
      if let data = try? JSONSerialization.data(withJSONObject: info), let json = String(data: data, encoding: .utf8) {
        channel.invokeMethod("onAlarmIntent", arguments: json)
      }
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    if let channel = methodChannel, let uuid = currentCallUUID {
      let info: [String: Any] = ["action": "end", "uuid": uuid.uuidString]
      if let data = try? JSONSerialization.data(withJSONObject: info), let json = String(data: data, encoding: .utf8) {
        channel.invokeMethod("onAlarmIntent", arguments: json)
      }
    }
    action.fulfill()
  }

  func providerDidReset(_ provider: CXProvider) {}
}
