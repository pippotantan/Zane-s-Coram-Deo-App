import 'dart:async';
import 'dart:io' show Platform;
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'bible_api_service.dart';
import '../models/verse_model.dart';
import 'package:hive/hive.dart';
import '../models/alarm_model.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

// Suppress prefer_const_constructors suggestions in this file where
// some platform constructors are not const across plugin versions.
// ignore_for_file: prefer_const_constructors

class NotificationService {
  NotificationService._internal();
  static final NotificationService instance = NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  String? _initialPayload;

  Future<void> initialize() async {
    if (_initialized) return;
    // ...existing code...
    final darwinCategory = DarwinNotificationCategory(
      'ALARM_CATEGORY',
        actions: [
          DarwinNotificationAction.plain('SNOOZE_5', 'Snooze 5m'),
          DarwinNotificationAction.plain('SNOOZE_10', 'Snooze 10m'),
          DarwinNotificationAction.plain('SNOOZE_15', 'Snooze 15m'),
          DarwinNotificationAction.plain('STOP', 'Stop'),
        ],
    );

    final darwin = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
      notificationCategories: <DarwinNotificationCategory>[darwinCategory],
    );

    final android = AndroidInitializationSettings('@mipmap/ic_launcher');
    final settings = InitializationSettings(android: android, iOS: darwin, macOS: darwin);
    await _plugin.initialize(settings, onDidReceiveNotificationResponse: (response) async {
      // When the user taps the notification or an action button, forward
      // the payload to our internal handler so the app can navigate or
      // perform the requested action. Some plugin/platform versions
      // populate `payload` or expose the data via `response.notificationResponse`.
      try {
        String? payload;
        try {
          payload = response.payload;
        } catch (_) {
          try {
            payload = (response as dynamic).notificationResponse?.payload as String?;
          } catch (_) {
            payload = null;
          }
        }
        if (payload != null && payload.isNotEmpty) {
          _handleNotificationResponse(payload);
        }
      } catch (e) {
        // ignore errors handling response, but log for diagnostics
        print('[NotificationService] onDidReceiveNotificationResponse error: $e');
      }
    });
    // Explicitly request permissions on Android
    if (Platform.isAndroid) {
      try {
        await _platformChannel.invokeMethod('requestPostNotifications');
        await _platformChannel.invokeMethod('requestExactAlarmPermission');
        await _platformChannel.invokeMethod('requestFullScreenIntentPermission');
      } catch (e) {
        print('NotificationService: Android permission request error: $e');
      }
    }
    // Explicitly request permissions on iOS/macOS to ensure the user
    // has granted alert/badge/sound — some environments behave more
    // reliably if we call the platform-specific permission API.
    try {
      if (Platform.isIOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        if (ios != null) {
          final granted = await ios.requestPermissions(alert: true, badge: true, sound: true);
          // ignore: avoid_print
          print('NotificationService: iOS requestPermissions -> $granted');
        }
      }
      if (Platform.isMacOS) {
        final macosImpl = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
        if (macosImpl != null) {
          final granted = await macosImpl.requestPermissions(alert: true, badge: true, sound: true);
          // ignore: avoid_print
          print('NotificationService: macOS requestPermissions -> $granted');
        }
      }
    } catch (e) {
      // ignore errors requesting permissions, but log for diagnostics
      // ignore: avoid_print
      print('NotificationService: permission request error: $e');
    }
    // Request exact alarm permission on Android 12+
    if (Platform.isAndroid) {
      try {
        await _platformChannel.invokeMethod('requestExactAlarmPermission');
      } catch (_) {}
      // Request full screen intent permission on Android 14+
      try {
        await _platformChannel.invokeMethod('requestFullScreenIntentPermission');
      } catch (_) {}
    }
    // Request POST_NOTIFICATIONS runtime permission on Android 13+
    if (Platform.isAndroid) {
      try {
        await _platformChannel.invokeMethod('requestPostNotifications');
      } catch (_) {}
    }
    // Capture payload if app was launched from a notification
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details != null) {
        String? launchPayload;
        try {
          launchPayload = details.notificationResponse?.payload;
        } catch (_) {}
        if (launchPayload == null) {
          try {
            // Some plugin versions expose a top-level `payload` on the details
            launchPayload = (details as dynamic).payload as String?;
          } catch (_) {}
        }
        if (launchPayload != null && launchPayload.isNotEmpty) {
          _initialPayload = launchPayload;
          print('[NotificationService] _initialPayload set from getNotificationAppLaunchDetails: $_initialPayload');
        } else {
          print('[NotificationService] getNotificationAppLaunchDetails: No valid payload found, not setting _initialPayload.');
        }
      }
    } catch (e) {
      print('[NotificationService] getNotificationAppLaunchDetails error: $e');
    }
    await _configureLocalTimeZone();
    // Listen for native-to-Dart intents (Android/iOS) forwarded via MethodChannel
    try {
      _platformChannel.setMethodCallHandler((call) async {
        if (call.method == 'onAlarmIntent') {
          final args = call.arguments;
          if (args is String) {
            _handleNotificationResponse(args);
          }
        }
      });
      // Ask the native side if it stored an initial notification payload
      try {
        final init = await _platformChannel.invokeMethod<String?>('getInitialNotification');
        if (init != null && init.isNotEmpty) {
          _initialPayload = init;
          print('[NotificationService] _initialPayload set from platform channel: $_initialPayload');
        } else {
          print('[NotificationService] platform channel: No valid payload found, not setting _initialPayload.');
        }
      } catch (e) {
        print('[NotificationService] platform channel error: $e');
      }
    } catch (e) {
      print('[NotificationService] setMethodCallHandler error: $e');
    }
    _initialized = true;
  }

  /// If the app was launched from a notification, navigate now.
  /// Call this after the app's `MaterialApp` has been created so the
  /// `navigatorKey`'s `currentState` is available.
  Future<void> handleInitialNotification() async {
    // Debug log
    print('[NotificationService] handleInitialNotification called. _initialPayload=$_initialPayload');
    // Extra debug: show if initial payload is present on app start
    if (_initialPayload == null) {
      print('[NotificationService] App start: No initial notification payload. Home page will show.');
    } else {
      print('[NotificationService] App start: Initial notification payload detected: $_initialPayload');
    }
    // If we don't have a payload yet, ask the platform again — it's possible
    // the native handler was not ready when we first queried during init.
    if (_initialPayload == null) {
      try {
        final platformPayload = await _platformChannel.invokeMethod<String?>('getInitialNotification');
        if (platformPayload != null && platformPayload.isNotEmpty) {
          _initialPayload = platformPayload;
          print('[NotificationService] Retrieved initial payload on-demand: $_initialPayload');
        }
      } catch (e) {
        // ignore errors — log for diagnostics
        print('[NotificationService] getInitialNotification (on-demand) failed: $e');
      }
    }
    if (_initialPayload == null) {
      print('[NotificationService] No initial payload, nothing to handle. Home page will show.');
      return;
    }
    print('[NotificationService] handleInitialNotification called. _initialPayload=$_initialPayload');
    // Prevent navigation for debug/test payloads
    final payload = _initialPayload;
    if (payload != null && (payload == 'debug' || payload.contains('test') || payload.contains('DEBUG'))) {
      print('[NotificationService] Ignoring debug/test payload: $payload');
      _initialPayload = null;
      return;
    }
    // Try to navigate if navigator is ready
    if (_navigatorKey?.currentState != null) {
      print('[NotificationService] Navigator is ready, handling notification response.');
      try {
        _handleNotificationResponse(_initialPayload);
        print('[NotificationService] Navigation to ringing screen attempted for payload: $_initialPayload');
        // Always clear payload after navigation attempt
        _initialPayload = null;
      } catch (e, st) {
        print('[NotificationService] Navigation to ringing screen failed: $e\n$st');
      }
    } else {
      print('[NotificationService] Navigator not ready, cannot handle notification response. Will retry on next frame.');
      // Optionally, schedule another post-frame callback to retry
      WidgetsBinding.instance.addPostFrameCallback((_) {
        handleInitialNotification();
      });
    }
  }

  /// Initialize with a navigator key so notification clicks can navigate
  /// to the verse display page. Call this at app startup with the
  /// `GlobalKey<NavigatorState>` used by the MaterialApp.
  Future<void> initializeWithNavigator({required GlobalKey<NavigatorState> navigatorKey}) async {
    _navigatorKey = navigatorKey;
    await initialize();
  }

  Future<void> _configureLocalTimeZone() async {
    tz.initializeTimeZones();
    final String timeZoneName = (await FlutterTimezone.getLocalTimezone()).toString();
    tz.setLocalLocation(tz.getLocation(timeZoneName));
  }

  /// Schedule an alarm notification. On Android we rely on platform
  /// scheduling so the Android alarm manager/background isolate can fetch
  /// a verse at fire time. On iOS/macOS we pick a verse now and embed it
  /// into the scheduled notification payload because the OS delivers the
  /// notification without running Dart at schedule time.
  Future<void> scheduleAlarm({
    required int id,
    required DateTime dateTime,
    required String title,
    required String body,
    String? payload,
    dynamic verse,
  }) async {
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'alarms_channel',
        'Alarms',
        channelDescription: 'Alarm notifications',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        fullScreenIntent: true,
        category: AndroidNotificationCategory.alarm,
        // Action buttons for Android: map to SNOOZE_5/_10/_15 and STOP
          actions: <AndroidNotificationAction>[
            AndroidNotificationAction('SNOOZE_5', 'Snooze 5m'),
            AndroidNotificationAction('SNOOZE_10', 'Snooze 10m'),
            AndroidNotificationAction('SNOOZE_15', 'Snooze 15m'),
            AndroidNotificationAction('STOP', 'Stop'),
          ],
      ),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: 'ALARM_CATEGORY',
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    );

    if (Platform.isAndroid) {
      final tzTime = tz.TZDateTime.from(dateTime, tz.local);
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        tzTime,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: payload,
      );
      return;
    }

    // For iOS/macOS/desktop, embed verse and alarm metadata in payload and show verse in body
    final String bodyWithVerse = verse != null ? '${verse.reference}: ${_stripHtmlLocal(verse.text)}' : body;
    Map<String, dynamic>? payloadMap;
    if (verse != null) payloadMap = verse.toJson();
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      final AlarmModel? a = box.get(id);
      payloadMap ??= <String, dynamic>{};
      if (a != null) {
        payloadMap['alarmId'] = a.id;
        if (a.customTonePath != null) payloadMap['tone'] = a.customTonePath;
      }
    } catch (_) {}
    final String? payloadToSend = payloadMap != null ? json.encode(payloadMap) : payload;

    // debug
    // ignore: avoid_print
    print('NotificationService: scheduling id=$id at $dateTime body="$bodyWithVerse"');

    if (Platform.isIOS) {
      tz.TZDateTime tzTime = tz.TZDateTime.from(dateTime, tz.local);
      // zonedSchedule requires a future date; if the provided time is
      // not in the future, shift it forward by a day so the notification
      // will be delivered at the next occurrence.
      final now = tz.TZDateTime.now(tz.local);
      if (!tzTime.isAfter(now)) {
        tzTime = tzTime.add(const Duration(days: 1));
      }
      await _plugin.zonedSchedule(
        id,
        title,
        bodyWithVerse,
        tzTime,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: payloadToSend,
      );
      return;
    }

    // Fallback for desktop when plugin scheduling is not desired: show
    // using an in-memory delayed callback (only works while app runs).
    final delay = dateTime.difference(DateTime.now());
    if (delay <= Duration.zero) {
      final showBody = bodyWithVerse;
      // ignore: avoid_print
      print('NotificationService: firing immediately id=$id body="$showBody"');
      try {
        // Always use the plugin show on macOS so clicks deliver payloads.
        await _plugin.show(id, title, showBody, details, payload: payloadToSend);
      } catch (_) {}
      return;
    }

    final showBody = bodyWithVerse;
    Future.delayed(delay, () async {
      // ignore: avoid_print
      print('NotificationService: delayed timer fired id=$id scheduledAt=$dateTime now=${DateTime.now()}');
      try {
        // Always use the plugin show on macOS so clicks deliver payloads.
        await _plugin.show(id, title, showBody, details, payload: payloadToSend);
      } catch (_) {}
    });
  }

  Future<void> cancel(int id) => _plugin.cancel(id);
  Future<void> cancelAll() => _plugin.cancelAll();

  String _stripHtmlLocal(String s) {
    return s.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  GlobalKey<NavigatorState>? _navigatorKey;
  final Map<int, bool> _ringingHandled = {}; // track whether a ringing was handled by user
  static const MethodChannel _platformChannel = MethodChannel('coram_deo/platform');

  /// Mark a ringing (by alarm id) as handled by the user to prevent
  /// the fallback notification from being shown.
  void markRingingHandled(int id) {
    _ringingHandled[id] = true;
  }

  Future<void> _showNativeFullScreenNotification(int id, String title, String body, {String? payload}) async {
    try {
      await _platformChannel.invokeMethod('showFullScreenNotification', <String, dynamic>{
        'id': id,
        'title': title,
        'body': body,
        'payload': payload,
      });
    } catch (e) {
      // ignore errors calling native helper
      // ignore: avoid_print
      print('NotificationService: native full-screen notification failed: $e');
    }
  }

  /// Public helper to explicitly request the native full-screen
  /// presentation for testing. On Android/iOS/macOS this will call
  /// into the platform implementation that attempts to present a
  /// full-screen UI (or CallKit UI on iOS) and forward the payload
  /// to Dart. On other platforms this falls back to the plugin
  /// notification behavior.
  Future<void> showNativeFullScreen(int id, String title, String body, {String? payload}) async {
    try {
      if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
        await _showNativeFullScreenNotification(id, title, body, payload: payload);
        return;
      }
    } catch (_) {}
    // Fallback to normal plugin show
    await _plugin.show(id, title, body, NotificationDetails(
      android: AndroidNotificationDetails('alarms_channel', 'Alarms'),
      iOS: DarwinNotificationDetails(),
    ), payload: payload);
  }

  Future<void> _handleNotificationResponse(String? payload) async {
    print('[NotificationService] _handleNotificationResponse called. payload=$payload');
    // If no payload was provided (common when native full-screen flows don't forward extras), attempt to recover using a lightweight marker the background alarm callback writes to `metaBox`.
    if (payload == null || payload.isEmpty) {
      print('[NotificationService] No payload present — attempting metaBox fallback.');
      try {
        final meta = Hive.box('metaBox');
        final last = meta.get('lastAlarmFired');
        AlarmModel? alarm;
        VerseModel? verse;
        if (last is Map && last['id'] != null) {
          final alarmId = int.tryParse(last['id'].toString()) ?? (last['id'] as int?);
          try {
            alarm = alarmId != null ? Hive.box<AlarmModel>('alarmsBox').get(alarmId) : null;
          } catch (_) {
            alarm = null;
          }
        }
        try {
          final vbox = Hive.box<VerseModel>('versesBox');
          if (vbox.isNotEmpty) {
            final list = vbox.values.toList();
            list.shuffle();
            verse = list.first;
          } else {
            verse = await BibleApiService.randomVerse();
          }
        } catch (_) {
          verse = null;
        }
        if (_navigatorKey?.currentState != null) {
          print('[NotificationService] Fallback: Navigating to /ringing with alarm=${alarm?.id}, verse=${verse?.reference ?? verse?.text}');
          _navigatorKey!.currentState!.pushNamed('/ringing', arguments: {'alarm': alarm, 'verse': (verse)});
          return;
        } else {
          print('[NotificationService] Fallback: Navigator not ready, cannot navigate to /ringing.');
        }
      } catch (e) {
        print('[NotificationService] metaBox fallback failed: $e');
      }
      // Final fallback: always show ringing screen with no alarm/verse if all else fails
      if (_navigatorKey?.currentState != null) {
        print('[NotificationService] Final fallback: Navigating to /ringing with no alarm/verse.');
        _navigatorKey!.currentState!.pushNamed('/ringing', arguments: {});
        return;
      }
      print('[NotificationService] No initial payload and all fallbacks failed, nothing to handle.');
      return;
    }
    try {
      final data = json.decode(payload);
      print('[NotificationService] Decoded payload: $data');
      if (data is Map<String, dynamic>) {
        AlarmModel? alarm;
        VerseModel? verseModel;
        String? verseText;
        // If payload contains an alarm id, get alarm
        if (data['alarmId'] != null) {
          final alarmId = int.tryParse(data['alarmId'].toString());
          try {
            final box = Hive.box<AlarmModel>('alarmsBox');
            alarm = alarmId != null ? box.get(alarmId) : null;
          } catch (_) {
            alarm = null;
          }
        }
        // Normalize verse payload: if it's a map, convert to VerseModel
        dynamic verseField = data['verse'];
        try {
          if (verseField is Map) {
            verseModel = VerseModel.fromJson(Map<String, dynamic>.from(verseField));
            verseText = verseModel.text;
          } else if (verseField is String) {
            if (verseField.trim().startsWith('{')) {
              final decodedVerse = json.decode(verseField);
              if (decodedVerse is Map) {
                verseModel = VerseModel.fromJson(Map<String, dynamic>.from(decodedVerse));
                verseText = verseModel.text;
              } else {
                verseText = verseField;
              }
            } else {
              verseText = verseField;
            }
          }
        } catch (_) {}
        print('[NotificationService] Attempting navigation to /ringing with alarm=$alarm, verse=${verseModel ?? verseText}');
        if (_navigatorKey?.currentState != null) {
          _navigatorKey!.currentState!.pushNamed('/ringing', arguments: {'alarm': alarm, 'verse': (verseModel ?? verseText)});
          print('[NotificationService] Navigation to /ringing triggered.');
        } else {
          print('[NotificationService] Navigator not ready, cannot navigate to /ringing.');
        }
        return;
      }
    } catch (e, st) {
      print('[NotificationService] Error decoding payload or handling response: $e\n$st');
    }
  }

  // Diagnostics helpers -------------------------------------------------
  /// Return pending notification requests known to the plugin.
  Future<List<PendingNotificationRequest>> pendingRequests() async {
    try {
      return await _plugin.pendingNotificationRequests();
    } catch (_) {
      return <PendingNotificationRequest>[];
    }
  }

  /// Send an immediate test notification (useful while debugging on device).
  Future<void> sendImmediateTestNotification({int id = 4242, String title = 'CoramDeo — Test', String? body}) async {
    final b = body ?? 'Test notification at ${DateTime.now()}';
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'alarms_channel',
        'Alarms',
        channelDescription: 'Alarm notifications',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        fullScreenIntent: true,
        category: AndroidNotificationCategory.alarm,
        actions: <AndroidNotificationAction>[
            AndroidNotificationAction('SNOOZE_5', 'Snooze 5m'),
            AndroidNotificationAction('SNOOZE_10', 'Snooze 10m'),
            AndroidNotificationAction('SNOOZE_15', 'Snooze 15m'),
            AndroidNotificationAction('STOP', 'Stop'),
        ],
      ),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: 'ALARM_CATEGORY',
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    );
    try {
      await _plugin.show(id, title, b, details, payload: json.encode({'test': true}));
    } catch (_) {}
  }
}

