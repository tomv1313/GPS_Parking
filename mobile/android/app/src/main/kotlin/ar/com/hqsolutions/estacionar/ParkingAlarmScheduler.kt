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
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Native Android AlarmManager + Notification + MediaPlayer + Vibration + TTS
 * scheduler for "Estacioné acá" parking reminders. Fires reliably even with
 * the screen off or the app closed.
 *
 * Google Play compliant:
 * - Uses exact alarms only when granted (graceful fallback to setAndAllowWhileIdle).
 * - Never requests REQUEST_IGNORE_BATTERY_OPTIMATIONS or READ_PHONE_STATE.
 */
object ParkingAlarmScheduler {
    const val ACTION_PARKING_ALARM = "ar.com.hqsolutions.estacionar.ACTION_PARKING_ALARM"
    const val ACTION_PARKING_ALARM_SECONDARY = "ar.com.hqsolutions.estacionar.ACTION_PARKING_ALARM_SECONDARY"
    const val ACTION_MARK_LEFT = "ar.com.hqsolutions.estacionar.ACTION_MARK_LEFT"
    const val ACTION_SNOOZE = "ar.com.hqsolutions.estacionar.ACTION_SNOOZE"

    private const val PREFS_NAME = "baquia_parking_alarm_prefs"
    private const val KEY_ACTIVE = "active"
    private const val KEY_SESSION_ID = "sessionId"
    private const val KEY_TRIGGER_AT_MS = "triggerAtMs"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"
    private const val KEY_SECONDARY_TRIGGER_AT_MS = "secondaryTriggerAtMs"
    private const val KEY_SECONDARY_TITLE = "secondaryTitle"
    private const val KEY_SECONDARY_BODY = "secondaryBody"
    private const val KEY_SECONDARY_TTS_TEXT = "secondaryTtsText"
    private const val KEY_SECONDARY_FIRED = "secondaryFired"
    private const val KEY_ONGOING_TITLE = "ongoingTitle"
    private const val KEY_ONGOING_BODY = "ongoingBody"
    private const val KEY_SOUND = "soundEnabled"
    private const val KEY_HAPTIC = "hapticEnabled"
    private const val KEY_ALARM_TONE = "alarmTone"
    private const val KEY_ALARM_TONE_URI = "alarmToneUri"
    private const val KEY_ALARM_VOLUME = "alarmVolume"
    private const val KEY_FADE_IN_SECONDS = "fadeInSeconds"
    private const val KEY_VIB_PATTERN = "vibrationPattern"
    private const val KEY_VIB_ONLY = "vibrationOnly"
    private const val KEY_PAUSE_MUSIC = "pauseMusicOnAlarm"
    private const val KEY_DURING_CALL = "duringCallBehavior"
    private const val KEY_SNOOZE_MINUTES = "snoozeMinutes"
    private const val KEY_SNOOZE_LABEL = "snoozeActionLabel"
    private const val KEY_NIGHT_QUIET_ENABLED = "nightQuietModeEnabled"
    private const val KEY_NIGHT_QUIET_START = "nightQuietStartHour"
    private const val KEY_NIGHT_QUIET_END = "nightQuietEndHour"
    private const val KEY_TTS_ENABLED = "ttsEnabled"
    private const val KEY_TTS_TEXT = "ttsText"
    private const val KEY_TTS_LOCALE = "ttsLocale"
    private const val KEY_TTS_SPEECH_RATE = "ttsSpeechRate"
    private const val KEY_TTS_VOICE_NAME = "ttsVoiceName"
    private const val KEY_TTS_AUDIO_DUCKING = "ttsAudioDucking"
    private const val KEY_TTS_AUDIO_CHANNEL = "ttsAudioChannel"
    private const val KEY_MARK_LEFT_LABEL = "markLeftLabel"
    private const val KEY_OPEN_MAP_LABEL = "openMapLabel"
    private const val KEY_OPEN_BLINKAY_LABEL = "openBlinkayLabel"
    private const val KEY_IS_METERED = "isMetered"
    private const val KEY_BLINKAY_ADDR = "blinkayAddress"
    private const val KEY_SHOW_ONGOING = "showOngoing"
    private const val KEY_FIRED = "fired"
    private const val KEY_DISMISSED_SESSION_ID = "dismissedSessionId"

    internal const val CHANNEL_ALERT_SOUND_VIB = "baquia_parking_alert_sv_v1"
    internal const val CHANNEL_ALERT_SOUND_ONLY = "baquia_parking_alert_s_v1"
    internal const val CHANNEL_ALERT_VIB_ONLY = "baquia_parking_alert_v_v1"
    internal const val CHANNEL_ALERT_SILENT = "baquia_parking_alert_q_v1"
    private const val CHANNEL_ONGOING = "baquia_parking_ongoing_v1"

    private const val REQ_CODE_ALARM = 7101
    private const val REQ_CODE_OPEN_APP = 7102
    private const val REQ_CODE_MARK_LEFT = 7103
    private const val REQ_CODE_OPEN_BLINKAY = 7104
    private const val REQ_CODE_SNOOZE = 7105
    private const val REQ_CODE_ALARM_SECONDARY = 7106

    const val NOTIFICATION_ID_ALARM = 9101
    const val NOTIFICATION_ID_ONGOING = 9102
    const val NOTIFICATION_ID_TEST = 9103

    private const val BLINKAY_PACKAGE = "com.integrapark.iparkmerel"
    private const val BLINKAY_WEB_URL = "https://webapp.blinkay.app/"

