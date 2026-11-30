package com.moneytrack.money_track

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Schedules, cancels, restores, and displays local push reminders that nudge
 * the user to record their expenses during peak spending hours.
 *
 * Uses Android's AlarmManager with [AlarmManager.setAndAllowWhileIdle] so
 * reminders still fire when the app is closed or the phone is idle, without
 * requiring exact-alarm special permissions on Android 12+.
 */
object ExpenseReminderScheduler {
    const val ACTION_SHOW_REMINDER = "com.moneytrack.money_track.SHOW_EXPENSE_REMINDER"
    const val EXTRA_ID = "reminder_id"
    const val EXTRA_TITLE = "reminder_title"
    const val EXTRA_BODY = "reminder_body"

    private const val PREFS_NAME = "money_track_expense_reminders"
    private const val KEY_ITEMS = "scheduled_items"

    private const val NOTIFICATION_CHANNEL_ID = "expense_reminders"
    private const val NOTIFICATION_CHANNEL_NAME = "Expense Reminders"

    /**
     * Replaces any previously scheduled reminders with [items].
     * Each map must include `id` (Int), `triggerAtMillis` (Long/Number),
     * `title` (String), and `body` (String).
     */
    fun scheduleReminders(context: Context, items: List<Map<*, *>>) {
        // Clear old alarms first so we never leave stale reminders behind.
        cancelAll(context)

        val now = System.currentTimeMillis()
        val jsonArray = JSONArray()

        for (raw in items) {
            val id = (raw["id"] as? Number)?.toInt() ?: continue
            val triggerAtMillis = (raw["triggerAtMillis"] as? Number)?.toLong() ?: continue
            val title = raw["title"] as? String ?: continue
            val body = raw["body"] as? String ?: continue

            // Skip anything already in the past.
            if (triggerAtMillis <= now) continue

            val obj = JSONObject()
                .put("id", id)
                .put("triggerAtMillis", triggerAtMillis)
                .put("title", title)
                .put("body", body)
            jsonArray.put(obj)

            scheduleSingleAlarm(context, id, triggerAtMillis, title, body)
        }

        // Persist the schedule so we can restore alarms if the phone reboots.
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_ITEMS, jsonArray.toString())
            .apply()
    }

    /**
     * Cancels all pending expense reminder alarms and wipes the saved schedule.
     */
    fun cancelAll(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val savedJson = prefs.getString(KEY_ITEMS, null)
        if (!savedJson.isNullOrEmpty()) {
            val alarmManager = context.getSystemService(AlarmManager::class.java)
            try {
                val arr = JSONArray(savedJson)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optInt("id", -1)
                    if (id == -1) continue
                    val pi = buildPendingIntent(context, id, "", "")
                    alarmManager?.cancel(pi)
                    pi.cancel()
                }
            } catch (_: Exception) {
                // Ignore malformed cached JSON and clear it below.
            }
        }
        prefs.edit().remove(KEY_ITEMS).apply()
    }

    /**
     * Re-registers all saved future reminders after a phone restart or app update.
     */
    fun rescheduleSaved(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val savedJson = prefs.getString(KEY_ITEMS, null) ?: return
        val now = System.currentTimeMillis()
        try {
            val arr = JSONArray(savedJson)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optInt("id", -1)
                val triggerAtMillis = obj.optLong("triggerAtMillis", 0L)
                val title = obj.optString("title", "")
                val body = obj.optString("body", "")
                if (id != -1 && triggerAtMillis > now && title.isNotEmpty()) {
                    scheduleSingleAlarm(context, id, triggerAtMillis, title, body)
                }
            }
        } catch (_: Exception) {
            // Never crash a system boot broadcast if saved data is unreadable.
        }
    }

    /**
     * Builds and posts the local notification when a scheduled alarm fires.
     */
    fun showReminderNotification(context: Context, id: Int, title: String, body: String) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (!manager.areNotificationsEnabled()) return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL_ID,
                NOTIFICATION_CHANNEL_NAME,
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Friendly reminders during peak hours to record your expenses"
            }
            manager.createNotificationChannel(channel)
        }

        // Open MoneyTrack when the user taps the reminder.
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
        val tapIntent = PendingIntent.getActivity(
            context,
            id,
            launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, NOTIFICATION_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_capture)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(tapIntent)
            .setAutoCancel(true)
            .build()

        manager.notify(id, notification)
    }

    private fun scheduleSingleAlarm(
        context: Context,
        id: Int,
        triggerAtMillis: Long,
        title: String,
        body: String,
    ) {
        val alarmManager = context.getSystemService(AlarmManager::class.java) ?: return
        val pendingIntent = buildPendingIntent(context, id, title, body)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                pendingIntent,
            )
        } else {
            alarmManager.set(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                pendingIntent,
            )
        }
    }

    private fun buildPendingIntent(
        context: Context,
        id: Int,
        title: String,
        body: String,
    ): PendingIntent {
        val intent = Intent(context, ExpenseReminderReceiver::class.java).apply {
            action = ACTION_SHOW_REMINDER
            putExtra(EXTRA_ID, id)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_BODY, body)
        }
        return PendingIntent.getBroadcast(
            context,
            id,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
}
