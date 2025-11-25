import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'app.dart';
import 'services/notification_service.dart';
import 'services/alarm_service.dart';
import 'models/hive_adapters.dart';
import 'models/alarm_model.dart';
import 'models/verse_model.dart';
import 'services/bible_api_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialize Hive and register adapters before services use boxes
  await Hive.initFlutter();
  Hive.registerAdapter(AlarmModelAdapter());
  Hive.registerAdapter(VerseModelAdapter());
  // open boxes used by the app
  await Hive.openBox<AlarmModel>('alarmsBox');
  await Hive.openBox<VerseModel>('versesBox');
  await Hive.openBox('metaBox');

  // Update offline verse cache weekly (at least 200 unique verses)
  try {
    await BibleApiService.updateOfflineCache(target: 200, maxAge: const Duration(days: 7));
  } catch (e) {
    // ignore: avoid_print
    print('BibleApiService.updateOfflineCache failed: $e');
  }

  final navigatorKey = GlobalKey<NavigatorState>();
  try {
    await NotificationService.instance.initializeWithNavigator(navigatorKey: navigatorKey);
    // Initialize AlarmService (required for android_alarm_manager)
    try {
      await AlarmService.init();
    } catch (_) {}
  } catch (e, st) {
    // Don't let notification/timezone init prevent the UI from starting.
    // Log the error and continue — platform-specific plugins may not
    // support every desktop target during development.
    // ignore: avoid_print
    print('NotificationService.initialize failed: $e\n$st');
  }
  runApp(ProviderScope(child: CoramDeoApp(navigatorKey: navigatorKey)));
  // Handle initial notification (if the app was launched from one).
  // Use a post-frame callback to ensure the navigator is fully ready.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    try {
      NotificationService.instance.handleInitialNotification();
    } catch (_) {}
  });
  // Debug helpers: optionally send an immediate test notification
  const debugImmediate = String.fromEnvironment('DEBUG_SEND_IMMEDIATE_NOTIFICATION', defaultValue: 'false');
  if (debugImmediate == 'true') {
    try {
      await NotificationService.instance.sendImmediateTestNotification();
      // ignore: avoid_print
      print('Debug immediate notification sent');
    } catch (e, st) {
      // ignore: avoid_print
      print('Failed to send debug immediate notification: $e\n$st');
    }
  }
  // Optional: send a one-off test notification when starting the app.
  // Enable with: `--dart-define=DEBUG_SEND_TEST_NOTIFICATION=true`
  const debugNotify = String.fromEnvironment('DEBUG_SEND_TEST_NOTIFICATION', defaultValue: 'false');
  if (debugNotify == 'true') {
    try {
      await NotificationService.instance.showAlarmNotification(
        9999,
        'CoramDeo — Test',
        'This is a test notification from CoramDeo',
        payload: 'debug',
      );
      // ignore: avoid_print
      print('Debug test notification sent');
    } catch (e, st) {
      // ignore: avoid_print
      print('Failed to send debug notification: $e\n$st');
    }
  }
}
