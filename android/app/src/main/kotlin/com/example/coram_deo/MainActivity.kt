package com.example.coram_deo

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
	private val CHANNEL = "coram_deo/platform"
	private var platformChannel: MethodChannel? = null
	private val PREFS = "coram_deo_prefs"
	private val KEY_INITIAL = "initial_notification_payload"

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		platformChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
		platformChannel?.setMethodCallHandler { call, result ->
			when (call.method) {
				"scheduleNativeAlarm" -> {
					val args = call.arguments as? Map<*, *>
					if (args != null) {
						scheduleNativeAlarm(args)
						result.success(null)
					} else result.error("bad_args", "Missing args", null)
				}
				"cancelNativeAlarm" -> {
					val args = call.arguments as? Map<*, *>
					val id = args?.get("id")?.toString()?.toIntOrNull()
					if (id != null) {
						cancelNativeAlarm(id)
						result.success(null)
					} else result.error("bad_args", "Missing id", null)
				}
				"showFullScreenNotification" -> {
					val args = call.arguments as? Map<*, *>
					if (args != null) {
						showFullScreenNotification(args)
						result.success(null)
					} else result.error("bad_args", "Missing args", null)
				}
				"getInitialNotification" -> {
					val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
					val payload = prefs.getString(KEY_INITIAL, null)
					result.success(payload)
				}
				// Permission request shims (no-op scaffold)
				"requestPostNotifications" -> result.success(true)
				"requestExactAlarmPermission" -> result.success(true)
				"requestFullScreenIntentPermission" -> result.success(true)
				else -> result.notImplemented()
			}
		}
	}

	override fun onCreate(savedInstanceState: Bundle?) {
		super.onCreate(savedInstanceState)
		// Create notification channel used by alarms
		createNotificationChannel()
		// If activity launched by an alarm intent, forward payload to Flutter
		intent?.let { handleIncomingIntent(it) }
	}

	override fun onNewIntent(intent: Intent) {
		super.onNewIntent(intent)
		handleIncomingIntent(intent)
	}

	private fun handleIncomingIntent(intent: Intent) {
		val payload = intent.getStringExtra("payload")
		if (!payload.isNullOrEmpty()) {
			// persist for later retrieval by getInitialNotification
			val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
			prefs.edit().putString(KEY_INITIAL, payload).apply()
			try {
				platformChannel?.invokeMethod("onAlarmIntent", payload)
			} catch (e: Exception) {
				// ignore if Flutter not ready
			}
		}
	}

	private fun createNotificationChannel() {
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
			val name = "Alarms"
			val descriptionText = "Alarm notifications"
			val importance = NotificationManager.IMPORTANCE_HIGH
			val channel = NotificationChannel("alarms_channel", name, importance)
			channel.description = descriptionText
			channel.setShowBadge(true)
			val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
			nm.createNotificationChannel(channel)
		}
	}

	private fun scheduleNativeAlarm(args: Map<*, *>) {
		val id = args["id"]?.toString()?.toIntOrNull() ?: return
		val triggerAt = args["triggerAtMillis"]?.toString()?.toLongOrNull() ?: return
		val title = args["title"]?.toString() ?: "CoramDeo"
		val body = args["body"]?.toString() ?: "Time for your verse"
		val payload = args["payload"]?.toString()
		val tone = args["tone"]?.toString()

		val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
		val intent = Intent(this, AlarmReceiver::class.java)
		intent.putExtra("id", id)
		intent.putExtra("title", title)
		intent.putExtra("body", body)
		if (payload != null) intent.putExtra("payload", payload)
		if (tone != null) intent.putExtra("tone", tone)

		val pi = PendingIntent.getBroadcast(this, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
			am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
		} else {
			am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pi)
		}
	}

	private fun cancelNativeAlarm(id: Int) {
		val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
		val intent = Intent(this, AlarmReceiver::class.java)
		val pi = PendingIntent.getBroadcast(this, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
		am.cancel(pi)
		val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
		nm.cancel(id)
	}

	private fun showFullScreenNotification(args: Map<*, *>) {
		val id = args["id"]?.toString()?.toIntOrNull() ?: (System.currentTimeMillis() % Int.MAX_VALUE).toInt()
		val title = args["title"]?.toString() ?: "CoramDeo"
		val body = args["body"]?.toString() ?: "Time for your verse"
		val payload = args["payload"]?.toString()
		val tone = args["tone"]?.toString()

		val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

		val intent = Intent(this, MainActivity::class.java)
		if (payload != null) intent.putExtra("payload", payload)
		intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
		val pi = PendingIntent.getActivity(this, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

		val soundUri: Uri? = tone?.let { Uri.parse(it) } ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)

		val builder = NotificationCompat.Builder(this, "alarms_channel")
			.setSmallIcon(getApplicationInfo().icon)
			.setContentTitle(title)
			.setContentText(body)
			.setPriority(NotificationCompat.PRIORITY_HIGH)
			.setCategory(NotificationCompat.CATEGORY_ALARM)
			.setFullScreenIntent(pi, true)
			.setAutoCancel(true)
			.setSound(soundUri)

		nm.notify(id, builder.build())
	}
}
