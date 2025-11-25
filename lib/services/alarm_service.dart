import 'dart:math';
import 'dart:io' show Platform;
import 'dart:convert';
import 'package:hive/hive.dart';
import '../models/alarm_model.dart';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'notification_service.dart';
import 'bible_api_service.dart';
import 'package:flutter/services.dart' show MethodChannel;

import '../models/verse_model.dart';

class AlarmService {
  static Future<void> init() async {
    if (Platform.isAndroid) {
      await AndroidAlarmManager.initialize();
    }
  }

  @pragma('vm:entry-point')
  static Future<void> alarmEntryPoint(int id) async {
    await _alarmCallback(id);
  }

  static Future<void> cancelAlarm(int id) async {
    if (Platform.isAndroid || Platform.isIOS) {
      // If a native alarm was scheduled for a custom tone, cancel that as well.
      try {
        final box = Hive.box<AlarmModel>('alarmsBox');
        final AlarmModel? a = box.get(id);
        if (a != null && a.customTonePath != null && a.customTonePath!.isNotEmpty) {
          const MethodChannel _platform = MethodChannel('coram_deo/platform');
          try {
            await _platform.invokeMethod('cancelNativeAlarm', <String, dynamic>{'id': id});
          } catch (_) {}
          return;
        }
      } catch (_) {}
      if (Platform.isAndroid) {
        await AndroidAlarmManager.cancel(id);
      } else {
        // On iOS we also remove pending notifications via native handler
        try {
          const MethodChannel _platform = MethodChannel('coram_deo/platform');
          await _platform.invokeMethod('cancelNativeAlarm', <String, dynamic>{'id': id});
        } catch (_) {}
      }
    } else {
      await NotificationService.instance.cancel(id);
    }
  }

  /// Schedule a one-off snooze notification for [originalId] after [minutes].
  /// Uses a derived id so it doesn't conflict with the primary alarm id.
  static Future<void> scheduleSnooze(int originalId, int minutes) async {
    final snoozeId = originalId + 1000000; // derived id for snoozes
    final dateTime = DateTime.now().add(Duration(minutes: minutes));
    try {
      // debug
      // ignore: avoid_print
      print('AlarmService: scheduling snooze id=$snoozeId original=$originalId minutes=$minutes at $dateTime');
      final verse = await BibleApiService.randomVerse();
      await NotificationService.instance.scheduleAlarm(
        id: snoozeId,
        dateTime: dateTime,
        title: 'CoramDeo (Snooze)',
        body: 'Snoozed alarm',
        payload: null,
        verse: verse,
      );
    } catch (_) {}
  }

  // Schedule a one-shot alarm at given DateTime. For repeating by weekdays, schedule multiple alarms.
  static Future<void> scheduleAlarm(int id, DateTime dateTime) async {
    // ...existing code...
    final now = DateTime.now();
    DateTime scheduled = dateTime;
    if (!scheduled.isAfter(now)) {
      scheduled = now.add(const Duration(seconds: 1));
    }
    // ...existing code...
    try {
      final VerseModel v = await BibleApiService.randomVerse();
      final payload = <String, dynamic>{'verse': v.toJson()};
      String? customTonePath;
      try {
        final box = Hive.box<AlarmModel>('alarmsBox');
        final AlarmModel? a = box.get(id);
        if (a != null) {
          payload['alarmId'] = a.id;
          if (a.customTonePath != null) {
            payload['tone'] = a.customTonePath;
            customTonePath = a.customTonePath;
          }
        }
      } catch (_) {}

      // Always use native scheduling for iOS so notifications fire in background/terminated
      if (Platform.isIOS) {
        try {
          const MethodChannel _platform = MethodChannel('coram_deo/platform');
          final triggerMillis = scheduled.millisecondsSinceEpoch;
          print('AlarmService: invoking scheduleNativeAlarm (iOS) id=$id triggerMillis=$triggerMillis scheduled=$scheduled tone=$customTonePath');
          await _platform.invokeMethod('scheduleNativeAlarm', <String, dynamic>{
            'id': id,
            'triggerAtMillis': triggerMillis,
            'title': 'CoramDeo',
            'body': '${v.reference}: ${_stripHtml(v.text)}',
            'payload': json.encode(payload),
            'tone': customTonePath,
          });
          print('AlarmService: scheduled native iOS alarm id=$id at $scheduled tone=$customTonePath');
          return;
        } catch (e) {
          print('AlarmService: native iOS schedule failed, falling back: $e');
        }
      }

      // On Android, request permissions before scheduling
      if (Platform.isAndroid) {
        try {
          const MethodChannel _platform = MethodChannel('coram_deo/platform');
          await _platform.invokeMethod('requestPostNotifications');
          await _platform.invokeMethod('requestExactAlarmPermission');
          await _platform.invokeMethod('requestFullScreenIntentPermission');
        } catch (_) {}
        if (customTonePath != null && customTonePath.isNotEmpty) {
          try {
            final triggerMillis = scheduled.millisecondsSinceEpoch;
            print('AlarmService: invoking scheduleNativeAlarm (Android) id=$id triggerMillis=$triggerMillis scheduled=$scheduled tone=$customTonePath');
            await MethodChannel('coram_deo/platform').invokeMethod('scheduleNativeAlarm', <String, dynamic>{
              'id': id,
              'triggerAtMillis': triggerMillis,
              'title': 'CoramDeo',
              'body': '${v.reference}: ${_stripHtml(v.text)}',
              'payload': json.encode(payload),
              'tone': customTonePath,
            });
            print('AlarmService: scheduled native Android alarm id=$id at $scheduled tone=$customTonePath');
            return;
          } catch (e) {
            print('AlarmService: native schedule failed, falling back: $e');
          }
        }
      }

      await NotificationService.instance.scheduleAlarm(
        id: id,
        dateTime: scheduled,
        title: 'CoramDeo',
        body: '${v.reference}: ${_stripHtml(v.text)}',
        payload: json.encode(payload),
        verse: v,
      );
      print('AlarmService: scheduled platform notification id=$id at $scheduled');
      try {
        final pending = await NotificationService.instance.pendingRequests();
        print('AlarmService: pending notifications after schedule = ${pending.length}');
      } catch (_) {}
    } catch (e) {
      try {
        final verse = await BibleApiService.randomVerse();
        await NotificationService.instance.scheduleAlarm(
          id: id,
          dateTime: scheduled,
          title: 'CoramDeo',
          body: 'Time for your daily verse',
          payload: null,
          verse: verse,
        );
      } catch (_) {}
    }
  }

