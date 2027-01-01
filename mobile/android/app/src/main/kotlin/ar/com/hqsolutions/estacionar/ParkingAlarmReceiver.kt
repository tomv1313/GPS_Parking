package ar.com.hqsolutions.estacionar

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Receives native AlarmManager firings, ongoing-notification "Ya salí"
 * actions, device boot completion, and exact-alarm permission changes.
 */
class ParkingAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        when (action) {
            ParkingAlarmScheduler.ACTION_PARKING_ALARM -> {
                ParkingAlarmScheduler.handleAlarmFired(context)
            }
            ParkingAlarmScheduler.ACTION_MARK_LEFT -> {
                val sessionId = intent.getStringExtra("sessionId")
                ParkingAlarmScheduler.cancelAlarm(context, markDismissedSessionId = sessionId)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> {
                ParkingAlarmScheduler.rescheduleIfPending(context)
            }
        }
    }
}
