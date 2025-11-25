Android Integration Notes (added to project)

1) AndroidManifest.xml (important parts included in this project)
   - Permissions: RECEIVE_BOOT_COMPLETED, WAKE_LOCK, FOREGROUND_SERVICE
   - Declares BootReceiver, FullScreenAlarmActivity, and MainActivity.
   - Make sure to set android:exported="true" for activities/receivers on Android 12+.

2) BootReceiver.kt
   - Receives BOOT_COMPLETED and QUICKBOOT_POWERON.
   - Starts MainActivity with action ACTION_BOOT_COMPLETED so the Flutter side can reschedule alarms.

3) MainActivity.kt
   - Implements MethodChannel 'coram_deo/platform'.
   - When launched with ACTION_BOOT_COMPLETED it invokes the method 'onBoot' so your Dart code can reschedule.
   - When new intents arrive, it forwards 'alarm_payload' via method 'onAlarmIntent'.

4) FullScreenAlarmActivity.kt
   - A small native activity that wakes and shows on lock screen, then launches MainActivity with the alarm payload.
   - Use the Flutter local notification's fullScreenIntent to open this activity by crafting the appropriate PendingIntent
     (see sample code below).

5) How to create a PendingIntent that launches FullScreenAlarmActivity from the Flutter (Dart) side:
   - flutter_local_notifications does not currently let you supply a custom PendingIntent directly.
   - The simplest approach: let flutter_local_notifications include the fullScreenIntent; when triggered, the OS will
     open your app's launcher activity (MainActivity). MainActivity will receive the payload in onNewIntent and you can
     navigate to the alarm screen.
   - Alternatively, you can create a native plugin or platform channel to schedule an Android AlarmManager alarm with a
     PendingIntent targeting com.example.coram_deo.FullScreenAlarmActivity. This gives full control over full-screen behavior.

6) Dart-side wiring (what to implement in main.dart):
   - Register a MethodChannel with name 'coram_deo/platform' and implement handlers:
     - onBoot -> read stored alarms (Hive) and reschedule via android_alarm_manager_plus
     - onAlarmIntent (payload) -> navigate to alarm screen and show verse

7) Important: Many OEMs kill background processes aggressively. Test on devices from manufacturers you target and consider
   using exact alarms permission if you need highly-reliable wakeups on Android 12+ (SCHEDULE_EXACT_ALARM).