  static Future<void> _alarmCallback(int id) async {
    // This runs in a background isolate on Android when invoked via
    // android_alarm_manager_plus. Plugins may not be registered there,
    // so attempt initialization but catch failures to avoid crashing.
    try {
      await NotificationService.instance.initialize();
    } catch (_) {
      // ignore initialization errors in background isolate
    }
    // Attempt to locate the alarm model persisted in Hive so we can include
    // the alarm metadata (tone, id) in the notification payload.
    AlarmModel? alarm;
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      alarm = box.get(id);
    } catch (_) {
      alarm = null;
    }

    // debug
    // ignore: avoid_print
    print('AlarmService: _alarmCallback fired for id=$id at ${DateTime.now()}');

    // Persist a lightweight marker so we can determine whether the
    // background callback actually ran (useful when plugin calls fail
    // silently in a background isolate).
    try {
      final meta = Hive.box('metaBox');
      meta.put('lastAlarmFired', <String, dynamic>{'id': id, 'ts': DateTime.now().millisecondsSinceEpoch});
    } catch (_) {}

    // Fetch a random verse (offline fallback if needed) and show notification
    final VerseModel v = await BibleApiService.randomVerse();
    try {
      final payload = <String, dynamic>{
        // Provide structured verse data so receivers (ringing/verse screens)
        // can reconstruct a full VerseModel instead of relying on fragile
        // string parsing. This matches the iOS scheduling path which embeds
        // the verse map at schedule time.
        'verse': v.toJson(),
      };
      if (alarm != null) payload['alarmId'] = alarm.id;
      if (alarm?.customTonePath != null) payload['tone'] = alarm!.customTonePath;

      final notifyId = alarm?.id ?? Random().nextInt(100000);
      try {
        await NotificationService.instance.showAlarmNotification(
          notifyId,
          'CoramDeo',
          '${v.reference}: ${_stripHtml(v.text)}',
          payload: json.encode(payload),
        );
      } catch (e, st) {
        // Record the failure to the meta box so we can inspect it later.
        try {
          final meta = Hive.box('metaBox');
          meta.put('lastAlarmError', <String, dynamic>{'id': id, 'error': e.toString(), 'stack': st.toString(), 'ts': DateTime.now().millisecondsSinceEpoch});
        } catch (_) {}
        // As a fallback attempt to surface a notification, call the
        // immediate test notification helper (may also fail in background,
        // but it's worth attempting for diagnostics).
        try {
          await NotificationService.instance.sendImmediateTestNotification(id: notifyId, title: 'CoramDeo', body: '${v.reference}: ${_stripHtml(v.text)}');
        } catch (_) {}
      }
    } catch (e, st) {
      // If anything goes wrong preparing the payload, record it as well.
      try {
        final meta = Hive.box('metaBox');
        meta.put('lastAlarmError', <String, dynamic>{'id': id, 'error': e.toString(), 'stack': st.toString(), 'ts': DateTime.now().millisecondsSinceEpoch});
      } catch (_) {}
    }

      // After alarm fires, handle one-time vs repeating logic
      if (alarm != null) {
        final isOneTime = (alarm.repeatDays.isEmpty);
        if (isOneTime && alarm.enabled) {
          // Disable one-time alarm after it rings
          try {
            final box = Hive.box<AlarmModel>('alarmsBox');
            final updated = AlarmModel(
              id: alarm.id,
              time: alarm.time,
              enabled: false,
              label: alarm.label,
              repeatDays: alarm.repeatDays,
              snoozeMinutes: alarm.snoozeMinutes,
              customTonePath: alarm.customTonePath,
            );
            box.put(alarm.id, updated);
          } catch (_) {}
        }
        // For repeating alarms, do nothing (future occurrences remain active)
      }
  }

  static String _stripHtml(String htmlText) {
    // Very simple HTML tag stripper
    return htmlText.replaceAll(RegExp(r'<[^>]*>'), '');
  }
}
