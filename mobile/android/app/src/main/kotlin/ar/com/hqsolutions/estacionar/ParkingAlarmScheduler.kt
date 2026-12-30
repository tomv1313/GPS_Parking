package ar.com.hqsolutions.estacionar

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.util.Locale

/**
 * Native Android AlarmManager + Notification + Vibration + TTS scheduler for
 * "Estacioné acá" parking reminders. Fires reliably even with the screen off
 * or the app closed.
 *
 * Google Play compliant:
 * - Uses exact alarms only when granted (graceful fallback to setAndAllowWhileIdle).
 * - Never requests REQUEST_IGNORE_BATTERY_OPTIMIZATIONS.
 */
object ParkingAlarmScheduler {
    const val ACTION_PARKING_ALARM = "ar.com.hqsolutions.estacionar.ACTION_PARKING_ALARM"
    const val ACTION_MARK_LEFT = "ar.com.hqsolutions.estacionar.ACTION_MARK_LEFT"

    private const val PREFS_NAME = "baquia_parking_alarm_prefs"
    private const val KEY_ACTIVE = "active"
    private const val KEY_SESSION_ID = "sessionId"
    private const val KEY_TRIGGER_AT_MS = "triggerAtMs"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"
    private const val KEY_ONGOING_TITLE = "ongoingTitle"
    private const val KEY_ONGOING_BODY = "ongoingBody"
    private const val KEY_SOUND = "soundEnabled"
    private const val KEY_HAPTIC = "hapticEnabled"
    private const val KEY_ALARM_TONE = "alarmTone"
    private const val KEY_VIB_PATTERN = "vibrationPattern"
    private const val KEY_VIB_ONLY = "vibrationOnly"
    private const val KEY_TTS_ENABLED = "ttsEnabled"
    private const val KEY_TTS_TEXT = "ttsText"
    private const val KEY_TTS_LOCALE = "ttsLocale"
    private const val KEY_MARK_LEFT_LABEL = "markLeftLabel"
    private const val KEY_OPEN_MAP_LABEL = "openMapLabel"
    private const val KEY_OPEN_BLINKAY_LABEL = "openBlinkayLabel"
    private const val KEY_IS_METERED = "isMetered"
    private const val KEY_BLINKAY_ADDR = "blinkayAddress"
    private const val KEY_SHOW_ONGOING = "showOngoing"
    private const val KEY_FIRED = "fired"
    private const val KEY_DISMISSED_SESSION_ID = "dismissedSessionId"

    private const val CHANNEL_ALERT_SOUND_VIB = "baquia_parking_alert_sv_v1"
    private const val CHANNEL_ALERT_SOUND_ONLY = "baquia_parking_alert_s_v1"
    private const val CHANNEL_ALERT_VIB_ONLY = "baquia_parking_alert_v_v1"
    private const val CHANNEL_ALERT_SILENT = "baquia_parking_alert_q_v1"
    private const val CHANNEL_ONGOING = "baquia_parking_ongoing_v1"

    private const val REQ_CODE_ALARM = 7101
    private const val REQ_CODE_OPEN_APP = 7102
    private const val REQ_CODE_MARK_LEFT = 7103
    private const val REQ_CODE_OPEN_BLINKAY = 7104

    const val NOTIFICATION_ID_ALARM = 9101
    const val NOTIFICATION_ID_ONGOING = 9102
    const val NOTIFICATION_ID_TEST = 9103

    private const val BLINKAY_PACKAGE = "com.integrapark.iparkmerel"
    private const val BLINKAY_WEB_URL = "https://webapp.blinkay.app/"

    data class AlarmPayload(
        val sessionId: String,
        val triggerAtMs: Long,
        val title: String,
        val body: String,
        val ongoingTitle: String,
        val ongoingBody: String,
        val soundEnabled: Boolean,
        val hapticEnabled: Boolean,
        val isMetered: Boolean,
        val blinkayAddress: String,
        val showOngoing: Boolean,
        val alarmTone: String = "default",
        val vibrationPattern: String = "rapidPulses",
        val vibrationOnly: Boolean = false,
        val ttsEnabled: Boolean = false,
        val ttsText: String = "",
        val ttsLocale: String = "es-AR",
        val markLeftLabel: String = "Ya salí",
        val openMapLabel: String = "Abrir mapa",
        val openBlinkayLabel: String = "Abrir Blinkay",
    )

