package com.moneytrack.money_track

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Receives scheduled expense reminder alarms and system reboot events.
 *
 * - When a scheduled alarm fires, it displays the expense reminder notification.
 * - When the phone restarts or the app updates, it re-registers any upcoming
 *   reminders that were saved earlier.
 */
class ExpenseReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        when (action) {
            ExpenseReminderScheduler.ACTION_SHOW_REMINDER -> {
                val id = intent.getIntExtra(ExpenseReminderScheduler.EXTRA_ID, 4400)
                val title = intent.getStringExtra(ExpenseReminderScheduler.EXTRA_TITLE)
                    ?: "Time to record your expenses"
                val body = intent.getStringExtra(ExpenseReminderScheduler.EXTRA_BODY)
                    ?: "Log your recent spending in MoneyTrack to keep your budget up to date."
                ExpenseReminderScheduler.showReminderNotification(context, id, title, body)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED -> {
                ExpenseReminderScheduler.rescheduleSaved(context)
            }
        }
    }
}