    private val audioLock = Any()
    private val mainHandler: Handler by lazy { Handler(Looper.getMainLooper()) }
    private var activeMediaPlayer: MediaPlayer? = null
    private var activeRingtone: Ringtone? = null
    private var activeToneGenerator: ToneGenerator? = null
    private var activeAudioManager: AudioManager? = null
    private var activeAudioFocusRequest: AudioFocusRequest? = null
    private var activeFadeRunnable: Runnable? = null
    private var activeStopRunnable: Runnable? = null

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
        val alarmToneUri: String? = null,
        val alarmVolume: Float = 0.85f,
        val fadeInSeconds: Int = 5,
        val vibrationPattern: String = "rapidPulses",
        val vibrationOnly: Boolean = false,
        val pauseMusicOnAlarm: Boolean = true,
        val duringCallBehavior: String = "vibrateOnly",
        val snoozeMinutes: Int = 10,
        val snoozeActionLabel: String = "Posponer 10 min",
        val nightQuietModeEnabled: Boolean = false,
        val nightQuietStartHour: Int = 23,
        val nightQuietEndHour: Int = 7,
        val ttsEnabled: Boolean = false,
        val ttsText: String = "",
        val ttsLocale: String = "es-AR",
        val ttsSpeechRate: Float = 1.0f,
        val ttsVoiceName: String? = null,
        val ttsAudioDucking: Boolean = true,
        val ttsAudioChannel: String = "navigation",
        val markLeftLabel: String = "Ya salí",
        val openMapLabel: String = "Abrir mapa",
        val openBlinkayLabel: String = "Abrir Blinkay",
        val secondaryTriggerAtMs: Long = 0L,
        val secondaryTitle: String = "",
        val secondaryBody: String = "",
        val secondaryTtsText: String = "",
    )

    data class AlarmFeedbackPlan(
        val effectiveSound: Boolean,
        val effectiveVibration: Boolean,
        val shouldPlayCustomTone: Boolean,
        val useAlarmStream: Boolean,
        val useMediaPlayer: Boolean,
        val useVoiceCallUsage: Boolean,
        val pauseMusic: Boolean,
        val effectiveVolume: Float,
        val clampedFadeInSeconds: Int,
        val suppressedByQuietHours: Boolean,
        val suppressedByCall: Boolean,
        val shouldSpeakTts: Boolean,
        val clampedSpeechRate: Float,
        val audioChannel: String,
        val audioDucking: Boolean,
        val vibrationTimings: LongArray?,
        val notificationChannelId: String,
    )

    /**
     * Checks whether [hour] (0..23) falls inside [startHour, endHour).
     * Supports overnight wrap-around windows such as 23..7.
     */
    fun isHourInQuietWindow(hour: Int, startHour: Int, endHour: Int): Boolean {
        val h = hour.coerceIn(0, 23)
        val s = startHour.coerceIn(0, 23)
        val e = endHour.coerceIn(0, 23)
        if (s == e) return false
        return if (s < e) {
            h in s until e
        } else {
            h >= s || h < e
        }
    }

    /**
     * Detects active voice/VoIP call using AudioManager mode without requiring
     * READ_PHONE_STATE permission (Play Store friendly).
     */
    fun isPhoneCallActive(context: Context): Boolean {
        return runCatching {
            val am = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val mode = am?.mode ?: AudioManager.MODE_NORMAL
            mode == AudioManager.MODE_IN_CALL ||
                mode == AudioManager.MODE_IN_COMMUNICATION ||
                mode == AudioManager.MODE_RINGTONE
        }.getOrDefault(false)
    }

    /**
     * Pure deterministic resolver mapping user alert configuration into exact
     * native feedback actions (sound, custom URI MediaPlayer / preset tone,
     * volume & fade-in, call & quiet-hours gating, vibration waveform, TTS,
     * and Android notification channel). Covered directly by JVM unit tests.
     */
    fun resolveAlarmFeedbackPlan(
        soundEnabled: Boolean,
        hapticEnabled: Boolean,
        alarmTone: String,
        vibrationPattern: String,
        vibrationOnly: Boolean,
        ttsEnabled: Boolean,
        ttsText: String,
        ttsSpeechRate: Float = 1.0f,
        ttsAudioDucking: Boolean = true,
        ttsAudioChannel: String = "navigation",
        customTonePlayed: Boolean = false,
        customVibrationPlayed: Boolean = false,
        alarmToneUri: String? = null,
        alarmVolume: Float = 0.85f,
        fadeInSeconds: Int = 5,
        pauseMusicOnAlarm: Boolean = true,
        duringCallBehavior: String = "vibrateOnly",
        inPhoneCall: Boolean = false,
        nightQuietActive: Boolean = false,
    ): AlarmFeedbackPlan {
        val callMode = when (duringCallBehavior) {
            "vibrateOnly", "softInEar", "normal" -> duringCallBehavior
            else -> "vibrateOnly"
        }
        val suppressedByQuiet = nightQuietActive && soundEnabled && !vibrationOnly
        val suppressedByCall = inPhoneCall && callMode == "vibrateOnly" && soundEnabled && !vibrationOnly
        val audioBlocked = vibrationOnly || nightQuietActive || (inPhoneCall && callMode == "vibrateOnly")
        val effectiveSound = soundEnabled && !audioBlocked
        val useVoiceCallUsage = effectiveSound && inPhoneCall && callMode == "softInEar"
        val clampedVol = alarmVolume.coerceIn(0.1f, 1.0f)
        val effectiveVolume = when {
            !effectiveSound -> 0f
            useVoiceCallUsage -> minOf(clampedVol, 0.35f)
            else -> clampedVol
        }
        val clampedFadeIn = if (effectiveSound) fadeInSeconds.coerceIn(0, 60) else 0
        val hasCustomUri = !alarmToneUri.isNullOrBlank()
        val useMediaPlayer = effectiveSound && hasCustomUri
        val shouldPlayCustomTone = effectiveSound && (hasCustomUri || alarmTone != "default")
        val useAlarmStream = !useVoiceCallUsage

        val timings = when {
            hapticEnabled -> vibrationTimingsFor(vibrationPattern)
            suppressedByCall -> vibrationTimingsFor(
                if (vibrationPattern == "off") "gentle" else vibrationPattern,
            )
            else -> null
        }
        val effectiveVib = timings != null
        val channelSound = effectiveSound && !customTonePlayed
        val channelHaptic = effectiveVib && !customVibrationPlayed
        val channelId = selectAlertChannelId(sound = channelSound, haptic = channelHaptic)
        val normalizedChannel = when (ttsAudioChannel) {
            "alarm", "media", "navigation" -> ttsAudioChannel
            else -> "navigation"
        }
        return AlarmFeedbackPlan(
            effectiveSound = effectiveSound,
            effectiveVibration = effectiveVib,
            shouldPlayCustomTone = shouldPlayCustomTone,
            useAlarmStream = useAlarmStream,
            useMediaPlayer = useMediaPlayer,
            useVoiceCallUsage = useVoiceCallUsage,
            pauseMusic = effectiveSound && pauseMusicOnAlarm,
            effectiveVolume = effectiveVolume,
            clampedFadeInSeconds = clampedFadeIn,
            suppressedByQuietHours = suppressedByQuiet,
            suppressedByCall = suppressedByCall,
            shouldSpeakTts = ttsEnabled && !audioBlocked && ttsText.isNotBlank(),
            clampedSpeechRate = ttsSpeechRate.coerceIn(0.75f, 1.4f),
            audioChannel = normalizedChannel,
            audioDucking = ttsAudioDucking,
            vibrationTimings = timings,
            notificationChannelId = channelId,
        )
    }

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

    internal fun selectAlertChannelId(sound: Boolean, haptic: Boolean): String {
        return when {
            sound && haptic -> CHANNEL_ALERT_SOUND_VIB
            sound && !haptic -> CHANNEL_ALERT_SOUND_ONLY
            !sound && haptic -> CHANNEL_ALERT_VIB_ONLY
            else -> CHANNEL_ALERT_SILENT
        }
    }

    internal fun vibrationTimingsFor(pattern: String): LongArray? {
        return when (pattern) {
            "off" -> null
            "gentle" -> longArrayOf(0L, 180L, 140L, 180L)
            "intense" -> longArrayOf(0L, 420L, 150L, 420L, 150L, 520L)
            "continuous" -> longArrayOf(0L, 1200L, 180L, 1200L)
            else -> longArrayOf(0L, 160L, 110L, 160L, 110L, 220L) // rapidPulses
        }
    }

    @SuppressLint("MissingPermission")
    private fun triggerVibration(context: Context, timings: LongArray?): Boolean {
        if (timings == null) return false
        return runCatching {
            val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            if (vibrator == null || !vibrator.hasVibrator()) return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val attrs = VibrationAttributes.Builder()
                    .setUsage(VibrationAttributes.USAGE_ALARM)
                    .build()
                vibrator.vibrate(VibrationEffect.createWaveform(timings, -1), attrs)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                val audioAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                @Suppress("DEPRECATION")
                vibrator.vibrate(VibrationEffect.createWaveform(timings, -1), audioAttrs)
            } else {
                @Suppress("DEPRECATION")
                val audioAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                @Suppress("DEPRECATION")
                vibrator.vibrate(timings, -1, audioAttrs)
            }
            true
        }.getOrDefault(false)
    }

    fun stopActiveAudio() {
        synchronized(audioLock) {
            activeFadeRunnable?.let { mainHandler.removeCallbacks(it) }
            activeFadeRunnable = null
            activeStopRunnable?.let { mainHandler.removeCallbacks(it) }
            activeStopRunnable = null
            runCatching { activeMediaPlayer?.stop() }
            runCatching { activeMediaPlayer?.release() }
            activeMediaPlayer = null
            runCatching { activeRingtone?.stop() }
            activeRingtone = null
            runCatching { activeToneGenerator?.release() }
            activeToneGenerator = null
            val am = activeAudioManager
            val req = activeAudioFocusRequest
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && am != null && req != null) {
                runCatching { am.abandonAudioFocusRequest(req) }
            }
            activeAudioManager = null
            activeAudioFocusRequest = null
        }
    }

    private fun playToneSample(
        alarmTone: String,
        useAlarmStream: Boolean = false,
        useVoiceCallStream: Boolean = false,
        effectiveVolume: Float = 0.85f,
    ): Boolean {
        return runCatching {
            val (toneType, durationMs) = when (alarmTone) {
                "chime" -> ToneGenerator.TONE_PROP_ACK to 280
                "bell" -> ToneGenerator.TONE_PROP_BEEP2 to 360
                "urgent" -> ToneGenerator.TONE_CDMA_ALERT_CALL_GUARD to 520
                else -> ToneGenerator.TONE_PROP_BEEP to 300
            }
            val stream = when {
                useVoiceCallStream -> AudioManager.STREAM_VOICE_CALL
                useAlarmStream || alarmTone == "urgent" -> AudioManager.STREAM_ALARM
                else -> AudioManager.STREAM_NOTIFICATION
            }
            val volume = (effectiveVolume.coerceIn(0.1f, 1.0f) * 100f).toInt().coerceIn(10, 100)
            val tg = ToneGenerator(stream, volume)
            synchronized(audioLock) {
                activeToneGenerator = tg
            }
            tg.startTone(toneType, durationMs)
            val releaseRunnable = Runnable {
                synchronized(audioLock) {
                    if (activeToneGenerator === tg) {
                        activeToneGenerator = null
                    }
                }
                runCatching { tg.release() }
            }
            synchronized(audioLock) {
                activeStopRunnable = releaseRunnable
            }
            mainHandler.postDelayed(releaseRunnable, (durationMs + 260).toLong())
            true
        }.getOrDefault(false)
    }

    /**
     * Plays custom URI (system ringtone or local audio file) or default system
     * ringtone via MediaPlayer with volume control, progressive fade-in ramp,
     * and AudioFocus management. Gracefully falls back to Ringtone -> ToneGenerator
     * so an alarm never fails silently.
     */
    private fun playAlarmAudio(
        context: Context,
        alarmTone: String,
        alarmToneUri: String?,
        plan: AlarmFeedbackPlan,
        isTestPreview: Boolean,
    ): Boolean {
        stopActiveAudio()
        val appCtx = context.applicationContext
        val targetUri: Uri? = when {
            !alarmToneUri.isNullOrBlank() -> runCatching { Uri.parse(alarmToneUri) }.getOrNull()
            alarmTone == "default" ->
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            else -> null
        }

        if (targetUri == null) {
            return playToneSample(
                alarmTone = alarmTone,
                useAlarmStream = plan.useAlarmStream,
                useVoiceCallStream = plan.useVoiceCallUsage,
                effectiveVolume = plan.effectiveVolume,
            )
        }

        val usage = when {
            plan.useVoiceCallUsage -> AudioAttributes.USAGE_VOICE_COMMUNICATION
            plan.useAlarmStream -> AudioAttributes.USAGE_ALARM
            else -> AudioAttributes.USAGE_NOTIFICATION_EVENT
        }
        val attrs = AudioAttributes.Builder()
            .setUsage(usage)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()

        val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        if (am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            runCatching {
                val gainType = if (plan.pauseMusic) {
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
                } else {
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
                }
                val req = AudioFocusRequest.Builder(gainType)
                    .setAudioAttributes(attrs)
                    .build()
                am.requestAudioFocus(req)
                synchronized(audioLock) {
                    activeAudioManager = am
                    activeAudioFocusRequest = req
                }
            }
        }

        val maxPlayMs = if (isTestPreview) 5_000L else 7_500L
        val targetVol = plan.effectiveVolume.coerceIn(0.1f, 1.0f)
        val fadeSec = minOf(plan.clampedFadeInSeconds, if (isTestPreview) 4 else 5)
        val fadeMs = fadeSec * 1_000L

        var createdPlayer: MediaPlayer? = null
        val mediaStarted = runCatching {
            val mp = MediaPlayer().also { createdPlayer = it }.apply {
                setAudioAttributes(attrs)
                setDataSource(appCtx, targetUri)
                isLooping = !isTestPreview
                prepare()
            }
            val startVol = if (fadeMs > 0L) minOf(targetVol, 0.08f) else targetVol
            mp.setVolume(startVol, startVol)
            mp.setOnCompletionListener {
                stopActiveAudio()
            }
            mp.setOnErrorListener { _, _, _ ->
                stopActiveAudio()
                true
            }
            mp.start()
            synchronized(audioLock) {
                activeMediaPlayer = mp
            }
            if (fadeMs > 0L) {
                val startedAt = SystemClock.elapsedRealtime()
                val stepMs = 200L
                val fadeRunnable = object : Runnable {
                    override fun run() {
                        val currentPlayer = synchronized(audioLock) { activeMediaPlayer }
                        if (currentPlayer !== mp) return
                        val elapsed = (SystemClock.elapsedRealtime() - startedAt).coerceAtLeast(0L)
                        val progress = (elapsed.toFloat() / fadeMs.toFloat()).coerceIn(0f, 1f)
                        val vol = startVol + (targetVol - startVol) * progress
                        runCatching { mp.setVolume(vol, vol) }
                        if (progress < 1f) {
                            mainHandler.postDelayed(this, stepMs)
                        }
                    }
                }
                synchronized(audioLock) {
                    activeFadeRunnable = fadeRunnable
                }
                mainHandler.postDelayed(fadeRunnable, stepMs)
            }
            val stopRunnable = Runnable { stopActiveAudio() }
            synchronized(audioLock) {
                activeStopRunnable = stopRunnable
            }
            mainHandler.postDelayed(stopRunnable, maxPlayMs)
            true
        }.getOrElse {
            runCatching { createdPlayer?.release() }
            false
        }

        if (mediaStarted) return true

        val ringtoneStarted = runCatching {
            val ringtone = RingtoneManager.getRingtone(appCtx, targetUri) ?: return@runCatching false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                ringtone.audioAttributes = attrs
                ringtone.volume = targetVol
            }
            ringtone.play()
            synchronized(audioLock) {
                activeRingtone = ringtone
            }
            val stopRunnable = Runnable { stopActiveAudio() }
            synchronized(audioLock) {
                activeStopRunnable = stopRunnable
            }
            mainHandler.postDelayed(stopRunnable, maxPlayMs)
            true
        }.getOrDefault(false)

        if (ringtoneStarted) return true

        return playToneSample(
            alarmTone = alarmTone,
            useAlarmStream = plan.useAlarmStream,
            useVoiceCallStream = plan.useVoiceCallUsage,
            effectiveVolume = targetVol,
        )
    }

    private fun speakAnnouncement(
        context: Context,
        text: String,
        localeTag: String,
        speechRate: Float = 1.0f,
        voiceName: String? = null,
        audioDucking: Boolean = true,
        audioChannel: String = "navigation",
        onComplete: (() -> Unit)? = null,
    ) {
        val clean = text.trim()
        if (clean.isEmpty()) {
            onComplete?.invoke()
            return
        }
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
        var focusReq: AudioFocusRequest? = null
        if (audioDucking && am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            runCatching {
                val built = AudioFocusRequest.Builder(
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK,
                )
                    .setAudioAttributes(attrs)
                    .build()
                focusReq = built
                am.requestAudioFocus(built)
            }
        }
        val ttsRef = java.util.concurrent.atomic.AtomicReference<TextToSpeech?>(null)
        val utteranceId = "baquia_parking_tts_${System.currentTimeMillis()}"
        val cleanedUp = AtomicBoolean(false)
        var timeoutRunnable: Runnable? = null
        fun cleanup() {
            if (!cleanedUp.compareAndSet(false, true)) return
            timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            timeoutRunnable = null
            val req = focusReq
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && req != null && am != null) {
                runCatching { am.abandonAudioFocusRequest(req) }
            }
            runCatching { ttsRef.getAndSet(null)?.shutdown() }
            onComplete?.invoke()
        }
        val timeout = Runnable { cleanup() }
        timeoutRunnable = timeout
        mainHandler.postDelayed(timeout, 6_000L)
        val created = TextToSpeech(appCtx) { status ->
            val engine = ttsRef.get() ?: run {
                cleanup()
                return@TextToSpeech
            }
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
                if (!voiceName.isNullOrBlank()) {
                    val matchedVoice = runCatching {
                        engine.voices?.firstOrNull { it.name == voiceName }
                    }.getOrNull()
                    if (matchedVoice != null) {
                        engine.voice = matchedVoice
                    }
                }
                engine.setAudioAttributes(attrs)
                engine.setSpeechRate(speechRate.coerceIn(0.75f, 1.4f))
                engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) {}
                    override fun onDone(id: String?) {
                        if (id == utteranceId) cleanup()
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String?) {
                        if (id == null || id == utteranceId) cleanup()
                    }
                })
                engine.speak(clean, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
            }.onFailure {
                cleanup()
            }
        }
        ttsRef.set(created)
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
            .putLong(KEY_SECONDARY_TRIGGER_AT_MS, payload.secondaryTriggerAtMs)
            .putString(KEY_SECONDARY_TITLE, payload.secondaryTitle)
            .putString(KEY_SECONDARY_BODY, payload.secondaryBody)
            .putString(KEY_SECONDARY_TTS_TEXT, payload.secondaryTtsText)
            .putString(KEY_ONGOING_TITLE, payload.ongoingTitle)
            .putString(KEY_ONGOING_BODY, payload.ongoingBody)
            .putBoolean(KEY_SOUND, payload.soundEnabled)
            .putBoolean(KEY_HAPTIC, payload.hapticEnabled)
            .putString(KEY_ALARM_TONE, payload.alarmTone)
            .putString(KEY_ALARM_TONE_URI, payload.alarmToneUri ?: "")
            .putFloat(KEY_ALARM_VOLUME, payload.alarmVolume.coerceIn(0.1f, 1.0f))
            .putInt(KEY_FADE_IN_SECONDS, payload.fadeInSeconds.coerceIn(0, 60))
            .putString(KEY_VIB_PATTERN, payload.vibrationPattern)
            .putBoolean(KEY_VIB_ONLY, payload.vibrationOnly)
            .putBoolean(KEY_PAUSE_MUSIC, payload.pauseMusicOnAlarm)
            .putString(KEY_DURING_CALL, payload.duringCallBehavior)
            .putInt(KEY_SNOOZE_MINUTES, payload.snoozeMinutes.coerceIn(5, 30))
            .putString(KEY_SNOOZE_LABEL, payload.snoozeActionLabel)
            .putBoolean(KEY_NIGHT_QUIET_ENABLED, payload.nightQuietModeEnabled)
            .putInt(KEY_NIGHT_QUIET_START, payload.nightQuietStartHour.coerceIn(0, 23))
            .putInt(KEY_NIGHT_QUIET_END, payload.nightQuietEndHour.coerceIn(0, 23))
            .putBoolean(KEY_TTS_ENABLED, payload.ttsEnabled)
            .putString(KEY_TTS_TEXT, payload.ttsText)
            .putString(KEY_TTS_LOCALE, payload.ttsLocale)
            .putFloat(KEY_TTS_SPEECH_RATE, payload.ttsSpeechRate.coerceIn(0.75f, 1.4f))
            .putString(KEY_TTS_VOICE_NAME, payload.ttsVoiceName ?: "")
            .putBoolean(KEY_TTS_AUDIO_DUCKING, payload.ttsAudioDucking)
            .putString(KEY_TTS_AUDIO_CHANNEL, payload.ttsAudioChannel)
            .putString(KEY_MARK_LEFT_LABEL, payload.markLeftLabel)
            .putString(KEY_OPEN_MAP_LABEL, payload.openMapLabel)
            .putString(KEY_OPEN_BLINKAY_LABEL, payload.openBlinkayLabel)
            .putBoolean(KEY_IS_METERED, payload.isMetered)
            .putString(KEY_BLINKAY_ADDR, payload.blinkayAddress)
            .putBoolean(KEY_SHOW_ONGOING, payload.showOngoing)
            .putBoolean(KEY_FIRED, false)
            .putBoolean(KEY_SECONDARY_FIRED, false)
            .remove(KEY_DISMISSED_SESSION_ID)
            .apply()

        var scheduled = false
        var exact = false
        val now = System.currentTimeMillis()
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val useExact = canScheduleExactAlarms(context)

        fun armSlot(triggerAtMs: Long, pi: PendingIntent): Pair<Boolean, Boolean> {
            am.cancel(pi)
            if (triggerAtMs <= now + 1_000L) return false to false
            return try {
                if (useExact) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    true to true
                } else {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    true to false
                }
            } catch (_: SecurityException) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                true to false
            }
        }

        val (primaryScheduled, primaryExact) = armSlot(
            payload.triggerAtMs,
            buildAlarmPendingIntent(context, payload.sessionId),
        )
        val (secondaryScheduled, secondaryExact) = armSlot(
            payload.secondaryTriggerAtMs,
            buildSecondaryAlarmPendingIntent(context, payload.sessionId),
        )
        scheduled = primaryScheduled || secondaryScheduled
        exact = (primaryScheduled && primaryExact) || (secondaryScheduled && secondaryExact)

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

    fun snoozeAlarm(context: Context, snoozeMinutes: Int) {
        stopActiveAudio()
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID_ALARM)
        val payload = loadSavedPayload(context) ?: return
        val clampedMins = snoozeMinutes.coerceIn(5, 30)
        val now = System.currentTimeMillis()
        val nextTriggerAtMs = now + clampedMins * 60_000L
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val keepSecondary = !prefs.getBoolean(KEY_SECONDARY_FIRED, false) &&
            payload.secondaryTriggerAtMs > now + 1_000L
        scheduleAlarm(
            context,
            payload.copy(
                triggerAtMs = nextTriggerAtMs,
                snoozeMinutes = clampedMins,
                secondaryTriggerAtMs = if (keepSecondary) payload.secondaryTriggerAtMs else 0L,
            ),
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
        alarmToneUri: String? = null,
        alarmVolume: Float = 0.85f,
        fadeInSeconds: Int = 0,
        vibrationPattern: String,
        vibrationOnly: Boolean,
        pauseMusicOnAlarm: Boolean = true,
        duringCallBehavior: String = "vibrateOnly",
        ttsEnabled: Boolean,
        ttsText: String,
        ttsLocale: String,
        ttsSpeechRate: Float = 1.0f,
        ttsVoiceName: String? = null,
        ttsAudioDucking: Boolean = true,
        ttsAudioChannel: String = "navigation",
    ): Boolean {
        ensureNotificationChannels(context)
        val inCall = isPhoneCallActive(context)
        val initialPlan = resolveAlarmFeedbackPlan(
            soundEnabled = soundEnabled,
            hapticEnabled = hapticEnabled,
            alarmTone = alarmTone,
            vibrationPattern = vibrationPattern,
            vibrationOnly = vibrationOnly,
            ttsEnabled = ttsEnabled,
            ttsText = ttsText,
            ttsSpeechRate = ttsSpeechRate,
            ttsAudioDucking = ttsAudioDucking,
            ttsAudioChannel = ttsAudioChannel,
            customTonePlayed = false,
            alarmToneUri = alarmToneUri,
            alarmVolume = alarmVolume,
            fadeInSeconds = fadeInSeconds,
            pauseMusicOnAlarm = pauseMusicOnAlarm,
            duringCallBehavior = duringCallBehavior,
            inPhoneCall = inCall,
            nightQuietActive = false,
        )

        val vibrationTriggered = if (initialPlan.effectiveVibration) {
            triggerVibration(context, initialPlan.vibrationTimings)
        } else {
            false
        }
        var customTonePlayed = false
        if (initialPlan.effectiveSound) {
            customTonePlayed = playAlarmAudio(
                context = context,
                alarmTone = alarmTone,
                alarmToneUri = alarmToneUri,
                plan = initialPlan,
                isTestPreview = true,
            )
        }
        if (initialPlan.shouldSpeakTts) {
            speakAnnouncement(
                context = context,
                text = ttsText,
                localeTag = ttsLocale,
                speechRate = initialPlan.clampedSpeechRate,
                voiceName = ttsVoiceName,
                audioDucking = initialPlan.audioDucking,
                audioChannel = initialPlan.audioChannel,
            )
        }

        val finalPlan = resolveAlarmFeedbackPlan(
            soundEnabled = soundEnabled,
            hapticEnabled = hapticEnabled,
            alarmTone = alarmTone,
            vibrationPattern = vibrationPattern,
            vibrationOnly = vibrationOnly,
            ttsEnabled = ttsEnabled,
            ttsText = ttsText,
            ttsSpeechRate = ttsSpeechRate,
            ttsAudioDucking = ttsAudioDucking,
            ttsAudioChannel = ttsAudioChannel,
            customTonePlayed = customTonePlayed,
            customVibrationPlayed = vibrationTriggered,
            alarmToneUri = alarmToneUri,
            alarmVolume = alarmVolume,
            fadeInSeconds = fadeInSeconds,
            pauseMusicOnAlarm = pauseMusicOnAlarm,
            duringCallBehavior = duringCallBehavior,
            inPhoneCall = inCall,
            nightQuietActive = false,
        )

        if (hasNotificationPermission(context)) {
            val openAppPi = buildOpenAppPendingIntent(context)
            val builder = NotificationCompat.Builder(context, finalPlan.notificationChannelId)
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
        stopActiveAudio()
        cancelAlarmManagerOnly(context)
        val nm = NotificationManagerCompat.from(context)
        nm.cancel(NOTIFICATION_ID_ALARM)
        nm.cancel(NOTIFICATION_ID_ONGOING)

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()
            .putBoolean(KEY_ACTIVE, false)
            .remove(KEY_SESSION_ID)
            .remove(KEY_TRIGGER_AT_MS)
            .remove(KEY_SECONDARY_TRIGGER_AT_MS)
            .remove(KEY_SECONDARY_TITLE)
            .remove(KEY_SECONDARY_BODY)
            .remove(KEY_SECONDARY_TTS_TEXT)
            .putBoolean(KEY_FIRED, false)
            .putBoolean(KEY_SECONDARY_FIRED, false)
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
        val savedSnooze = prefs.getInt(KEY_SNOOZE_MINUTES, 10).coerceIn(5, 30)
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
            alarmToneUri = prefs.getString(KEY_ALARM_TONE_URI, "")?.trim()?.takeIf { it.isNotEmpty() },
            alarmVolume = prefs.getFloat(KEY_ALARM_VOLUME, 0.85f).coerceIn(0.1f, 1.0f),
            fadeInSeconds = prefs.getInt(KEY_FADE_IN_SECONDS, 5).coerceIn(0, 60),
            vibrationPattern = prefs.getString(KEY_VIB_PATTERN, "rapidPulses") ?: "rapidPulses",
            vibrationOnly = prefs.getBoolean(KEY_VIB_ONLY, false),
            pauseMusicOnAlarm = prefs.getBoolean(KEY_PAUSE_MUSIC, true),
            duringCallBehavior = prefs.getString(KEY_DURING_CALL, "vibrateOnly") ?: "vibrateOnly",
            snoozeMinutes = savedSnooze,
            snoozeActionLabel = prefs.getString(KEY_SNOOZE_LABEL, "Posponer $savedSnooze min")
                ?: "Posponer $savedSnooze min",
            nightQuietModeEnabled = prefs.getBoolean(KEY_NIGHT_QUIET_ENABLED, false),
            nightQuietStartHour = prefs.getInt(KEY_NIGHT_QUIET_START, 23).coerceIn(0, 23),
            nightQuietEndHour = prefs.getInt(KEY_NIGHT_QUIET_END, 7).coerceIn(0, 23),
            ttsEnabled = prefs.getBoolean(KEY_TTS_ENABLED, false),
            ttsText = prefs.getString(KEY_TTS_TEXT, "") ?: "",
            ttsLocale = prefs.getString(KEY_TTS_LOCALE, "es-AR") ?: "es-AR",
            ttsSpeechRate = prefs.getFloat(KEY_TTS_SPEECH_RATE, 1.0f),
            ttsVoiceName = prefs.getString(KEY_TTS_VOICE_NAME, "")?.trim()?.takeIf { it.isNotEmpty() },
            ttsAudioDucking = prefs.getBoolean(KEY_TTS_AUDIO_DUCKING, true),
            ttsAudioChannel = prefs.getString(KEY_TTS_AUDIO_CHANNEL, "navigation") ?: "navigation",
            markLeftLabel = prefs.getString(KEY_MARK_LEFT_LABEL, "Ya salí") ?: "Ya salí",
            openMapLabel = prefs.getString(KEY_OPEN_MAP_LABEL, "Abrir mapa") ?: "Abrir mapa",
            openBlinkayLabel = prefs.getString(KEY_OPEN_BLINKAY_LABEL, "Abrir Blinkay") ?: "Abrir Blinkay",
            isMetered = prefs.getBoolean(KEY_IS_METERED, false),
            blinkayAddress = prefs.getString(KEY_BLINKAY_ADDR, "") ?: "",
            showOngoing = prefs.getBoolean(KEY_SHOW_ONGOING, true),
            secondaryTriggerAtMs = prefs.getLong(KEY_SECONDARY_TRIGGER_AT_MS, 0L),
            secondaryTitle = prefs.getString(KEY_SECONDARY_TITLE, "") ?: "",
            secondaryBody = prefs.getString(KEY_SECONDARY_BODY, "") ?: "",
            secondaryTtsText = prefs.getString(KEY_SECONDARY_TTS_TEXT, "") ?: "",
        )
    }

    @SuppressLint("MissingPermission")
    fun rescheduleIfPending(context: Context) {
        ensureNotificationChannels(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val payload = loadSavedPayload(context) ?: return
        val now = System.currentTimeMillis()
        var primaryFired = prefs.getBoolean(KEY_FIRED, false)
        var secondaryFired = prefs.getBoolean(KEY_SECONDARY_FIRED, false)

        val missedPrimary = !primaryFired && payload.triggerAtMs > 0L && payload.triggerAtMs <= now + 1_000L
        val missedSecondary = !secondaryFired && payload.secondaryTriggerAtMs > 0L && payload.secondaryTriggerAtMs <= now + 1_000L

        if (missedPrimary || missedSecondary) {
            if (missedPrimary) primaryFired = true
            if (missedSecondary) secondaryFired = true
            prefs.edit()
                .putBoolean(KEY_FIRED, primaryFired)
                .putBoolean(KEY_SECONDARY_FIRED, secondaryFired)
                .apply()

            if (hasNotificationPermission(context)) {
                val langPrefix = payload.ttsLocale.lowercase().take(2)
                val recoveryTitle = when (langPrefix) {
                    "en" -> "Parking alert elapsed while off"
                    "pt" -> "Alerta de estacionamento vencido"
                    else -> "Alerta de estacionamiento vencida"
                }
                val baseBody = if (missedSecondary && payload.secondaryBody.isNotBlank()) {
                    payload.secondaryBody
                } else {
                    payload.body
                }
                val recoveryBody = baseBody.ifBlank {
                    when (langPrefix) {
                        "en" -> "Your parking reminder passed while the device was powered off. Check your vehicle."
                        "pt" -> "Seu lembrete de estacionamento venceu com o aparelho desligado. Verifique seu veículo."
                        else -> "Tu recordatorio de estacionamiento venció mientras el equipo estaba apagado. Revisá tu vehículo."
                    }
                }
                val openAppPi = buildOpenAppPendingIntent(context)
                val markLeftPi = buildMarkLeftPendingIntent(context, payload.sessionId)
                val builder = NotificationCompat.Builder(context, CHANNEL_ALERT_SOUND_VIB)
                    .setSmallIcon(R.mipmap.ic_launcher)
                    .setContentTitle(recoveryTitle)
                    .setContentText(recoveryBody)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(recoveryBody))
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setCategory(NotificationCompat.CATEGORY_ALARM)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setAutoCancel(true)
                    .setContentIntent(openAppPi)
                    .addAction(0, payload.markLeftLabel, markLeftPi)
                if (payload.isMetered) {
                    builder.addAction(0, payload.openBlinkayLabel, buildOpenBlinkayPendingIntent(context))
                }
                NotificationManagerCompat.from(context).notify(NOTIFICATION_ID_ALARM, builder.build())
            }
        }

        val pendingPrimary = if (!primaryFired && payload.triggerAtMs > now + 1_000L) payload.triggerAtMs else 0L
        val pendingSecondary = if (!secondaryFired && payload.secondaryTriggerAtMs > now + 1_000L) payload.secondaryTriggerAtMs else 0L
        if (pendingPrimary == 0L && pendingSecondary == 0L) {
            if (payload.showOngoing && hasNotificationPermission(context)) {
                showOngoingNotification(context, payload)
            }
            return
        }
        scheduleAlarm(
            context,
            payload.copy(
                triggerAtMs = pendingPrimary,
                secondaryTriggerAtMs = pendingSecondary,
            ),
        )
        // Preserve already-fired flags accurately after rescheduling.
        prefs.edit()
            .putBoolean(KEY_FIRED, primaryFired)
            .putBoolean(KEY_SECONDARY_FIRED, secondaryFired)
            .apply()
    }

    @SuppressLint("MissingPermission")
    fun handleAlarmFired(
        context: Context,
        isSecondary: Boolean = false,
        onFeedbackFinished: (() -> Unit)? = null,
    ) {
        ensureNotificationChannels(context)
        val payload = loadSavedPayload(context)
        if (payload == null) {
            onFeedbackFinished?.invoke()
            return
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean(if (isSecondary) KEY_SECONDARY_FIRED else KEY_FIRED, true)
            .apply()

        val effectiveTitle = if (isSecondary && payload.secondaryTitle.isNotBlank()) {
            payload.secondaryTitle
        } else {
            payload.title
        }
        val effectiveBody = if (isSecondary && payload.secondaryBody.isNotBlank()) {
            payload.secondaryBody
        } else {
            payload.body
        }
        val effectiveTtsText = if (isSecondary && payload.secondaryTtsText.isNotBlank()) {
            payload.secondaryTtsText
        } else if (isSecondary) {
            "$effectiveTitle. $effectiveBody"
        } else {
            payload.ttsText
        }

        val currentHour = Calendar.getInstance(TimeZone.getTimeZone("GMT-03:00")).get(Calendar.HOUR_OF_DAY)
        val nightQuietActive = payload.nightQuietModeEnabled &&
            isHourInQuietWindow(currentHour, payload.nightQuietStartHour, payload.nightQuietEndHour)
        val inCall = isPhoneCallActive(context)

        val speech = effectiveTtsText.ifBlank { "$effectiveTitle. $effectiveBody" }
        val initialPlan = resolveAlarmFeedbackPlan(
            soundEnabled = payload.soundEnabled,
            hapticEnabled = payload.hapticEnabled,
            alarmTone = payload.alarmTone,
            vibrationPattern = payload.vibrationPattern,
            vibrationOnly = payload.vibrationOnly,
            ttsEnabled = payload.ttsEnabled,
            ttsText = speech,
            ttsSpeechRate = payload.ttsSpeechRate,
            ttsAudioDucking = payload.ttsAudioDucking,
            ttsAudioChannel = payload.ttsAudioChannel,
            customTonePlayed = false,
            alarmToneUri = payload.alarmToneUri,
            alarmVolume = payload.alarmVolume,
            fadeInSeconds = payload.fadeInSeconds,
            pauseMusicOnAlarm = payload.pauseMusicOnAlarm,
            duringCallBehavior = payload.duringCallBehavior,
            inPhoneCall = inCall,
            nightQuietActive = nightQuietActive,
        )

        val vibrationTriggered = if (initialPlan.effectiveVibration) {
            triggerVibration(context, initialPlan.vibrationTimings)
        } else {
            false
        }
        var customTonePlayed = false
        if (initialPlan.effectiveSound) {
            customTonePlayed = playAlarmAudio(
                context = context,
                alarmTone = payload.alarmTone,
                alarmToneUri = payload.alarmToneUri,
                plan = initialPlan,
                isTestPreview = false,
            )
        }

        val finalPlan = resolveAlarmFeedbackPlan(
            soundEnabled = payload.soundEnabled,
            hapticEnabled = payload.hapticEnabled,
            alarmTone = payload.alarmTone,
            vibrationPattern = payload.vibrationPattern,
            vibrationOnly = payload.vibrationOnly,
            ttsEnabled = payload.ttsEnabled,
            ttsText = speech,
            ttsSpeechRate = payload.ttsSpeechRate,
            ttsAudioDucking = payload.ttsAudioDucking,
            ttsAudioChannel = payload.ttsAudioChannel,
            customTonePlayed = customTonePlayed,
            customVibrationPlayed = vibrationTriggered,
            alarmToneUri = payload.alarmToneUri,
            alarmVolume = payload.alarmVolume,
            fadeInSeconds = payload.fadeInSeconds,
            pauseMusicOnAlarm = payload.pauseMusicOnAlarm,
            duringCallBehavior = payload.duringCallBehavior,
            inPhoneCall = inCall,
            nightQuietActive = nightQuietActive,
        )

        if (hasNotificationPermission(context)) {
            val openAppPi = buildOpenAppPendingIntent(context)
            val snoozePi = buildSnoozePendingIntent(context, payload.snoozeMinutes)
            val markLeftPi = buildMarkLeftPendingIntent(context, payload.sessionId)

            val builder = NotificationCompat.Builder(context, finalPlan.notificationChannelId)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(effectiveTitle)
                .setContentText(effectiveBody)
                .setStyle(NotificationCompat.BigTextStyle().bigText(effectiveBody))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setContentIntent(openAppPi)
                .addAction(0, payload.snoozeActionLabel, snoozePi)
                .addAction(0, payload.markLeftLabel, markLeftPi)

            if (payload.isMetered) {
                val blinkayPi = buildOpenBlinkayPendingIntent(context)
                builder.addAction(0, payload.openBlinkayLabel, blinkayPi)
            }

            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                var defaults = 0
                if (finalPlan.effectiveSound && !customTonePlayed) {
                    defaults = defaults or Notification.DEFAULT_SOUND
                }
                if (finalPlan.effectiveVibration && !vibrationTriggered) {
                    defaults = defaults or Notification.DEFAULT_VIBRATE
                }
                builder.setDefaults(defaults)
            }

            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID_ALARM, builder.build())
        }

        if (finalPlan.shouldSpeakTts) {
            speakAnnouncement(
                context = context,
                text = speech,
                localeTag = payload.ttsLocale,
                speechRate = finalPlan.clampedSpeechRate,
                voiceName = payload.ttsVoiceName,
                audioDucking = finalPlan.audioDucking,
                audioChannel = finalPlan.audioChannel,
                onComplete = onFeedbackFinished,
            )
        } else if (customTonePlayed) {
            val usedMediaOrDefault = finalPlan.useMediaPlayer || payload.alarmTone == "default"
            val delayMs = if (usedMediaOrDefault) 7_800L else 900L
            mainHandler.postDelayed({ onFeedbackFinished?.invoke() }, delayMs)
        } else {
            onFeedbackFinished?.invoke()
        }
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
        am.cancel(buildAlarmPendingIntent(context, ""))
        am.cancel(buildSecondaryAlarmPendingIntent(context, ""))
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

    private fun buildSecondaryAlarmPendingIntent(context: Context, sessionId: String): PendingIntent {
        val intent = Intent(context, ParkingAlarmReceiver::class.java).apply {
            action = ACTION_PARKING_ALARM_SECONDARY
            putExtra(KEY_SESSION_ID, sessionId)
        }
        return PendingIntent.getBroadcast(
            context,
            REQ_CODE_ALARM_SECONDARY,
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

    private fun buildSnoozePendingIntent(context: Context, snoozeMinutes: Int): PendingIntent {
        val intent = Intent(context, ParkingAlarmReceiver::class.java).apply {
            action = ACTION_SNOOZE
            putExtra(KEY_SNOOZE_MINUTES, snoozeMinutes.coerceIn(5, 30))
        }
        return PendingIntent.getBroadcast(
            context,
            REQ_CODE_SNOOZE,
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
