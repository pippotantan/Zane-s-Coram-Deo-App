package com.example.coram_deo

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import androidx.core.app.NotificationCompat

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", (System.currentTimeMillis() % Int.MAX_VALUE).toInt())
        val title = intent.getStringExtra("title") ?: "CoramDeo"
        val body = intent.getStringExtra("body") ?: "Time for your verse"
        val payload = intent.getStringExtra("payload")
        val tone = intent.getStringExtra("tone")

        // Persist the payload so the app can read it after launch
        try {
            val prefs = context.getSharedPreferences("coram_deo_prefs", Context.MODE_PRIVATE)
            if (!payload.isNullOrEmpty()) prefs.edit().putString("initial_notification_payload", payload).apply()
        } catch (_: Exception) {}

        val launchIntent = Intent(context, MainActivity::class.java)
        if (!payload.isNullOrEmpty()) launchIntent.putExtra("payload", payload)
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)

        val pi = PendingIntent.getActivity(context, id, launchIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        val soundUri: Uri? = tone?.let { Uri.parse(it) } ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val builder = NotificationCompat.Builder(context, "alarms_channel")
            .setSmallIcon(context.applicationInfo.icon)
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