    data class ScheduleResult(
        val scheduled: Boolean,
        val exact: Boolean,
        val notificationPermissionGranted: Boolean,
    )

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return am.canScheduleExactAlarms()
    }

    fun ensureNotificationChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val defaultSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val vibPattern = longArrayOf(0L, 280L, 140L, 280L, 140L, 380L)

        fun createAlertChannel(
            id: String,
            name: String,
            sound: Boolean,
            vibrate: Boolean,
        ) {
            if (nm.getNotificationChannel(id) != null) return
            val ch = NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Recordatorios de cambio de horario o vencimiento de estacionamiento"
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                enableLights(true)
                if (sound) {
                    setSound(defaultSound, audioAttrs)
                } else {
                    setSound(null, null)
                }
                enableVibration(vibrate)
                if (vibrate) {
                    vibrationPattern = vibPattern
                }
            }
            nm.createNotificationChannel(ch)
        }

        createAlertChannel(
            CHANNEL_ALERT_SOUND_VIB,
            "Alertas de estacionamiento (sonido y vibración)",
            sound = true,
            vibrate = true,
        )
        createAlertChannel(
            CHANNEL_ALERT_SOUND_ONLY,
            "Alertas de estacionamiento (solo sonido)",
            sound = true,
            vibrate = false,
        )
        createAlertChannel(
            CHANNEL_ALERT_VIB_ONLY,
            "Alertas de estacionamiento (solo vibración)",
            sound = false,
            vibrate = true,
        )
        createAlertChannel(
            CHANNEL_ALERT_SILENT,
            "Alertas de estacionamiento (silenciosas)",
            sound = false,
            vibrate = false,
        )

        if (nm.getNotificationChannel(CHANNEL_ONGOING) == null) {
            val ongoing = NotificationChannel(
                CHANNEL_ONGOING,
                "Auto estacionado (en curso)",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Muestra dónde dejaste el auto y acceso rápido para marcar salida"
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            nm.createNotificationChannel(ongoing)
        }
    }

    private fun selectAlertChannelId(sound: Boolean, haptic: Boolean): String {
        return when {
            sound && haptic -> CHANNEL_ALERT_SOUND_VIB
            sound && !haptic -> CHANNEL_ALERT_SOUND_ONLY
            !sound && haptic -> CHANNEL_ALERT_VIB_ONLY
            else -> CHANNEL_ALERT_SILENT
        }
    }

    private fun vibrationTimingsFor(pattern: String): LongArray? {
        return when (pattern) {
            "off" -> null
            "gentle" -> longArrayOf(0L, 180L, 140L, 180L)
            "intense" -> longArrayOf(0L, 420L, 150L, 420L, 150L, 520L)
            else -> longArrayOf(0L, 160L, 110L, 160L, 110L, 220L) // rapidPulses
        }
    }

    @SuppressLint("MissingPermission")
    private fun triggerVibration(context: Context, pattern: String) {
        val timings = vibrationTimingsFor(pattern) ?: return
        runCatching {
            val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            if (vibrator == null || !vibrator.hasVibrator()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createWaveform(timings, -1))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(timings, -1)
            }
        }
    }

    private fun playToneSample(alarmTone: String) {
        runCatching {
            val (toneType, durationMs) = when (alarmTone) {
                "chime" -> ToneGenerator.TONE_PROP_ACK to 280
                "bell" -> ToneGenerator.TONE_PROP_BEEP2 to 360
                "urgent" -> ToneGenerator.TONE_CDMA_ALERT_CALL_GUARD to 520
                else -> ToneGenerator.TONE_PROP_BEEP to 300
            }
            val tg = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 85)
            tg.startTone(toneType, durationMs)
            Handler(Looper.getMainLooper()).postDelayed(
                { runCatching { tg.release() } },
                (durationMs + 220).toLong(),
            )
        }
    }

    private fun speakAnnouncement(
        context: Context,
        text: String,
        localeTag: String,
        speechRate: Float = 1.0f,
        audioDucking: Boolean = true,
        audioChannel: String = "navigation",
    ) {
        val clean = text.trim()
        if (clean.isEmpty()) return
        val appCtx = context.applicationContext
        val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val usage = when (audioChannel) {
            "alarm" -> AudioAttributes.USAGE_ALARM
            "media" -> AudioAttributes.USAGE_MEDIA
            else -> AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE
        }
        val attrs = AudioAttributes.Builder()
            .setUsage(usage)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        var focusReq: android.media.AudioFocusRequest? = null
        if (audioDucking && am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            runCatching {
                focusReq = android.media.AudioFocusRequest.Builder(
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK,
                )
                    .setAudioAttributes(attrs)
                    .build()
                am.requestAudioFocus(focusReq!!)
            }
        }
        var ttsRef: TextToSpeech? = null
        val utteranceId = "baquia_parking_tts_${System.currentTimeMillis()}"
        fun cleanup() {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && focusReq != null && am != null) {
                runCatching { am.abandonAudioFocusRequest(focusReq!!) }
            }
            runCatching { ttsRef?.shutdown() }
        }
        ttsRef = TextToSpeech(appCtx) { status ->
            val engine = ttsRef ?: return@TextToSpeech
            if (status != TextToSpeech.SUCCESS) {
                cleanup()
                return@TextToSpeech
            }
            runCatching {
                val locale = Locale.forLanguageTag(localeTag.ifBlank { "es-AR" })
                val res = engine.setLanguage(locale)
                if (res == TextToSpeech.LANG_MISSING_DATA || res == TextToSpeech.LANG_NOT_SUPPORTED) {
                    engine.setLanguage(Locale.getDefault())
                }
                engine.setAudioAttributes(attrs)
                engine.setSpeechRate(speechRate.coerceIn(0.75f, 1.4f))
                engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) {}
                    override fun onDone(id: String?) {
                        cleanup()
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String?) {
                        cleanup()
                    }
                })
                engine.speak(clean, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
            }.onFailure {
                cleanup()
            }
        }
    }

    fun scheduleAlarm(context: Context, payload: AlarmPayload): ScheduleResult {
        ensureNotificationChannels(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean(KEY_ACTIVE, true)
            .putString(KEY_SESSION_ID, payload.sessionId)
            .putLong(KEY_TRIGGER_AT_MS, payload.triggerAtMs)
            .putString(KEY_TITLE, payload.title)
            .putString(KEY_BODY, payload.body)
            .putString(KEY_ONGOING_TITLE, payload.ongoingTitle)
            .putString(KEY_ONGOING_BODY, payload.ongoingBody)
            .putBoolean(KEY_SOUND, payload.soundEnabled)
            .putBoolean(KEY_HAPTIC, payload.hapticEnabled)
            .putString(KEY_ALARM_TONE, payload.alarmTone)
            .putString(KEY_VIB_PATTERN, payload.vibrationPattern)
            .putBoolean(KEY_VIB_ONLY, payload.vibrationOnly)
            .putBoolean(KEY_TTS_ENABLED, payload.ttsEnabled)
            .putString(KEY_TTS_TEXT, payload.ttsText)
            .putString(KEY_TTS_LOCALE, payload.ttsLocale)
            .putString(KEY_MARK_LEFT_LABEL, payload.markLeftLabel)
            .putString(KEY_OPEN_MAP_LABEL, payload.openMapLabel)
            .putString(KEY_OPEN_BLINKAY_LABEL, payload.openBlinkayLabel)
            .putBoolean(KEY_IS_METERED, payload.isMetered)
            .putString(KEY_BLINKAY_ADDR, payload.blinkayAddress)
            .putBoolean(KEY_SHOW_ONGOING, payload.showOngoing)
            .putBoolean(KEY_FIRED, false)
            .remove(KEY_DISMISSED_SESSION_ID)
            .apply()

        var scheduled = false
        var exact = false
        val now = System.currentTimeMillis()
        if (payload.triggerAtMs > now + 1_000L) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pi = buildAlarmPendingIntent(context, payload.sessionId)
            am.cancel(pi)
            val useExact = canScheduleExactAlarms(context)
            try {
                if (useExact) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, payload.triggerAtMs, pi)
                    exact = true
                } else {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, payload.triggerAtMs, pi)
                    exact = false
                }
                scheduled = true
            } catch (_: SecurityException) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, payload.triggerAtMs, pi)
                scheduled = true
                exact = false
            }
        } else {
            cancelAlarmManagerOnly(context)
        }

        val notifGranted = hasNotificationPermission(context)
        if (payload.showOngoing && notifGranted) {
            showOngoingNotification(context, payload)
        } else {
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID_ONGOING)
        }

        return ScheduleResult(
            scheduled = scheduled,
            exact = exact,
            notificationPermissionGranted = notifGranted,
        )
    }

    @SuppressLint("MissingPermission")
    fun triggerTestAlarm(
        context: Context,
        title: String,
        body: String,
        soundEnabled: Boolean,
        hapticEnabled: Boolean,
        alarmTone: String,
        vibrationPattern: String,
        vibrationOnly: Boolean,
        ttsEnabled: Boolean,
        ttsText: String,
        ttsLocale: String,
    ): Boolean {
        ensureNotificationChannels(context)
        val effectiveSound = soundEnabled && !vibrationOnly
        val effectiveVib = hapticEnabled && vibrationPattern != "off"

        if (effectiveVib) {
            triggerVibration(context, vibrationPattern)
        }
        if (effectiveSound) {
            playToneSample(alarmTone)
        }
        if (ttsEnabled && !vibrationOnly && ttsText.isNotBlank()) {
            speakAnnouncement(context, ttsText, ttsLocale)
        }

        if (hasNotificationPermission(context)) {
            val channelId = selectAlertChannelId(effectiveSound, effectiveVib)
            val openAppPi = buildOpenAppPendingIntent(context)
            val builder = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setContentIntent(openAppPi)
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID_TEST, builder.build())
        }
        return true
    }

    fun cancelAlarm(context: Context, markDismissedSessionId: String? = null) {
        cancelAlarmManagerOnly(context)
        val nm = NotificationManagerCompat.from(context)
        nm.cancel(NOTIFICATION_ID_ALARM)
        nm.cancel(NOTIFICATION_ID_ONGOING)

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()
            .putBoolean(KEY_ACTIVE, false)
            .remove(KEY_SESSION_ID)
            .remove(KEY_TRIGGER_AT_MS)
            .putBoolean(KEY_FIRED, false)
        if (!markDismissedSessionId.isNullOrBlank()) {
            editor.putString(KEY_DISMISSED_SESSION_ID, markDismissedSessionId)
        } else {
            editor.remove(KEY_DISMISSED_SESSION_ID)
        }
        editor.apply()
    }

    fun consumeDismissedSessionId(context: Context): String? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val id = prefs.getString(KEY_DISMISSED_SESSION_ID, null)
        if (id != null) {
            prefs.edit().remove(KEY_DISMISSED_SESSION_ID).apply()
        }
        return id
    }

    fun loadSavedPayload(context: Context): AlarmPayload? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ACTIVE, false)) return null
        val sessionId = prefs.getString(KEY_SESSION_ID, null) ?: return null
        return AlarmPayload(
            sessionId = sessionId,
            triggerAtMs = prefs.getLong(KEY_TRIGGER_AT_MS, 0L),
            title = prefs.getString(KEY_TITLE, "Recordatorio de estacionamiento") ?: "Recordatorio de estacionamiento",
            body = prefs.getString(KEY_BODY, "Revisá el horario de tu auto estacionado.") ?: "",
            ongoingTitle = prefs.getString(KEY_ONGOING_TITLE, "Auto estacionado") ?: "Auto estacionado",
            ongoingBody = prefs.getString(KEY_ONGOING_BODY, "") ?: "",
            soundEnabled = prefs.getBoolean(KEY_SOUND, true),
            hapticEnabled = prefs.getBoolean(KEY_HAPTIC, true),
            alarmTone = prefs.getString(KEY_ALARM_TONE, "default") ?: "default",
            vibrationPattern = prefs.getString(KEY_VIB_PATTERN, "rapidPulses") ?: "rapidPulses",
            vibrationOnly = prefs.getBoolean(KEY_VIB_ONLY, false),
            ttsEnabled = prefs.getBoolean(KEY_TTS_ENABLED, false),
            ttsText = prefs.getString(KEY_TTS_TEXT, "") ?: "",
            ttsLocale = prefs.getString(KEY_TTS_LOCALE, "es-AR") ?: "es-AR",
            markLeftLabel = prefs.getString(KEY_MARK_LEFT_LABEL, "Ya salí") ?: "Ya salí",
            openMapLabel = prefs.getString(KEY_OPEN_MAP_LABEL, "Abrir mapa") ?: "Abrir mapa",
            openBlinkayLabel = prefs.getString(KEY_OPEN_BLINKAY_LABEL, "Abrir Blinkay") ?: "Abrir Blinkay",
            isMetered = prefs.getBoolean(KEY_IS_METERED, false),
            blinkayAddress = prefs.getString(KEY_BLINKAY_ADDR, "") ?: "",
            showOngoing = prefs.getBoolean(KEY_SHOW_ONGOING, true),
        )
    }

    fun rescheduleIfPending(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (prefs.getBoolean(KEY_FIRED, false)) return
        val payload = loadSavedPayload(context) ?: return
        if (payload.triggerAtMs > System.currentTimeMillis() + 1_000L) {
            scheduleAlarm(context, payload)
        }
    }

    @SuppressLint("MissingPermission")
    fun handleAlarmFired(context: Context) {
        ensureNotificationChannels(context)
        val payload = loadSavedPayload(context) ?: return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_FIRED, true).apply()

        val effectiveSound = payload.soundEnabled && !payload.vibrationOnly
        val effectiveVib = payload.hapticEnabled && payload.vibrationPattern != "off"

        if (effectiveVib) {
            triggerVibration(context, payload.vibrationPattern)
        }
        if (effectiveSound && payload.alarmTone != "default") {
            playToneSample(payload.alarmTone)
        }
        if (payload.ttsEnabled && !payload.vibrationOnly) {
            val speech = payload.ttsText.ifBlank { "${payload.title}. ${payload.body}" }
            speakAnnouncement(context, speech, payload.ttsLocale)
        }

        if (!hasNotificationPermission(context)) return

        val channelId = selectAlertChannelId(effectiveSound, effectiveVib)
        val openAppPi = buildOpenAppPendingIntent(context)
        val markLeftPi = buildMarkLeftPendingIntent(context, payload.sessionId)

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(payload.title)
            .setContentText(payload.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(payload.body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(openAppPi)
            .addAction(0, payload.markLeftLabel, markLeftPi)

        if (payload.isMetered) {
            val blinkayPi = buildOpenBlinkayPendingIntent(context)
            builder.addAction(0, payload.openBlinkayLabel, blinkayPi)
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            var defaults = 0
            if (effectiveSound) defaults = defaults or Notification.DEFAULT_SOUND
            if (effectiveVib) defaults = defaults or Notification.DEFAULT_VIBRATE
            builder.setDefaults(defaults)
        }

        NotificationManagerCompat.from(context).notify(NOTIFICATION_ID_ALARM, builder.build())
    }

    @SuppressLint("MissingPermission")
    private fun showOngoingNotification(context: Context, payload: AlarmPayload) {
        if (!hasNotificationPermission(context)) return
        val openAppPi = buildOpenAppPendingIntent(context)
        val markLeftPi = buildMarkLeftPendingIntent(context, payload.sessionId)

        val builder = NotificationCompat.Builder(context, CHANNEL_ONGOING)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(payload.ongoingTitle)
            .setContentText(payload.ongoingBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(payload.ongoingBody))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(openAppPi)
            .addAction(0, payload.openMapLabel, openAppPi)
            .addAction(0, payload.markLeftLabel, markLeftPi)

        NotificationManagerCompat.from(context).notify(NOTIFICATION_ID_ONGOING, builder.build())
    }

    private fun cancelAlarmManagerOnly(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = buildAlarmPendingIntent(context, "")
        am.cancel(pi)
    }

    private fun buildAlarmPendingIntent(context: Context, sessionId: String): PendingIntent {
        val intent = Intent(context, ParkingAlarmReceiver::class.java).apply {
            action = ACTION_PARKING_ALARM
            putExtra(KEY_SESSION_ID, sessionId)
        }
        return PendingIntent.getBroadcast(
            context,
            REQ_CODE_ALARM,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildMarkLeftPendingIntent(context: Context, sessionId: String): PendingIntent {
        val intent = Intent(context, ParkingAlarmReceiver::class.java).apply {
            action = ACTION_MARK_LEFT
            putExtra(KEY_SESSION_ID, sessionId)
        }
        return PendingIntent.getBroadcast(
            context,
            REQ_CODE_MARK_LEFT,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildOpenAppPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            REQ_CODE_OPEN_APP,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildOpenBlinkayPendingIntent(context: Context): PendingIntent {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(BLINKAY_PACKAGE)
            ?: Intent(Intent.ACTION_VIEW, Uri.parse(BLINKAY_WEB_URL))
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return PendingIntent.getActivity(
            context,
            REQ_CODE_OPEN_BLINKAY,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
