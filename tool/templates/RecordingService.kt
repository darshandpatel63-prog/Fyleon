package com.fyleon.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder

// Session 30 (Music phase M5b): foreground service for the voice recorder.
// It records NOTHING itself: the Dart recorder (the `record` plugin) records; this service only keeps the app alive and allowed to use
// the microphone while the screen is off or Fyleon is in the background, and shows the ongoing notification
// ("Recording", chronometer, Pause / Resume, Stop). The notification is always visible: Fyleon never records without it.
class RecordingService : Service() {
    companion object {
        const val CHANNEL_ID = "fyleon_recording"
        const val NOTIFICATION_ID = 7031
        const val ACTION_START = "com.fyleon.app.REC_START"
        const val ACTION_STOP_SERVICE = "com.fyleon.app.REC_STOP_SERVICE"
        const val ACTION_CTL_PAUSE = "com.fyleon.app.REC_CTL_PAUSE"
        const val ACTION_CTL_RESUME = "com.fyleon.app.REC_CTL_RESUME"
        const val ACTION_CTL_STOP = "com.fyleon.app.REC_CTL_STOP"

        /** Set by MainActivity: forwards a notification button ("pause", "resume", "stop") to Dart. */
        @Volatile
        var control: ((String) -> Unit)? = null

        @Volatile
        var instance: RecordingService? = null
    }

    private var startedAt = 0L
    private var elapsedAtPause = 0L
    private var paused = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                startedAt = System.currentTimeMillis()
                elapsedAtPause = 0L
                paused = false
                ensureChannel()
                try {
                    val n = buildNotification()
                    if (Build.VERSION.SDK_INT >= 30) {
                        startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
                    } else {
                        startForeground(NOTIFICATION_ID, n)
                    }
                } catch (e: Throwable) {
                    stopSelf()
                }
            }
            ACTION_CTL_PAUSE -> control?.invoke("pause")
            ACTION_CTL_RESUME -> control?.invoke("resume")
            ACTION_CTL_STOP -> control?.invoke("stop")
            ACTION_STOP_SERVICE -> shutDown()
        }
        return START_NOT_STICKY
    }

    /** Called from MainActivity when the recorder in Dart paused or resumed. */
    fun setPaused(p: Boolean) {
        if (p == paused) return
        if (p) {
            elapsedAtPause = System.currentTimeMillis() - startedAt
        } else {
            startedAt = System.currentTimeMillis() - elapsedAtPause
        }
        paused = p
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, buildNotification())
        } catch (e: Throwable) {
        }
    }

    fun shutDown() {
        try {
            stopForeground(Service.STOP_FOREGROUND_REMOVE)
        } catch (e: Throwable) {
        }
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // the app was swiped away: the Dart recorder is gone, so the notification must not stay
        shutDown()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(CHANNEL_ID, "Voice recording", NotificationManager.IMPORTANCE_LOW)
                ch.description = "Shown while Fyleon is recording your voice"
                ch.setShowBadge(false)
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(): Notification {
        val open = Intent(this, MainActivity::class.java)
        open.action = FYLEON_ACTION_RECORDER
        open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val openPi = PendingIntent.getActivity(this, 7032, open, flags)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_stat_recording)
        b.setContentTitle(if (paused) "Recording paused" else "Recording")
        b.setContentText("Fyleon voice recorder")
        b.setContentIntent(openPi)
        b.setOngoing(true)
        b.setOnlyAlertOnce(true)
        b.setCategory(Notification.CATEGORY_SERVICE)
        if (!paused) {
            b.setUsesChronometer(true)
            b.setWhen(startedAt)
            b.setShowWhen(true)
        } else {
            b.setShowWhen(false)
        }
        if (paused) {
            b.addAction(action("Resume", ACTION_CTL_RESUME, 7034))
        } else {
            b.addAction(action("Pause", ACTION_CTL_PAUSE, 7033))
        }
        b.addAction(action("Stop", ACTION_CTL_STOP, 7035))
        if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        return b.build()
    }

    private fun action(title: String, act: String, code: Int): Notification.Action {
        val i = Intent(this, RecordingService::class.java)
        i.action = act
        val pi = PendingIntent.getService(this, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return Notification.Action.Builder(Icon.createWithResource(this, R.drawable.ic_stat_recording), title, pi).build()
    }
}