extension NotificationServiceCompat on NotificationService {
  Future<void> showAlarmNotification(int id, String title, String body, {String? payload}) async {
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'alarms_channel',
        'Alarms',
        channelDescription: 'Alarm notifications',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        fullScreenIntent: true,
        category: AndroidNotificationCategory.alarm,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction('SNOOZE_5', 'Snooze 5m'),
          AndroidNotificationAction('SNOOZE_10', 'Snooze 10m'),
          AndroidNotificationAction('SNOOZE_15', 'Snooze 15m'),
          AndroidNotificationAction('STOP', 'Stop'),
        ],
      ),
      iOS: DarwinNotificationDetails(categoryIdentifier: 'ALARM_CATEGORY', presentSound: true, interruptionLevel: InterruptionLevel.timeSensitive),
    );

    // Always show the notification, regardless of app state.
    // Navigation to the ringing screen will only occur when the user taps the notification.
    try {
      final notForeground = WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
      if (notForeground && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
        await _showNativeFullScreenNotification(id, title, body, payload: payload);
        return;
      }
    } catch (_) {}

    await _plugin.show(id, title, body, details, payload: payload);
  }

  // Helper to attempt loading an AlarmModel without throwing (synchronous access to box)
  // ignore: unused_element
  AlarmModel? _loadAlarmSafely(int id) {
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      return box.get(id);
    } catch (_) {
      return null;
    }
  }
}
