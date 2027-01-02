package ar.com.hqsolutions.estacionar

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/**
 * Listens for classic Bluetooth car audio/hands-free ACL disconnects and posts
 * a gentle notification reminding the driver to tap "Estacioné acá" if no active
 * parking session is saved yet.
 *
 * Android 12–16 compliant:
 * - Explicitly checks BLUETOOTH_CONNECT before inspecting BluetoothDevice.name/bluetoothClass.
 * - Explicitly checks POST_NOTIFICATIONS before posting.
 * - Debounces repeated disconnects within 10 minutes to prevent spam.
 */
class ParkingBluetoothDisconnectReceiver : BroadcastReceiver() {

    companion object {
        const val PREFS_NAME = "baquia_parking_bt_prefs"
        const val KEY_ENABLED = "bt_car_disconnect_enabled"
        const val KEY_DEVICE_NAME = "bt_car_device_name"
        const val KEY_NOTIF_TITLE = "bt_notif_title"
        const val KEY_NOTIF_BODY = "bt_notif_body"
        private const val KEY_LAST_FIRED_MS = "bt_last_fired_ms"
        private const val CHANNEL_BT_REMINDER = "baquia_parking_bt_reminder_v1"
        private const val NOTIFICATION_ID_BT = 9108
        private const val REQ_CODE_BT_OPEN = 7108
        private const val DEBOUNCE_MS = 10L * 60L * 1000L

        fun saveConfig(
            context: Context,
            enabled: Boolean,
            deviceName: String,
            notifTitle: String,
            notifBody: String,
        ) {
            context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_ENABLED, enabled)
                .putString(KEY_DEVICE_NAME, deviceName.trim())
                .putString(KEY_NOTIF_TITLE, notifTitle.trim())
                .putString(KEY_NOTIF_BODY, notifBody.trim())
                .apply()
        }

        fun hasBluetoothConnectPermission(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
            return ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.BLUETOOTH_CONNECT,
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    @SuppressLint("MissingPermission")
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != BluetoothDevice.ACTION_ACL_DISCONNECTED) return

        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ENABLED, false)) return

        // Never disturb if an active parking session is already tracked.
        if (ParkingAlarmScheduler.loadSavedPayload(context) != null) return

        val now = System.currentTimeMillis()
        val lastFired = prefs.getLong(KEY_LAST_FIRED_MS, 0L)
        if (lastFired > 0L && now - lastFired < DEBOUNCE_MS) return

        val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
        }
        if (device == null) return

        if (!hasBluetoothConnectPermission(context)) return

        val targetFilter = prefs.getString(KEY_DEVICE_NAME, "").orEmpty().trim()
        val deviceName = runCatching { device.name.orEmpty().trim() }.getOrDefault("")

        val matches = if (targetFilter.isNotEmpty()) {
            deviceName.isNotEmpty() && deviceName.contains(targetFilter, ignoreCase = true)
        } else {
            val majorClass = runCatching { device.bluetoothClass?.majorDeviceClass }.getOrNull()
            val devClass = runCatching { device.bluetoothClass?.deviceClass }.getOrNull()
            majorClass == BluetoothClass.Device.Major.AUDIO_VIDEO ||
                devClass == BluetoothClass.Device.AUDIO_VIDEO_CAR_AUDIO ||
                devClass == BluetoothClass.Device.AUDIO_VIDEO_HANDSFREE
        }
        if (!matches) return

        if (!ParkingAlarmScheduler.hasNotificationPermission(context)) return

        prefs.edit().putLong(KEY_LAST_FIRED_MS, now).apply()
        ensureChannel(context)

        val title = prefs.getString(KEY_NOTIF_TITLE, "").orEmpty()
            .ifBlank { "¿Estacionaste recién?" }
        val baseBody = prefs.getString(KEY_NOTIF_BODY, "").orEmpty()
            .ifBlank { "Se desconectó el Bluetooth del auto. Tocá para guardar tu ubicación." }
        val body = if (deviceName.isNotEmpty() && !baseBody.contains(deviceName, ignoreCase = true)) {
            "$deviceName · $baseBody"
        } else {
            baseBody
        }

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPi = PendingIntent.getActivity(
            context,
            REQ_CODE_BT_OPEN,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_BT_REMINDER)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .build()

        NotificationManagerCompat.from(context).notify(NOTIFICATION_ID_BT, notification)
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_BT_REMINDER) != null) return
        val channel = NotificationChannel(
            CHANNEL_BT_REMINDER,
            "Recordatorio Bluetooth del auto",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Avisa al desconectarse del Bluetooth del auto para guardar el estacionamiento"
        }
        nm.createNotificationChannel(channel)
    }
}
