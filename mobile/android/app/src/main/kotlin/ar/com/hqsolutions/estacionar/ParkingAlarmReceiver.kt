package ar.com.hqsolutions.estacionar

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Receives native AlarmManager firings, ongoing-notification "Ya salí"
 * actions, device boot completion, and exact-alarm permission changes.
 */
class ParkingAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        when (action) {
            ParkingAlarmScheduler.ACTION_PARKING_ALARM,
            ParkingAlarmScheduler.ACTION_PARKING_ALARM_SECONDARY -> {
                val isSecondary = action == ParkingAlarmScheduler.ACTION_PARKING_ALARM_SECONDARY
                val pendingResult = goAsync()
                val finished = AtomicBoolean(false)
                val mainHandler = Handler(Looper.getMainLooper())
                val finishOnce = {
                    if (finished.compareAndSet(false, true)) {
                        runCatching { pendingResult.finish() }
                    }
                }
                // Guarantee Android broadcast completion window is never exceeded.
                mainHandler.postDelayed({ finishOnce() }, 8_500L)
                ParkingAlarmScheduler.handleAlarmFired(
                    context = context,
                    isSecondary = isSecondary,
                    onFeedbackFinished = { finishOnce() },
                )
            }
            ParkingAlarmScheduler.ACTION_MARK_LEFT -> {
                val sessionId = intent.getStringExtra("sessionId")
                ParkingAlarmScheduler.cancelAlarm(context, markDismissedSessionId = sessionId)
            }
            ParkingAlarmScheduler.ACTION_SNOOZE -> {
                val snoozeMin = intent.getIntExtra("snoozeMinutes", 10)
                ParkingAlarmScheduler.snoozeAlarm(context, snoozeMin)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> {
                ParkingAlarmScheduler.rescheduleIfPending(context)
            }
        }
    }
}
