package com.fyleon.app

import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Virtualizer
import android.os.Build

// Session 35 (Music phases M3 + M7): two extra effects on the music player's audio session:
//  - Virtualizer = "Fyleon spatial sound" (the phone's own virtual surround; works best with headphones, not every phone supports it)
//  - DynamicsProcessing limiter = protects against distortion when the volume boost is used (Android 9+)
// Both are optional: if the phone refuses an effect, the music simply plays without it.
object AudioFx {
    private var virtualizer: Virtualizer? = null
    private var limiterFx: DynamicsProcessing? = null
    private var session = -1

    /** Returns {"spatial": Boolean, "limiter": Boolean}: whether each effect is really working now. */
    fun apply(sessionId: Int, spatialPercent: Int, wantLimiter: Boolean): Map<String, Any> {
        if (sessionId <= 0) return mapOf("spatial" to false, "limiter" to false)
        if (sessionId != session) {
            release()
            session = sessionId
        }
        var spatialOk = false
        var limiterOk = false
        try {
            if (spatialPercent > 0) {
                if (virtualizer == null) virtualizer = Virtualizer(0, sessionId)
                val v = virtualizer!!
                if (v.strengthSupported) {
                    v.setStrength((spatialPercent.coerceIn(0, 100) * 10).toShort())
                    v.setEnabled(true)
                    spatialOk = true
                } else {
                    v.setEnabled(false)
                }
            } else {
                virtualizer?.setEnabled(false)
            }
        } catch (e: Throwable) {
            try {
                virtualizer?.release()
            } catch (x: Throwable) {
            }
            virtualizer = null
        }
        try {
            if (wantLimiter && Build.VERSION.SDK_INT >= 28) {
                if (limiterFx == null) limiterFx = createLimiter(sessionId)
                limiterFx?.setEnabled(true)
                limiterOk = limiterFx != null
            } else {
                limiterFx?.setEnabled(false)
            }
        } catch (e: Throwable) {
            try {
                limiterFx?.release()
            } catch (x: Throwable) {
            }
            limiterFx = null
        }
        return mapOf("spatial" to spatialOk, "limiter" to limiterOk)
    }

    private fun createLimiter(sessionId: Int): DynamicsProcessing {
        val config = DynamicsProcessing.Config.Builder(DynamicsProcessing.VARIANT_FAVOR_TIME_RESOLUTION, 2, false, 0, false, 0, false, 0, true).build()
        // inUse, enabled, linkGroup, attack ms, release ms, ratio, threshold dB, post gain dB
        val limiter = DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -2f, 0f)
        config.setLimiterAllChannelsTo(limiter)
        return DynamicsProcessing(0, sessionId, config)
    }

    fun release() {
        try {
            virtualizer?.release()
        } catch (e: Throwable) {
        }
        try {
            limiterFx?.release()
        } catch (e: Throwable) {
        }
        virtualizer = null
        limiterFx = null
        session = -1
    }
}
