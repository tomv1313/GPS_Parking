package ar.com.hqsolutions.estacionar

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.speech.tts.TextToSpeech
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Lightweight foreground-only native Android bridge for Baquía Estacionar.
 *
 * Strictly Google Play compliant:
 * - Uses only ACCESS_FINE_LOCATION / ACCESS_COARSE_LOCATION while foregrounded.
 * - Uses AlarmManager (exact when granted, graceful fallback otherwise) for parking reminders.
 * - Never requests ACCESS_BACKGROUND_LOCATION or battery optimization exemption.
 */
class ParkingNativeBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "ar.com.hqsolutions.estacionar/native"
        const val LOCATION_STREAM_CHANNEL = "ar.com.hqsolutions.estacionar/location_stream"
        const val REQ_LOCATION_PERMISSION = 4102
        const val REQ_ENABLE_LOCATION = 4103
        const val REQ_NOTIFICATION_PERMISSION = 4104
        const val REQ_RINGTONE_PICKER = 4105
        const val REQ_AUDIO_FILE_PICKER = 4106
        const val REQ_BLUETOOTH_PERMISSION = 4107
        private const val FRESH_FIX_MAX_AGE_MS = 20_000L
        private const val SINGLE_FIX_TIMEOUT_MS = 10_000L
        private const val STREAM_MIN_TIME_MS = 3_000L
        private const val STREAM_MIN_DISTANCE_M = 5f
    }

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, LOCATION_STREAM_CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val locationManager =
        activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingEnableLocationResult: MethodChannel.Result? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var pendingBluetoothPermissionResult: MethodChannel.Result? = null
    private var pendingRingtoneResult: MethodChannel.Result? = null
    private var pendingAudioFileResult: MethodChannel.Result? = null
    private var pendingAuthCode: String? = null
    private var locationEventSink: EventChannel.EventSink? = null
    private var streamListener: LocationListener? = null
    private var activeSingleFixSignal: CancellationSignal? = null
    private var activeSingleFixListener: LocationListener? = null

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        ParkingAlarmScheduler.ensureNotificationChannels(activity)
    }

    fun handleIncomingIntent(intent: Intent?) {
        val uri = intent?.data ?: return
        if (uri.scheme == "baquiaparking" && uri.host == "auth") {
            val code = uri.getQueryParameter("code")?.trim()?.takeIf { it.isNotEmpty() } ?: return
            val state = uri.getQueryParameter("state")?.trim()?.takeIf { it.isNotEmpty() }
            val payload = if (state != null) "$code|$state" else code
            pendingAuthCode = payload
            // Clear intent data so activity recreation does not re-dispatch a consumed link code.
            intent.data = null
            mainHandler.post {
                runCatching {
                    methodChannel.invokeMethod(
                        "onNativeAuthCode",
                        payload,
                        object : MethodChannel.Result {
                            override fun success(result: Any?) {
                                if (pendingAuthCode == payload) pendingAuthCode = null
                            }

                            override fun error(
                                errorCode: String,
                                errorMessage: String?,
                                errorDetails: Any?,
                            ) {
                                // Keep pendingAuthCode for pull-based retry if Flutter wasn't ready
                            }

                            override fun notImplemented() {
                                // Keep pendingAuthCode until Flutter attaches its handler
                            }
                        },
                    )
                }
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasLocationPermission" -> result.success(hasLocationPermission())
            "requestLocationPermission" -> requestLocationPermission(result)
            "isLocationEnabled" -> result.success(isLocationEnabled())
            "requestEnableLocation" -> requestEnableLocation(result)
            "getCurrentLocation" -> fetchCurrentLocation(result)
            "hasNotificationPermission" ->
                result.success(ParkingAlarmScheduler.hasNotificationPermission(activity))
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "hasBluetoothConnectPermission" ->
                result.success(ParkingBluetoothDisconnectReceiver.hasBluetoothConnectPermission(activity))
            "requestBluetoothConnectPermission" -> requestBluetoothConnectPermission(result)
            "syncBtCarDisconnectConfig" -> {
                val args = call.arguments as? Map<*, *>
                ParkingBluetoothDisconnectReceiver.saveConfig(
                    context = activity,
                    enabled = args?.get("enabled") as? Boolean ?: false,
                    deviceName = (args?.get("deviceName") as? String).orEmpty(),
                    notifTitle = (args?.get("notifTitle") as? String).orEmpty(),
                    notifBody = (args?.get("notifBody") as? String).orEmpty(),
                )
                result.success(true)
            }
            "canScheduleExactAlarms" ->
                result.success(ParkingAlarmScheduler.canScheduleExactAlarms(activity))
            "openExactAlarmSettings" -> openExactAlarmSettings(result)
            "scheduleParkingAlarm" -> handleScheduleParkingAlarm(call, result)
            "testParkingAlarm" -> handleTestParkingAlarm(call, result)
            "stopTestParkingAlarm" -> {
                ParkingAlarmScheduler.stopActiveAudio()
                result.success(true)
            }
            "pickSystemRingtone" -> handlePickSystemRingtone(call, result)
            "pickLocalAudioFile" -> handlePickLocalAudioFile(result)
            "listTtsVoices" -> handleListTtsVoices(result)
            "cancelParkingAlarm" -> {
                ParkingAlarmScheduler.cancelAlarm(activity)
                result.success(true)
            }
            "consumeDismissedSessionId" -> {
                result.success(ParkingAlarmScheduler.consumeDismissedSessionId(activity))
            }
            "consumePendingAuthCode" -> {
                val code = pendingAuthCode
                pendingAuthCode = null
                result.success(code)
            }
            "openExternalUrl" -> handleOpenExternalUrl(call, result)
            "dialPhoneNumber" -> handleDialPhoneNumber(call, result)
            "openBlinkay" -> handleOpenBlinkay(call, result)
            "setKeepScreenOn" -> {
                val enabled = call.arguments as? Boolean ?: false
                activity.runOnUiThread {
                    if (enabled) {
                        activity.window?.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        activity.window?.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
                result.success(true)
            }
            "isDeviceCharging" -> {
                val intent = activity.registerReceiver(
                    null,
                    android.content.IntentFilter(android.content.Intent.ACTION_BATTERY_CHANGED),
                )
                val status = intent?.getIntExtra(android.os.BatteryManager.EXTRA_STATUS, -1) ?: -1
                val plugged = intent?.getIntExtra(android.os.BatteryManager.EXTRA_PLUGGED, 0) ?: 0
                val charging = status == android.os.BatteryManager.BATTERY_STATUS_CHARGING ||
                    status == android.os.BatteryManager.BATTERY_STATUS_FULL ||
                    plugged != 0
                result.success(charging)
            }
            else -> result.notImplemented()
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    private fun requestLocationPermission(result: MethodChannel.Result) {
        if (hasLocationPermission()) {
            result.success(true)
            return
        }
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            ),
            REQ_LOCATION_PERMISSION,
        )
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (ParkingAlarmScheduler.hasNotificationPermission(activity)) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        pendingNotificationPermissionResult?.success(false)
        pendingNotificationPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_NOTIFICATION_PERMISSION,
        )
    }

    private fun requestBluetoothConnectPermission(result: MethodChannel.Result) {
        if (ParkingBluetoothDisconnectReceiver.hasBluetoothConnectPermission(activity)) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            result.success(true)
            return
        }
        pendingBluetoothPermissionResult?.success(false)
        pendingBluetoothPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
            REQ_BLUETOOTH_PERMISSION,
        )
    }

    private fun openExactAlarmSettings(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            result.success(true)
            return
        }
        try {
            val intent = Intent(
                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                Uri.parse("package:${activity.packageName}"),
            )
            activity.startActivity(intent)
            result.success(true)
        } catch (_: Throwable) {
            result.success(false)
        }
    }

    private fun handleScheduleParkingAlarm(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.error("INVALID_ARGS", "Argumentos de alarma inválidos", null)
            return
        }
        val sessionId = (args["sessionId"] as? String).orEmpty()
        val triggerAtMs = (args["triggerAtMs"] as? Number)?.toLong() ?: 0L
        val title = (args["title"] as? String).orEmpty().ifBlank { "Recordatorio de estacionamiento" }
        val body = (args["body"] as? String).orEmpty()
        val ongoingTitle = (args["ongoingTitle"] as? String).orEmpty().ifBlank { "Auto estacionado" }
        val ongoingBody = (args["ongoingBody"] as? String).orEmpty()
        val soundEnabled = args["soundEnabled"] as? Boolean ?: true
        val hapticEnabled = args["hapticEnabled"] as? Boolean ?: true
        val isMetered = args["isMetered"] as? Boolean ?: false
        val blinkayAddress = (args["blinkayAddress"] as? String).orEmpty()
        val showOngoing = args["showOngoing"] as? Boolean ?: true
        val alarmTone = (args["alarmTone"] as? String).orEmpty().ifBlank { "default" }
        val alarmToneUri = (args["alarmToneUri"] as? String)?.trim()?.takeIf { it.isNotEmpty() }
        val alarmVolume = ((args["alarmVolume"] as? Number)?.toFloat() ?: 0.85f).coerceIn(0.1f, 1.0f)
        val fadeInSeconds = ((args["fadeInSeconds"] as? Number)?.toInt() ?: 5).coerceIn(0, 60)
        val vibrationPattern = (args["vibrationPattern"] as? String).orEmpty().ifBlank { "rapidPulses" }
        val vibrationOnly = args["vibrationOnly"] as? Boolean ?: false
        val pauseMusicOnAlarm = args["pauseMusicOnAlarm"] as? Boolean ?: true
        val duringCallBehavior = (args["duringCallBehavior"] as? String).orEmpty().ifBlank { "vibrateOnly" }
        val snoozeMinutes = ((args["snoozeMinutes"] as? Number)?.toInt() ?: 10).coerceIn(5, 30)
        val snoozeActionLabel = (args["snoozeActionLabel"] as? String).orEmpty().ifBlank { "Posponer $snoozeMinutes min" }
        val nightQuietModeEnabled = args["nightQuietModeEnabled"] as? Boolean ?: false
        val nightQuietStartHour = ((args["nightQuietStartHour"] as? Number)?.toInt() ?: 23).coerceIn(0, 23)
        val nightQuietEndHour = ((args["nightQuietEndHour"] as? Number)?.toInt() ?: 7).coerceIn(0, 23)
        val ttsEnabled = args["ttsEnabled"] as? Boolean ?: false
        val ttsText = (args["ttsText"] as? String).orEmpty()
        val ttsLocale = (args["ttsLocale"] as? String).orEmpty().ifBlank { "es-AR" }
        val ttsSpeechRate = (args["ttsSpeechRate"] as? Number)?.toFloat() ?: 1.0f
        val ttsVoiceName = (args["ttsVoiceName"] as? String)?.trim()?.takeIf { it.isNotEmpty() }
        val ttsAudioDucking = args["ttsAudioDucking"] as? Boolean ?: true
        val ttsAudioChannel = (args["ttsAudioChannel"] as? String).orEmpty().ifBlank { "navigation" }
        val markLeftLabel = (args["markLeftLabel"] as? String).orEmpty().ifBlank { "Ya salí" }
        val openMapLabel = (args["openMapLabel"] as? String).orEmpty().ifBlank { "Abrir mapa" }
        val openBlinkayLabel = (args["openBlinkayLabel"] as? String).orEmpty().ifBlank { "Abrir Blinkay" }
        val secondaryTriggerAtMs = (args["secondaryTriggerAtMs"] as? Number)?.toLong() ?: 0L
        val secondaryTitle = (args["secondaryTitle"] as? String).orEmpty()
        val secondaryBody = (args["secondaryBody"] as? String).orEmpty()
        val secondaryTtsText = (args["secondaryTtsText"] as? String).orEmpty()

        val res = ParkingAlarmScheduler.scheduleAlarm(
            activity,
            ParkingAlarmScheduler.AlarmPayload(
                sessionId = sessionId,
                triggerAtMs = triggerAtMs,
                title = title,
                body = body,
                ongoingTitle = ongoingTitle,
                ongoingBody = ongoingBody,
                soundEnabled = soundEnabled,
                hapticEnabled = hapticEnabled,
                isMetered = isMetered,
                blinkayAddress = blinkayAddress,
                showOngoing = showOngoing,
                alarmTone = alarmTone,
                alarmToneUri = alarmToneUri,
                alarmVolume = alarmVolume,
                fadeInSeconds = fadeInSeconds,
                vibrationPattern = vibrationPattern,
                vibrationOnly = vibrationOnly,
                pauseMusicOnAlarm = pauseMusicOnAlarm,
                duringCallBehavior = duringCallBehavior,
                snoozeMinutes = snoozeMinutes,
                snoozeActionLabel = snoozeActionLabel,
                nightQuietModeEnabled = nightQuietModeEnabled,
                nightQuietStartHour = nightQuietStartHour,
                nightQuietEndHour = nightQuietEndHour,
                ttsEnabled = ttsEnabled,
                ttsText = ttsText,
                ttsLocale = ttsLocale,
                ttsSpeechRate = ttsSpeechRate,
                ttsVoiceName = ttsVoiceName,
                ttsAudioDucking = ttsAudioDucking,
                ttsAudioChannel = ttsAudioChannel,
                markLeftLabel = markLeftLabel,
                openMapLabel = openMapLabel,
                openBlinkayLabel = openBlinkayLabel,
                secondaryTriggerAtMs = secondaryTriggerAtMs,
                secondaryTitle = secondaryTitle,
                secondaryBody = secondaryBody,
                secondaryTtsText = secondaryTtsText,
            ),
        )
        result.success(
            mapOf(
                "scheduled" to res.scheduled,
                "exact" to res.exact,
                "notificationPermissionGranted" to res.notificationPermissionGranted,
            ),
        )
    }

    private fun handleTestParkingAlarm(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
        val ok = ParkingAlarmScheduler.triggerTestAlarm(
            context = activity,
            title = (args["title"] as? String).orEmpty().ifBlank { "Baquía Estacionar" },
            body = (args["body"] as? String).orEmpty().ifBlank { "Prueba de alarma" },
            soundEnabled = args["soundEnabled"] as? Boolean ?: true,
            hapticEnabled = args["hapticEnabled"] as? Boolean ?: true,
            alarmTone = (args["alarmTone"] as? String).orEmpty().ifBlank { "default" },
            alarmToneUri = (args["alarmToneUri"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
            alarmVolume = ((args["alarmVolume"] as? Number)?.toFloat() ?: 0.85f).coerceIn(0.1f, 1.0f),
            fadeInSeconds = ((args["fadeInSeconds"] as? Number)?.toInt() ?: 0).coerceIn(0, 60),
            vibrationPattern = (args["vibrationPattern"] as? String).orEmpty().ifBlank { "rapidPulses" },
            vibrationOnly = args["vibrationOnly"] as? Boolean ?: false,
            pauseMusicOnAlarm = args["pauseMusicOnAlarm"] as? Boolean ?: true,
            duringCallBehavior = (args["duringCallBehavior"] as? String).orEmpty().ifBlank { "vibrateOnly" },
            ttsEnabled = args["ttsEnabled"] as? Boolean ?: false,
            ttsText = (args["ttsText"] as? String).orEmpty(),
            ttsLocale = (args["ttsLocale"] as? String).orEmpty().ifBlank { "es-AR" },
            ttsSpeechRate = (args["ttsSpeechRate"] as? Number)?.toFloat() ?: 1.0f,
            ttsVoiceName = (args["ttsVoiceName"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
            ttsAudioDucking = args["ttsAudioDucking"] as? Boolean ?: true,
            ttsAudioChannel = (args["ttsAudioChannel"] as? String).orEmpty().ifBlank { "navigation" },
        )
        result.success(ok)
    }

    @Suppress("DEPRECATION")
    private fun handlePickSystemRingtone(call: MethodCall, result: MethodChannel.Result) {
        val currentUriStr = call.argument<String>("currentUri")?.trim()
        val pickerTitle = call.argument<String>("title")?.trim()?.ifBlank { "Elegir tono de alarma" }
            ?: "Elegir tono de alarma"
        pendingRingtoneResult?.success(null)
        pendingRingtoneResult = result
        runCatching {
            val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                putExtra(
                    RingtoneManager.EXTRA_RINGTONE_TYPE,
                    RingtoneManager.TYPE_ALARM or RingtoneManager.TYPE_NOTIFICATION,
                )
                putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, pickerTitle)
                if (!currentUriStr.isNullOrBlank()) {
                    putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, Uri.parse(currentUriStr))
                }
            }
            activity.startActivityForResult(intent, REQ_RINGTONE_PICKER)
        }.onFailure {
            pendingRingtoneResult = null
            result.success(null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickLocalAudioFile(result: MethodChannel.Result) {
        pendingAudioFileResult?.success(null)
        pendingAudioFileResult = result
        runCatching {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "audio/*"
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            }
            activity.startActivityForResult(intent, REQ_AUDIO_FILE_PICKER)
        }.onFailure {
            pendingAudioFileResult = null
            result.success(null)
        }
    }

    private fun handleListTtsVoices(result: MethodChannel.Result) {
        val appCtx = activity.applicationContext
        val finished = AtomicBoolean(false)
        val ttsRef = java.util.concurrent.atomic.AtomicReference<TextToSpeech?>(null)
        fun reply(voices: List<String>) {
            if (!finished.compareAndSet(false, true)) return
            runCatching { ttsRef.getAndSet(null)?.shutdown() }
            mainHandler.post { result.success(voices) }
        }
        mainHandler.postDelayed({ reply(emptyList()) }, 2_500L)
        val engine = TextToSpeech(appCtx) { status ->
            if (status != TextToSpeech.SUCCESS) {
                reply(emptyList())
                return@TextToSpeech
            }
            val names = runCatching {
                ttsRef.get()?.voices
                    ?.filter { !it.isNetworkConnectionRequired }
                    ?.sortedWith(compareBy({ it.locale?.language ?: "" }, { it.name }))
                    ?.map { it.name }
                    ?.take(40)
                    ?: emptyList()
            }.getOrDefault(emptyList())
            reply(names)
        }
        ttsRef.set(engine)
    }

    private fun queryDisplayName(uri: Uri): String {
        runCatching {
            activity.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = cursor.getString(idx)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "Audio"
    }

    private fun handleOpenExternalUrl(call: MethodCall, result: MethodChannel.Result) {
        val url = (call.argument<String>("url") ?: "").trim()
        val parsed = runCatching { Uri.parse(url) }.getOrNull()
        val scheme = parsed?.scheme?.lowercase()
        val allowedSchemes = setOf(
            "https",
            "http",
            "geo",
            "google.navigation",
            "waze",
            "osmand.navigation",
            "osmand.api",
            "om",
            "market",
            "tel",
        )
        if (parsed == null || scheme !in allowedSchemes) {
            result.success(false)
            return
        }
        val ok = runCatching {
            val intent = if (scheme == "tel") {
                val sanitized = (parsed.schemeSpecificPart ?: "").replace(Regex("[^0-9+#*]"), "")
                if (sanitized.isEmpty()) return@runCatching false
                Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", sanitized, null)).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            } else {
                Intent(Intent.ACTION_VIEW, parsed).apply {
                    if (scheme == "http" || scheme == "https") {
                        addCategory(Intent.CATEGORY_BROWSABLE)
                    }
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            }
            activity.startActivity(intent)
            true
        }.getOrDefault(false)
        result.success(ok)
    }

    private fun handleDialPhoneNumber(call: MethodCall, result: MethodChannel.Result) {
        val raw = (call.argument<String>("number") ?: "").trim()
        val sanitized = raw.replace(Regex("[^0-9+#*]"), "")
        if (sanitized.isEmpty()) {
            result.success(false)
            return
        }
        val ok = runCatching {
            val intent = Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", sanitized, null)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        }.getOrDefault(false)
        result.success(ok)
    }

    private fun handleOpenBlinkay(call: MethodCall, result: MethodChannel.Result) {
        val pkg = (call.argument<String>("packageName") ?: "com.integrapark.iparkmerel").trim()
        val webUrl = (call.argument<String>("webUrl") ?: "https://webapp.blinkay.app/").trim()
        val playStoreUrl = (call.argument<String>("playStoreUrl") ?: "").trim()

        val launchIntent = runCatching {
            activity.packageManager.getLaunchIntentForPackage(pkg)
        }.getOrNull()

        if (launchIntent != null) {
            val launched = runCatching {
                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                activity.startActivity(launchIntent)
                true
            }.getOrDefault(false)
            if (launched) {
                result.success("app")
                return
            }
        }

        val openedWeb = runCatching {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(webUrl)).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        }.getOrDefault(false)
        if (openedWeb) {
            result.success("web")
            return
        }

        if (playStoreUrl.isNotEmpty()) {
            val openedStore = runCatching {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(playStoreUrl)).apply {
                    addCategory(Intent.CATEGORY_BROWSABLE)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(intent)
                true
            }.getOrDefault(false)
            if (openedStore) {
                result.success("store")
                return
            }
        }
        result.success("failed")
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode == REQ_LOCATION_PERMISSION) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
            return true
        }
        if (requestCode == REQ_NOTIFICATION_PERMISSION) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            pendingNotificationPermissionResult?.success(granted)
            pendingNotificationPermissionResult = null
            return true
        }
        if (requestCode == REQ_BLUETOOTH_PERMISSION) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            pendingBluetoothPermissionResult?.success(granted)
            pendingBluetoothPermissionResult = null
            return true
        }
        return false
    }

    private fun requestEnableLocation(result: MethodChannel.Result) {
        if (isLocationEnabled()) {
            result.success(true)
            return
        }
        pendingEnableLocationResult?.success(false)
        pendingEnableLocationResult = result

        val locationRequest = LocationRequest.Builder(
            Priority.PRIORITY_HIGH_ACCURACY,
            STREAM_MIN_TIME_MS,
        ).build()
        val settingsRequest = LocationSettingsRequest.Builder()
            .addLocationRequest(locationRequest)
            .setAlwaysShow(true)
            .build()

        try {
            val client = LocationServices.getSettingsClient(activity)
            client.checkLocationSettings(settingsRequest)
                .addOnSuccessListener(activity) {
                    val enabled = isLocationEnabled()
                    pendingEnableLocationResult?.success(enabled)
                    pendingEnableLocationResult = null
                    if (enabled) ensureLocationStreamRunning()
                }
                .addOnFailureListener(activity) { ex ->
                    if (ex is ResolvableApiException) {
                        try {
                            ex.startResolutionForResult(activity, REQ_ENABLE_LOCATION)
                        } catch (_: IntentSender.SendIntentException) {
                            openLocationSettingsFallback()
                        } catch (_: Throwable) {
                            openLocationSettingsFallback()
                        }
                    } else {
                        openLocationSettingsFallback()
                    }
                }
        } catch (_: Throwable) {
            openLocationSettingsFallback()
        }
    }

    @Suppress("DEPRECATION")
    private fun openLocationSettingsFallback() {
        try {
            val intent = Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
            activity.startActivityForResult(intent, REQ_ENABLE_LOCATION)
        } catch (_: Throwable) {
            pendingEnableLocationResult?.success(isLocationEnabled())
            pendingEnableLocationResult = null
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent? = null): Boolean {
        when (requestCode) {
            REQ_ENABLE_LOCATION -> {
                val enabled = resultCode == Activity.RESULT_OK || isLocationEnabled()
                pendingEnableLocationResult?.success(enabled)
                pendingEnableLocationResult = null
                if (enabled) {
                    ensureLocationStreamRunning()
                }
                return true
            }
            REQ_RINGTONE_PICKER -> {
                val res = pendingRingtoneResult
                pendingRingtoneResult = null
                if (resultCode != Activity.RESULT_OK || data == null) {
                    res?.success(null)
                    return true
                }
                val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    data.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    data.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
                }
                if (uri == null) {
                    res?.success(null)
                    return true
                }
                val title = runCatching {
                    RingtoneManager.getRingtone(activity, uri)?.getTitle(activity)
                }.getOrNull()?.takeIf { it.isNotBlank() } ?: "Tono del sistema"
                res?.success(mapOf("uri" to uri.toString(), "title" to title))
                return true
            }
            REQ_AUDIO_FILE_PICKER -> {
                val res = pendingAudioFileResult
                pendingAudioFileResult = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    res?.success(null)
                    return true
                }
                runCatching {
                    activity.contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION,
                    )
                }
                val title = queryDisplayName(uri)
                res?.success(mapOf("uri" to uri.toString(), "title" to title))
                return true
            }
            else -> return false
        }
    }

    private fun isLocationEnabled(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            locationManager.isLocationEnabled
        } else {
            runCatching {
                locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                    locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
            }.getOrDefault(false)
        }
    }

    private fun preferredProviders(): List<String> {
        val out = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (runCatching { locationManager.isProviderEnabled(LocationManager.FUSED_PROVIDER) }.getOrDefault(false)) {
                out.add(LocationManager.FUSED_PROVIDER)
            }
        }
        if (runCatching { locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER) }.getOrDefault(false)) {
            out.add(LocationManager.GPS_PROVIDER)
        }
        if (runCatching { locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER) }.getOrDefault(false)) {
            out.add(LocationManager.NETWORK_PROVIDER)
        }
        return out
    }

    @SuppressLint("MissingPermission")
    private fun bestLastKnownLocation(): Location? {
        if (!hasLocationPermission()) return null
        val providers = runCatching { locationManager.getProviders(true) }.getOrDefault(emptyList())
        var best: Location? = null
        for (p in providers) {
            val loc = runCatching { locationManager.getLastKnownLocation(p) }.getOrNull() ?: continue
            if (best == null || loc.time > best.time) {
                best = loc
            }
        }
        return best
    }

    @SuppressLint("MissingPermission")
    private fun fetchCurrentLocation(result: MethodChannel.Result, retryAttempt: Int = 0) {
        if (!hasLocationPermission()) {
            result.error("PERMISSION_DENIED", "Permiso de ubicación no otorgado", null)
            return
        }
        if (!isLocationEnabled()) {
            result.error("LOCATION_DISABLED", "GPS/ubicación desactivados en el dispositivo", null)
            return
        }

        val last = bestLastKnownLocation()
        val now = System.currentTimeMillis()
        if (last != null && now - last.time <= FRESH_FIX_MAX_AGE_MS && last.accuracy <= 65f) {
            result.success(locationToMap(last))
            return
        }

        val providers = preferredProviders()
        if (providers.isEmpty()) {
            if (retryAttempt < 2) {
                mainHandler.postDelayed({ fetchCurrentLocation(result, retryAttempt + 1) }, 300L)
                return
            }
            result.success(last?.let { locationToMap(it) })
            return
        }

        var completed = false
        fun finish(loc: Location?) {
            if (completed) return
            completed = true
            activeSingleFixSignal?.cancel()
            activeSingleFixSignal = null
            activeSingleFixListener?.let { runCatching { locationManager.removeUpdates(it) } }
            activeSingleFixListener = null
            val chosen = loc ?: last
            result.success(chosen?.let { locationToMap(it) })
        }

        val timeoutRunnable = Runnable { finish(null) }
        mainHandler.postDelayed(timeoutRunnable, SINGLE_FIX_TIMEOUT_MS)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val signal = CancellationSignal()
            activeSingleFixSignal = signal
            val provider = providers.first()
            try {
                locationManager.getCurrentLocation(
                    provider,
                    signal,
                    activity.mainExecutor,
                ) { location ->
                    mainHandler.removeCallbacks(timeoutRunnable)
                    finish(location)
                }
            } catch (_: Throwable) {
                mainHandler.removeCallbacks(timeoutRunnable)
                finish(null)
            }
        } else {
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) {
                    mainHandler.removeCallbacks(timeoutRunnable)
                    finish(location)
                }

                @Deprecated("Required on Android API 24-28")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

                override fun onProviderEnabled(provider: String) {}

                override fun onProviderDisabled(provider: String) {}
            }
            activeSingleFixListener = listener
            for (provider in providers) {
                runCatching {
                    locationManager.requestLocationUpdates(
                        provider,
                        0L,
                        0f,
                        listener,
                        Looper.getMainLooper(),
                    )
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        locationEventSink = events
        ensureLocationStreamRunning()
    }

    @SuppressLint("MissingPermission")
    private fun ensureLocationStreamRunning() {
        val events = locationEventSink ?: return
        if (streamListener != null || !hasLocationPermission() || !isLocationEnabled()) return

        bestLastKnownLocation()?.let { last ->
            events.success(locationToMap(last))
        }

        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                locationEventSink?.success(locationToMap(location))
            }

            @Deprecated("Required on Android API 24-28")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

            override fun onProviderEnabled(provider: String) {}

            override fun onProviderDisabled(provider: String) {}
        }
        streamListener = listener
        for (provider in preferredProviders()) {
            runCatching {
                locationManager.requestLocationUpdates(
                    provider,
                    STREAM_MIN_TIME_MS,
                    STREAM_MIN_DISTANCE_M,
                    listener,
                    Looper.getMainLooper(),
                )
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        stopLocationStream()
    }

    private fun stopLocationStream() {
        streamListener?.let { runCatching { locationManager.removeUpdates(it) } }
        streamListener = null
        locationEventSink = null
    }

    fun dispose() {
        stopLocationStream()
        activeSingleFixSignal?.cancel()
        activeSingleFixSignal = null
        activeSingleFixListener?.let { runCatching { locationManager.removeUpdates(it) } }
        activeSingleFixListener = null
        pendingPermissionResult = null
        pendingEnableLocationResult = null
        pendingNotificationPermissionResult = null
        pendingBluetoothPermissionResult = null
        pendingRingtoneResult = null
        pendingAudioFileResult = null
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    private fun locationToMap(loc: Location): Map<String, Any> {
        return mapOf(
            "lat" to loc.latitude,
            "lng" to loc.longitude,
            "accuracyMeters" to loc.accuracy.toDouble(),
            "timestampMs" to loc.time,
            "provider" to (loc.provider ?: "unknown"),
        )
    }
}
