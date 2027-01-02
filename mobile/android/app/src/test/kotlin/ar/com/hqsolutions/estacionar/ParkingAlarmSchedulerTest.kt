package ar.com.hqsolutions.estacionar

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * JVM unit tests verifying native Android feedback resolution for all 3
 * Baquía Estacionar alarm modes (Suave / Medio / Intenso), custom overrides,
 * vibration-only mode, non-clashing custom tone channels, and TTS settings.
 */
class ParkingAlarmSchedulerTest {

    @Test
    fun softProfileDefault_playsGentleChimeAndGentleVibrationWithoutTts() {
        val planBeforeTone = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "chime",
            vibrationPattern = "gentle",
            vibrationOnly = false,
            ttsEnabled = false,
            ttsText = "Vence tu estacionamiento",
            customTonePlayed = false,
        )
        assertTrue(planBeforeTone.effectiveSound)
        assertTrue(planBeforeTone.effectiveVibration)
        assertTrue(planBeforeTone.shouldPlayCustomTone)
        assertFalse(planBeforeTone.useAlarmStream)
        assertFalse(planBeforeTone.shouldSpeakTts)
        assertArrayEquals(longArrayOf(0L, 180L, 140L, 180L), planBeforeTone.vibrationTimings)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_SOUND_VIB, planBeforeTone.notificationChannelId)

        // Once custom chime tone plays successfully, notification channel mutes default ringtone to prevent audio clash
        val planAfterTone = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "chime",
            vibrationPattern = "gentle",
            vibrationOnly = false,
            ttsEnabled = false,
            ttsText = "Vence tu estacionamiento",
            customTonePlayed = true,
        )
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_VIB_ONLY, planAfterTone.notificationChannelId)
    }

    @Test
    fun mediumProfileDefault_usesDefaultChannelSoundAndRapidPulseVibration() {
        val plan = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "default",
            vibrationPattern = "rapidPulses",
            vibrationOnly = false,
            ttsEnabled = false,
            ttsText = "Vence tu estacionamiento",
            customTonePlayed = false,
        )
        assertTrue(plan.effectiveSound)
        assertTrue(plan.effectiveVibration)
        assertFalse(plan.shouldPlayCustomTone)
        assertFalse(plan.useAlarmStream)
        assertFalse(plan.shouldSpeakTts)
        assertArrayEquals(longArrayOf(0L, 160L, 110L, 160L, 110L, 220L), plan.vibrationTimings)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_SOUND_VIB, plan.notificationChannelId)
    }

    @Test
    fun intenseProfileDefault_usesUrgentAlarmStreamIntenseVibrationAndTts() {
        val plan = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "urgent",
            vibrationPattern = "intense",
            vibrationOnly = false,
            ttsEnabled = true,
            ttsText = "En 15 minutos pasa a PROHIBIDO",
            ttsSpeechRate = 1.25f,
            ttsAudioDucking = true,
            ttsAudioChannel = "alarm",
            customTonePlayed = true,
        )
        assertTrue(plan.effectiveSound)
        assertTrue(plan.effectiveVibration)
        assertTrue(plan.shouldPlayCustomTone)
        assertTrue(plan.useAlarmStream)
        assertTrue(plan.shouldSpeakTts)
        assertEquals(1.25f, plan.clampedSpeechRate, 0.001f)
        assertEquals("alarm", plan.audioChannel)
        assertTrue(plan.audioDucking)
        assertArrayEquals(longArrayOf(0L, 420L, 150L, 420L, 150L, 520L), plan.vibrationTimings)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_VIB_ONLY, plan.notificationChannelId)
    }

    @Test
    fun vibrationOnlyMode_suppressesSoundAndTtsWhilePreservingVibration() {
        val plan = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "urgent",
            vibrationPattern = "gentle",
            vibrationOnly = true,
            ttsEnabled = true,
            ttsText = "No debe hablar en silencio",
        )
        assertFalse(plan.effectiveSound)
        assertFalse(plan.shouldPlayCustomTone)
        assertFalse(plan.shouldSpeakTts)
        assertTrue(plan.effectiveVibration)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_VIB_ONLY, plan.notificationChannelId)
    }

    @Test
    fun soundOnlyWithoutVibration_selectsSoundOnlyOrSilentAfterCustomTone() {
        val defaultSoundOnly = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = false,
            alarmTone = "default",
            vibrationPattern = "off",
            vibrationOnly = false,
            ttsEnabled = false,
            ttsText = "",
        )
        assertTrue(defaultSoundOnly.effectiveSound)
        assertFalse(defaultSoundOnly.effectiveVibration)
        assertNull(defaultSoundOnly.vibrationTimings)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_SOUND_ONLY, defaultSoundOnly.notificationChannelId)

        val customBellSoundOnly = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "bell",
            vibrationPattern = "off",
            vibrationOnly = false,
            ttsEnabled = true,
            ttsText = "Tu estadía vence pronto",
            ttsSpeechRate = 2.5f, // out-of-range -> clamped to 1.4
            ttsAudioChannel = "unknown", // fallback -> navigation
            customTonePlayed = true,
        )
        assertTrue(customBellSoundOnly.shouldPlayCustomTone)
        assertFalse(customBellSoundOnly.effectiveVibration)
        assertTrue(customBellSoundOnly.shouldSpeakTts)
        assertEquals(1.4f, customBellSoundOnly.clampedSpeechRate, 0.001f)
        assertEquals("navigation", customBellSoundOnly.audioChannel)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_SILENT, customBellSoundOnly.notificationChannelId)
    }

    @Test
    fun customToneUri_enablesMediaPlayerWithClampedVolumeFadeInAndContinuousVibration() {
        val plan = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "default",
            vibrationPattern = "continuous",
            vibrationOnly = false,
            ttsEnabled = false,
            ttsText = "",
            customTonePlayed = true,
            alarmToneUri = "content://media/internal/audio/media/42",
            alarmVolume = 0.70f,
            fadeInSeconds = 20,
            pauseMusicOnAlarm = false,
        )
        assertTrue(plan.effectiveSound)
        assertTrue(plan.useMediaPlayer)
        assertTrue(plan.shouldPlayCustomTone)
        assertTrue(plan.useAlarmStream)
        assertFalse(plan.pauseMusic)
        assertEquals(0.70f, plan.effectiveVolume, 0.001f)
        assertEquals(20, plan.clampedFadeInSeconds)
        assertArrayEquals(longArrayOf(0L, 1200L, 180L, 1200L), plan.vibrationTimings)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_VIB_ONLY, plan.notificationChannelId)
    }

    @Test
    fun duringCallBehavior_handlesVibrateOnlySoftInEarAndNormal() {
        val vibrateOnlyCall = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = false,
            alarmTone = "urgent",
            vibrationPattern = "off",
            vibrationOnly = false,
            ttsEnabled = true,
            ttsText = "Vence estacionamiento",
            alarmVolume = 1.0f,
            duringCallBehavior = "vibrateOnly",
            inPhoneCall = true,
        )
        assertFalse(vibrateOnlyCall.effectiveSound)
        assertFalse(vibrateOnlyCall.shouldSpeakTts)
        assertTrue(vibrateOnlyCall.suppressedByCall)
        assertTrue(vibrateOnlyCall.effectiveVibration)
        assertEquals(0f, vibrateOnlyCall.effectiveVolume, 0.001f)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_VIB_ONLY, vibrateOnlyCall.notificationChannelId)

        val softInEarCall = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "bell",
            vibrationPattern = "gentle",
            vibrationOnly = false,
            ttsEnabled = true,
            ttsText = "Vence estacionamiento",
            alarmVolume = 0.90f,
            duringCallBehavior = "softInEar",
            inPhoneCall = true,
        )
        assertTrue(softInEarCall.effectiveSound)
        assertTrue(softInEarCall.useVoiceCallUsage)
        assertFalse(softInEarCall.useAlarmStream)
        assertEquals(0.35f, softInEarCall.effectiveVolume, 0.001f)
        assertTrue(softInEarCall.shouldSpeakTts)

        val normalCall = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "urgent",
            vibrationPattern = "intense",
            vibrationOnly = false,
            ttsEnabled = true,
            ttsText = "Vence estacionamiento",
            alarmVolume = 0.95f,
            duringCallBehavior = "normal",
            inPhoneCall = true,
        )
        assertTrue(normalCall.effectiveSound)
        assertFalse(normalCall.useVoiceCallUsage)
        assertTrue(normalCall.useAlarmStream)
        assertEquals(0.95f, normalCall.effectiveVolume, 0.001f)
    }

    @Test
    fun nightQuietHours_handlesOvernightWrapAroundAndSuppressesAudio() {
        assertTrue(ParkingAlarmScheduler.isHourInQuietWindow(hour = 23, startHour = 23, endHour = 7))
        assertTrue(ParkingAlarmScheduler.isHourInQuietWindow(hour = 2, startHour = 23, endHour = 7))
        assertFalse(ParkingAlarmScheduler.isHourInQuietWindow(hour = 7, startHour = 23, endHour = 7))
        assertFalse(ParkingAlarmScheduler.isHourInQuietWindow(hour = 14, startHour = 23, endHour = 7))
        assertTrue(ParkingAlarmScheduler.isHourInQuietWindow(hour = 3, startHour = 1, endHour = 6))
        assertFalse(ParkingAlarmScheduler.isHourInQuietWindow(hour = 10, startHour = 10, endHour = 10))

        val quietPlan = ParkingAlarmScheduler.resolveAlarmFeedbackPlan(
            soundEnabled = true,
            hapticEnabled = true,
            alarmTone = "urgent",
            alarmToneUri = "content://media/internal/audio/media/7",
            vibrationPattern = "gentle",
            vibrationOnly = false,
            ttsEnabled = true,
            ttsText = "Aviso nocturno",
            nightQuietActive = true,
        )
        assertFalse(quietPlan.effectiveSound)
        assertFalse(quietPlan.useMediaPlayer)
        assertFalse(quietPlan.shouldSpeakTts)
        assertTrue(quietPlan.suppressedByQuietHours)
        assertTrue(quietPlan.effectiveVibration)
        assertEquals(ParkingAlarmScheduler.CHANNEL_ALERT_VIB_ONLY, quietPlan.notificationChannelId)
    }
}
