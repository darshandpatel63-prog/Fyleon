package com.fyleon.app

import android.app.Activity
import android.app.AppOpsManager
import android.app.usage.StorageStatsManager
import android.app.usage.UsageStatsManager
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.app.PictureInPictureParams
import android.app.PendingIntent
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.IntentFilter
import android.graphics.drawable.Icon
import android.media.MediaScannerConnection
import android.os.Environment
import android.os.PowerManager
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.media.AudioManager
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Process
import android.os.StatFs
import android.os.storage.StorageManager
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Rational
import android.util.Size
import android.view.WindowManager
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

// Session 20: the home-screen widget / app shortcut start Fyleon with this action = open the GPS Camera directly.
const val FYLEON_ACTION_GPS_CAMERA = "com.fyleon.app.OPEN_GPS_CAMERA"

// Session 25: the four new home-screen widgets (Videos, Gallery, Music, Voice Recorder) start Fyleon with one of these actions.
const val FYLEON_ACTION_VIDEO = "com.fyleon.app.OPEN_VIDEO"
const val FYLEON_ACTION_GALLERY = "com.fyleon.app.OPEN_GALLERY"
const val FYLEON_ACTION_MUSIC = "com.fyleon.app.OPEN_MUSIC"
const val FYLEON_ACTION_RECORDER = "com.fyleon.app.OPEN_RECORDER"

/** Widget / shortcut action -> route name that Dart understands (takeRoute). null = not a route action. */
fun fyleonRouteForAction(action: String?): String? = when (action) {
    FYLEON_ACTION_GPS_CAMERA -> "gps_camera"
    FYLEON_ACTION_VIDEO -> "video"
    FYLEON_ACTION_GALLERY -> "gallery"
    FYLEON_ACTION_MUSIC -> "music"
    FYLEON_ACTION_RECORDER -> "recorder"
    else -> null
}

// Copied over the generated MainActivity by tool/patch_android.py.
// - receives files from "Open with", "Share" and "Send to" (VIEW / SEND / SEND_MULTIPLE)
// - free storage, share / open-with, APK install
// - installed apps list, app sizes + cache sizes (needs "Usage access"), app info / uninstall
// - "clear all apps' cache" system dialog, hotspot / Wi-Fi settings, multicast lock (Dash)
// AudioServiceActivity = FlutterActivity + the engine needed for background audio (just_audio_background).
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private val ready = ArrayList<String>()
    private val pool = Executors.newFixedThreadPool(2)
    // Thumbnails: ONE at a time and at low priority, so the video decoder is never fought over.
    private val thumbPool = Executors.newSingleThreadExecutor { r ->
        Thread {
            Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
            r.run()
        }
    }
    private val infoPool = Executors.newFixedThreadPool(2)
    @Volatile private var frameThread: Thread? = null
    private var clearCacheResult: MethodChannel.Result? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    // screen the launcher asked for ('gps_camera', 'video', 'gallery', 'music', 'recorder'); Dart takes it with takeRoute
    private var pendingRoute: String? = null

    private val reqClearCache = 4711

    // ---- picture in picture: auto on Home (like MX Player) + play / previous / next buttons in the small window
    private val pipActionName = "com.fyleon.app.PIP_CONTROL"
    private var pipAuto = false
    private var pipPlaying = false
    private var pipW = 16
    private var pipH = 9
    private var pipHasPrev = false
    private var pipHasNext = false
    private var pipReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fyleon/native")
        channel = ch
        // Session 30: notification buttons of the voice-recording service (Pause / Resume / Stop) go to Dart
        RecordingService.control = { cmd -> runOnUiThread { channel?.invokeMethod("recControl", cmd) } }
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                // ---- Session 30: voice-recorder foreground service ----
                "recServiceStart" -> {
                    try {
                        val i = Intent(this, RecordingService::class.java)
                        i.action = RecordingService.ACTION_START
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                "recServiceState" -> {
                    RecordingService.instance?.setPaused(call.argument<Boolean>("paused") == true)
                    result.success(RecordingService.instance != null)
                }
                "recServiceStop" -> {
                    val svc = RecordingService.instance
                    if (svc != null) {
                        svc.shutDown()
                    } else {
                        try {
                            val i = Intent(this, RecordingService::class.java)
                            i.action = RecordingService.ACTION_STOP_SERVICE
                            startService(i)
                        } catch (e: Throwable) {
                        }
                    }
                    result.success(true)
                }
                "takeFiles" -> {
                    synchronized(ready) {
                        val copy = ArrayList(ready)
                        ready.clear()
                        result.success(copy)
                    }
                }
                "storageInfo" -> {
                    try {
                        val path = call.argument<String>("path")
                        val st = StatFs(path)
                        result.success(mapOf("total" to st.totalBytes, "free" to st.availableBytes))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "installApk" -> installApk(call.argument<String>("path"), result)
                "openPlayProtect" -> openPlayProtect(result)
                "shareFiles" -> shareFiles(call.argument<List<String>>("paths") ?: emptyList(), result)
                "openWith" -> openWith(call.argument<String>("path"), result)
                "deviceName" -> result.success(deviceName())
                // ---- Session 20: GPS Camera, widget, permissions, links ----
                "takeRoute" -> {
                    val r = pendingRoute
                    pendingRoute = null
                    result.success(r)
                }
                "openUrl" -> {
                    try {
                        val url = call.argument<String>("url") ?: ""
                        if (url.startsWith("https://") || url.startsWith("http://")) {
                            val i = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "saveImageToGallery" -> {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name") ?: "Fyleon_GPS.jpg"
                    val album = call.argument<String>("album") ?: "Fyleon GPS Camera"
                    val takenMs = call.argument<Number>("takenMs")?.toLong() ?: System.currentTimeMillis()
                    val exif = call.argument<Map<String, Any?>>("exif")
                    pool.execute {
                        val out = try {
                            if (path == null) null else saveImageToGallery(File(path), name, album, takenMs, exif)
                        } catch (e: Throwable) {
                            null
                        }
                        runOnUiThread { result.success(out) }
                    }
                }
                "revokePermission" -> {
                    // Android 13+: the permission is switched off when the app process ends
                    try {
                        val perm = call.argument<String>("permission")
                        if (perm != null && Build.VERSION.SDK_INT >= 33) {
                            revokeSelfPermissionOnKill(perm)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                "pinGpsWidget" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= 26) {
                            val mgr = getSystemService(android.appwidget.AppWidgetManager::class.java)
                            if (mgr != null && mgr.isRequestPinAppWidgetSupported) {
                                result.success(mgr.requestPinAppWidget(android.content.ComponentName(this, GpsCameraWidget::class.java), null, null))
                            } else {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                // Session 25: ask the launcher to pin one of the new widgets (video, gallery, music, recorder)
                "pinWidget" -> {
                    try {
                        val cls: Class<*>? = when (call.argument<String>("name")) {
                            "video" -> VideoWidget::class.java
                            "gallery" -> GalleryWidget::class.java
                            "music" -> MusicWidget::class.java
                            "recorder" -> RecorderWidget::class.java
                            "gps_camera" -> GpsCameraWidget::class.java
                            else -> null
                        }
                        if (cls != null && Build.VERSION.SDK_INT >= 26) {
                            val mgr = getSystemService(android.appwidget.AppWidgetManager::class.java)
                            if (mgr != null && mgr.isRequestPinAppWidgetSupported) {
                                result.success(mgr.requestPinAppWidget(android.content.ComponentName(this, cls), null, null))
                            } else {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                // ---- apps ----
                "listApps" -> listApps(call.argument<Boolean>("includeSystem") ?: true, result)
                "appIcon" -> appIcon(call.argument<String>("pkg"), call.argument<Int>("size") ?: 96, result)
                "appStats" -> appStats(call.argument<List<String>>("pkgs"), result)
                "hasUsageAccess" -> result.success(hasUsageAccess())
                "openUsageAccess" -> {
                    try {
                        val i = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "openAppInfo" -> {
                    try {
                        val pkg = call.argument<String>("pkg")
                        val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$pkg"))
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "uninstallApp" -> {
                    try {
                        val pkg = call.argument<String>("pkg")
                        val i = Intent(Intent.ACTION_DELETE, Uri.parse("package:$pkg"))
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "launchApp" -> {
                    try {
                        val pkg = call.argument<String>("pkg") ?: ""
                        val i = packageManager.getLaunchIntentForPackage(pkg)
                        if (i == null) {
                            result.success(false)
                        } else {
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "extractApk" -> extractApk(call.argument<String>("pkg"), result)
                "clearAllCache" -> clearAllCache(result)
                // ---- Dash (file sharing) helpers ----
                "openHotspotSettings" -> openHotspotSettings(result)
                "openWifiSettings" -> {
                    try {
                        val i = Intent(Settings.ACTION_WIFI_SETTINGS)
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // ---- picture in picture ----
                "enterPip" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= 26) {
                            val w = (call.argument<Int>("w") ?: 16).coerceAtLeast(1)
                            val h = (call.argument<Int>("h") ?: 9).coerceAtLeast(1)
                            pipW = w
                            pipH = h
                            val ok = enterPictureInPictureMode(buildPipParams())
                            result.success(ok)
                        } else {
                            result.success(false)
                        }
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "setPip" -> {
                    pipAuto = call.argument<Boolean>("auto") == true
                    pipPlaying = call.argument<Boolean>("playing") == true
                    pipW = (call.argument<Int>("w") ?: 16).coerceAtLeast(1)
                    pipH = (call.argument<Int>("h") ?: 9).coerceAtLeast(1)
                    pipHasPrev = call.argument<Boolean>("prev") == true
                    pipHasNext = call.argument<Boolean>("next") == true
                    var ok = false
                    if (Build.VERSION.SDK_INT >= 26 && hasPipFeature()) {
                        try {
                            setPictureInPictureParams(buildPipParams())
                            ok = true
                        } catch (e: Exception) {
                        }
                    }
                    result.success(ok)
                }
                // ---- public copies (files must survive when Fyleon is uninstalled) ----
                "saveToDownloads" -> {
                    val path = call.argument<String>("path")
                    val sub = call.argument<String>("sub") ?: "Fyleon"
                    pool.execute {
                        val out = try {
                            if (path == null) null else publishToDownloads(File(path), sub)
                        } catch (e: Exception) {
                            null
                        }
                        runOnUiThread { result.success(out) }
                    }
                }
                "scanFiles" -> {
                    try {
                        val list = call.argument<List<String>>("paths") ?: emptyList()
                        if (list.isNotEmpty()) MediaScannerConnection.scanFile(this, list.toTypedArray(), null, null)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "videoFrame" -> {
                    val path = call.argument<String>("path")
                    val ms = call.argument<Number>("ms")?.toLong() ?: 0L
                    infoPool.execute {
                        val out = try {
                            if (path == null) null else saveVideoFrame(path, ms)
                        } catch (e: Throwable) {
                            null
                        }
                        runOnUiThread { result.success(out) }
                    }
                }
                "battery" -> {
                    try {
                        val bm = getSystemService(Context.BATTERY_SERVICE) as android.os.BatteryManager
                        val level = bm.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY)
                        val charging = if (Build.VERSION.SDK_INT >= 23) bm.isCharging else false
                        result.success(mapOf("level" to level, "charging" to charging))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "isWifi" -> {
                    // Format Packs "Wi-Fi only": true on Wi-Fi / Ethernet (unmetered), false on mobile data
                    try {
                        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                        var wifi = false
                        if (Build.VERSION.SDK_INT >= 23) {
                            val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                            wifi = caps != null && (caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) ||
                                caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET))
                        }
                        result.success(wifi)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "isPowerSave" -> {
                    try {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isPowerSaveMode)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // ---- video player ----
                "videoInfo" -> videoInfo(call.argument<String>("path"), result)
                // Session 26: facts for the capability contract (RAM, low-RAM flag, Android version, cores)
                "deviceInfo" -> {
                    try {
                        val am = getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                        val mi = android.app.ActivityManager.MemoryInfo()
                        am.getMemoryInfo(mi)
                        result.success(
                            hashMapOf<String, Any>(
                                "ramMb" to (mi.totalMem / (1024L * 1024L)).toInt(),
                                "lowRam" to am.isLowRamDevice,
                                "sdk" to Build.VERSION.SDK_INT,
                                "cores" to Runtime.getRuntime().availableProcessors(),
                            ),
                        )
                    } catch (e: Throwable) {
                        result.success(null)
                    }
                }
                // ---- Session 25: music ----
                // ---- Session 28: audio editor ----
                "audioPeaks" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.success(null)
                    } else {
                        AudioEditor.peaks(
                            path,
                            call.argument<Int>("buckets") ?: 240,
                            { pct -> runOnUiThread { channel?.invokeMethod("peaksProgress", pct) } },
                            { m -> runOnUiThread { result.success(m) } },
                        )
                    }
                }
                "audioExport" -> {
                    val input = call.argument<String>("input")
                    val output = call.argument<String>("output")
                    if (input == null || output == null) {
                        result.success(hashMapOf<String, Any?>("ok" to false, "error" to "missing path"))
                    } else {
                        AudioEditor.export(
                            input,
                            output,
                            (call.argument<Number>("startMs") ?: 0).toLong(),
                            (call.argument<Number>("endMs") ?: 0).toLong(),
                            (call.argument<Number>("fadeInMs") ?: 0).toLong(),
                            (call.argument<Number>("fadeOutMs") ?: 0).toLong(),
                            (call.argument<Number>("gainDb") ?: 0).toDouble(),
                            (call.argument<Number>("bitrate") ?: 128000).toInt(),
                            { pct -> runOnUiThread { channel?.invokeMethod("editProgress", pct) } },
                            { ok, err -> runOnUiThread { result.success(hashMapOf<String, Any?>("ok" to ok, "error" to err)) } },
                        )
                    }
                }
                // Session 33: Android system spatial audio (API 32+). Fyleon only REPORTS it; the user switches it in Android's sound settings.
                "spatialInfo" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= 32) {
                            val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                            val sp = am.spatializer
                            result.success(
                                hashMapOf<String, Any>(
                                    "supported" to true,
                                    "available" to sp.isAvailable,
                                    "enabled" to sp.isEnabled,
                                    "immersive" to (sp.immersiveAudioLevel != android.media.Spatializer.SPATIALIZER_IMMERSIVE_LEVEL_NONE),
                                ),
                            )
                        } else {
                            result.success(hashMapOf<String, Any>("supported" to false))
                        }
                    } catch (e: Throwable) {
                        result.success(hashMapOf<String, Any>("supported" to false))
                    }
                }
                // Session 32: where the sound goes now: "bluetooth", "wired" (cable / USB headphones) or "speaker"
                "audioRoute" -> {
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        var route = "speaker"
                        for (d in am.getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS)) {
                            val t = d.type
                            if (t == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || t == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                                (Build.VERSION.SDK_INT >= 31 && (t == android.media.AudioDeviceInfo.TYPE_BLE_HEADSET || t == android.media.AudioDeviceInfo.TYPE_BLE_SPEAKER))
                            ) {
                                route = "bluetooth"
                                break
                            }
                            if (t == android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES || t == android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                                t == android.media.AudioDeviceInfo.TYPE_USB_HEADSET || t == android.media.AudioDeviceInfo.TYPE_USB_DEVICE
                            ) {
                                route = "wired"
                            }
                        }
                        result.success(route)
                    } catch (e: Throwable) {
                        result.success("speaker")
                    }
                }
                // Session 31: join / cut-out / merge / extract audio, m4a or wav
                "audioExportSegments" -> {
                    val output = call.argument<String>("output")
                    val raw = call.argument<List<Map<String, Any?>>>("segments")
                    if (output == null || raw == null || raw.isEmpty()) {
                        result.success(hashMapOf<String, Any?>("ok" to false, "error" to "missing data"))
                    } else {
                        val segs = raw.map { m ->
                            AudioEditor.Segment(
                                (m["path"] as? String) ?: "",
                                (m["startMs"] as? Number)?.toLong() ?: 0L,
                                (m["endMs"] as? Number)?.toLong() ?: 0L,
                            )
                        }
                        AudioEditor.exportSegments(
                            segs,
                            output,
                            call.argument<String>("format") ?: "m4a",
                            (call.argument<Number>("bitrate") ?: 128000).toInt(),
                            (call.argument<Number>("gapMs") ?: 0).toLong(),
                            (call.argument<Number>("fadeInMs") ?: 0).toLong(),
                            (call.argument<Number>("fadeOutMs") ?: 0).toLong(),
                            (call.argument<Number>("gainDb") ?: 0).toDouble(),
                            call.argument<Map<String, Any?>>("fx"),
                            call.argument<Map<String, Any?>>("bed"),
                            call.argument<Number>("lufs")?.toDouble(),
                            { pct -> runOnUiThread { channel?.invokeMethod("editProgress", pct) } },
                            { ok, err -> runOnUiThread { result.success(hashMapOf<String, Any?>("ok" to ok, "error" to err, "info" to AudioEditor.lastInfo)) } },
                        )
                    }
                }
                // Session 35: spatial sound (Virtualizer) + limiter on the music player's audio session
                "audioFxApply" -> {
                    try {
                        result.success(
                            AudioFx.apply(
                                call.argument<Int>("session") ?: 0,
                                call.argument<Int>("spatial") ?: 0,
                                call.argument<Boolean>("limiter") == true,
                            ),
                        )
                    } catch (e: Throwable) {
                        result.success(hashMapOf<String, Any>("spatial" to false, "limiter" to false))
                    }
                }
                // Session 36: Music widget shows the song that plays now (empty title = normal text)
                "widgetNowPlaying" -> {
                    try {
                        MusicWidget.setNowPlaying(this, call.argument<String>("title") ?: "")
                        result.success(true)
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                // Session 36: which output formats this phone can really write
                "exportFormats" -> {
                    try {
                        result.success(AudioEditor.availableFormats())
                    } catch (e: Throwable) {
                        result.success(listOf("m4a", "wav"))
                    }
                }
                "audioPeaksCancel" -> {
                    AudioEditor.cancelPeaks()
                    result.success(true)
                }
                "audioExportCancel" -> {
                    AudioEditor.cancelled = true
                    result.success(true)
                }
                "audioDates" -> audioDates(result)
                "audioInfo" -> audioInfo(call.argument<String>("path"), result)
                "audioArt" -> audioArt(call.argument<String>("path"), call.argument<Int>("maxSize") ?: 600, result)
                "videoThumb" -> videoThumb(call.argument<String>("path"), call.argument<Int>("width") ?: 320, result)
                "decoderCheck" -> decoderCheck(
                    call.argument<String>("mime"),
                    call.argument<Int>("width") ?: 0,
                    call.argument<Int>("height") ?: 0,
                    call.argument<Boolean>("video") ?: true,
                    result,
                )
                "setBrightness" -> {
                    try {
                        val v = (call.argument<Double>("value") ?: -1.0).toFloat()
                        val lp = window.attributes
                        lp.screenBrightness = if (v < 0f) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else v.coerceIn(0.01f, 1f)
                        window.attributes = lp
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "getBrightness" -> {
                    try {
                        val cur = window.attributes.screenBrightness
                        if (cur >= 0f) {
                            result.success(cur.toDouble())
                        } else {
                            result.success(Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255.0)
                        }
                    } catch (e: Exception) {
                        result.success(0.5)
                    }
                }
                "getVolume" -> {
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        result.success(
                            mapOf(
                                "cur" to am.getStreamVolume(AudioManager.STREAM_MUSIC),
                                "max" to am.getStreamMaxVolume(AudioManager.STREAM_MUSIC),
                            )
                        )
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "setVolume" -> {
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        am.setStreamVolume(AudioManager.STREAM_MUSIC, (call.argument<Int>("index") ?: 0).coerceIn(0, max), 0)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "keepScreenOn" -> {
                    try {
                        if (call.argument<Boolean>("on") == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "multicastLock" -> {
                    try {
                        setMulticastLock(call.argument<Boolean>("on") ?: false)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // buttons inside the picture-in-picture window
        try {
            if (pipReceiver == null) {
                val r = object : BroadcastReceiver() {
                    override fun onReceive(c: Context?, i: Intent?) {
                        val cmd = i?.getStringExtra("c") ?: return
                        channel?.invokeMethod("pipControl", mapOf("c" to cmd))
                    }
                }
                ContextCompat.registerReceiver(this, r, IntentFilter(pipActionName), ContextCompat.RECEIVER_NOT_EXPORTED)
                pipReceiver = r
            }
        } catch (t: Throwable) {
        }
        // the quality video engine (Media3). If anything is wrong the Flutter side uses the standard player.
        try {
            Media3Engine.register(flutterEngine, this)
        } catch (t: Throwable) {
        }
        handleIntent(intent)
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pipChanged", mapOf("on" to isInPictureInPictureMode))
    }

    // Android 8-11: Home pressed while a video plays -> small window (Android 12+ does this itself with setAutoEnterEnabled)
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT >= 26 && Build.VERSION.SDK_INT <= 30 && pipAuto && pipPlaying && hasPipFeature()) {
            try {
                if (!isInPictureInPictureMode) enterPictureInPictureMode(buildPipParams())
            } catch (e: Exception) {
            }
        }
    }

    private fun hasPipFeature(): Boolean =
        Build.VERSION.SDK_INT >= 26 && packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun pipRational(w: Int, h: Int): Rational {
        val ratio = w.toDouble() / h.toDouble()
        return when {
            ratio > 2.39 -> Rational(239, 100)
            ratio < 0.4184 -> Rational(100, 239)
            else -> Rational(w, h)
        }
    }

    @RequiresApi(26)
    private fun pipAction(cmd: String, icon: Int, title: String, req: Int, enabled: Boolean): RemoteAction {
        val i = Intent(pipActionName).setPackage(packageName).putExtra("c", cmd)
        val pi = PendingIntent.getBroadcast(this, req, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val a = RemoteAction(Icon.createWithResource(this, icon), title, title, pi)
        a.isEnabled = enabled
        return a
    }

    @RequiresApi(26)
    private fun buildPipParams(): PictureInPictureParams {
        val b = PictureInPictureParams.Builder().setAspectRatio(pipRational(pipW, pipH))
        val actions = ArrayList<RemoteAction>()
        actions.add(pipAction("prev", android.R.drawable.ic_media_previous, "Previous", 31, pipHasPrev))
        if (pipPlaying) {
            actions.add(pipAction("pause", android.R.drawable.ic_media_pause, "Pause", 32, true))
        } else {
            actions.add(pipAction("play", android.R.drawable.ic_media_play, "Play", 32, true))
        }
        actions.add(pipAction("next", android.R.drawable.ic_media_next, "Next", 33, pipHasNext))
        val max = try {
            maxNumPictureInPictureActions
        } catch (e: Exception) {
            3
        }
        b.setActions(if (actions.size > max) ArrayList(actions.subList(0, max.coerceAtLeast(0))) else actions)
        if (Build.VERSION.SDK_INT >= 31) {
            b.setAutoEnterEnabled(pipAuto && pipPlaying)
            b.setSeamlessResizeEnabled(true)
        }
        return b.build()
    }

    // ------------------------------------------------------------------ public copies

    private fun safeMime(path: String): String {
        val m = mimeOf(path)
        return if (m == "*/*") "application/octet-stream" else m
    }

    /** Copies [src] to Download/<sub>/ (MediaStore on Android 10+, no permission needed). Returns the new file path, or null. */
    private fun publishToDownloads(src: File, sub: String): String? {
        if (!src.exists() || !src.isFile) return null
        val cleanSub = sub.trim('/').ifEmpty { "Fyleon" }
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, src.name)
                put(MediaStore.MediaColumns.MIME_TYPE, safeMime(src.absolutePath))
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/" + cleanSub)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return null
            try {
                val out = contentResolver.openOutputStream(uri) ?: throw IllegalStateException("no stream")
                out.use { o -> src.inputStream().use { it.copyTo(o) } }
                val done = ContentValues()
                done.put(MediaStore.MediaColumns.IS_PENDING, 0)
                contentResolver.update(uri, done, null, null)
            } catch (e: Exception) {
                try {
                    contentResolver.delete(uri, null, null)
                } catch (x: Exception) {
                }
                return null
            }
            var real: String? = null
            try {
                @Suppress("DEPRECATION")
                contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use { c ->
                    if (c.moveToFirst()) real = c.getString(0)
                }
            } catch (e: Exception) {
            }
            return real ?: (Environment.getExternalStorageDirectory().absolutePath + "/" + Environment.DIRECTORY_DOWNLOADS + "/" + cleanSub + "/" + src.name)
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), cleanSub)
        dir.mkdirs()
        var target = File(dir, src.name)
        var n = 1
        while (target.exists() && n < 10000) {
            target = File(dir, src.nameWithoutExtension + " (" + n + ")" + (if (src.extension.isEmpty()) "" else "." + src.extension))
            n++
        }
        src.copyTo(target)
        MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), null, null)
        return target.absolutePath
    }

    /** Video screenshot: the frame at [ms] saved as PNG in Pictures/Fyleon. Returns the path, or null. */
    private fun saveVideoFrame(path: String, ms: Long): String? {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val bmp = r.getFrameAtTime(ms * 1000L, MediaMetadataRetriever.OPTION_CLOSEST) ?: return null
            val name = "Fyleon_" + File(path).nameWithoutExtension.take(40) + "_" + System.currentTimeMillis() + ".png"
            if (Build.VERSION.SDK_INT >= 29) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(MediaStore.MediaColumns.MIME_TYPE, "image/png")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Fyleon")
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return null
                contentResolver.openOutputStream(uri)?.use { o -> bmp.compress(Bitmap.CompressFormat.PNG, 100, o) }
                bmp.recycle()
                return Environment.DIRECTORY_PICTURES + "/Fyleon/" + name
            }
            @Suppress("DEPRECATION")
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "Fyleon")
            dir.mkdirs()
            val f = File(dir, name)
            FileOutputStream(f).use { o -> bmp.compress(Bitmap.CompressFormat.PNG, 100, o) }
            bmp.recycle()
            MediaScannerConnection.scanFile(this, arrayOf(f.absolutePath), null, null)
            return f.absolutePath
        } finally {
            try {
                r.release()
            } catch (e: Exception) {
            }
        }
    }

    override fun onDestroy() {
        try {
            setMulticastLock(false)
        } catch (e: Exception) {
        }
        try {
            pipReceiver?.let { unregisterReceiver(it) }
            pipReceiver = null
        } catch (e: Exception) {
        }
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == reqClearCache) {
            val r = clearCacheResult
            clearCacheResult = null
            r?.success(if (resultCode == Activity.RESULT_OK) "cleared" else "cancelled")
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    // ------------------------------------------------------------------ install / share / open

    private fun installApk(path: String?, result: MethodChannel.Result) {
        try {
            val file = File(path!!)
            if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                val i = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                result.success("need_permission")
            } else {
                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                val i = Intent(Intent.ACTION_VIEW)
                i.setDataAndType(uri, "application/vnd.android.package-archive")
                i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                result.success("started")
            }
        } catch (e: Exception) {
            result.success("error: " + e.message)
        }
    }

    private fun openPlayProtect(result: MethodChannel.Result) {
        try {
            val i = Intent()
            i.setClassName("com.google.android.gms", "com.google.android.gms.security.settings.VerifyAppsSettingsActivity")
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(i)
            result.success(true)
        } catch (e: Exception) {
            try {
                val market = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=com.android.vending"))
                market.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(market)
                result.success(true)
            } catch (e2: Exception) {
                result.success(false)
            }
        }
    }

    private fun mimeOf(path: String): String {
        val ext = MimeTypeMap.getFileExtensionFromUrl(Uri.fromFile(File(path)).toString())
        val m = if (ext.isNullOrEmpty()) null else MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext.lowercase())
        return m ?: "*/*"
    }

    private fun shareFiles(paths: List<String>, result: MethodChannel.Result) {
        try {
            if (paths.isEmpty()) {
                result.success(false)
                return
            }
            val uris = ArrayList<Uri>()
            for (p in paths) uris.add(FileProvider.getUriForFile(this, "$packageName.fileprovider", File(p)))
            val intent: Intent
            if (uris.size == 1) {
                intent = Intent(Intent.ACTION_SEND)
                intent.type = mimeOf(paths[0])
                intent.putExtra(Intent.EXTRA_STREAM, uris[0])
            } else {
                intent = Intent(Intent.ACTION_SEND_MULTIPLE)
                intent.type = "*/*"
                intent.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(Intent.createChooser(intent, null))
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }

    private fun openWith(path: String?, result: MethodChannel.Result) {
        try {
            val file = File(path!!)
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val i = Intent(Intent.ACTION_VIEW)
            i.setDataAndType(uri, mimeOf(path))
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(Intent.createChooser(i, null))
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }

    private fun deviceName(): String {
        try {
            val n = Settings.Global.getString(contentResolver, "device_name")
            if (!n.isNullOrBlank()) return n
        } catch (e: Exception) {
        }
        return Build.MODEL ?: "Android"
    }

    // ------------------------------------------------------------------ apps

    @Suppress("DEPRECATION")
    private fun listApps(includeSystem: Boolean, result: MethodChannel.Result) {
        pool.execute {
            val out = ArrayList<Map<String, Any?>>()
            try {
                val pm = packageManager
                for (ai in pm.getInstalledApplications(PackageManager.GET_META_DATA)) {
                    val isSystem = (ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                    if (isSystem && !includeSystem) continue
                    var installed = 0L
                    var updated = 0L
                    var version = ""
                    try {
                        val pi = pm.getPackageInfo(ai.packageName, 0)
                        installed = pi.firstInstallTime
                        updated = pi.lastUpdateTime
                        version = pi.versionName ?: ""
                    } catch (e: Exception) {
                    }
                    var apkSize = 0L
                    try {
                        apkSize += File(ai.sourceDir).length()
                        val splits = ai.splitSourceDirs
                        if (splits != null) for (s in splits) apkSize += File(s).length()
                    } catch (e: Exception) {
                    }
                    val game = (Build.VERSION.SDK_INT >= 26 && ai.category == ApplicationInfo.CATEGORY_GAME) ||
                        (ai.flags and ApplicationInfo.FLAG_IS_GAME) != 0
                    out.add(
                        mapOf(
                            "pkg" to ai.packageName,
                            "label" to (pm.getApplicationLabel(ai)?.toString() ?: ai.packageName),
                            "system" to isSystem,
                            "game" to game,
                            "apkSize" to apkSize,
                            "installed" to installed,
                            "updated" to updated,
                            "version" to version,
                            "launchable" to (pm.getLaunchIntentForPackage(ai.packageName) != null),
                            "enabled" to ai.enabled,
                        )
                    )
                }
            } catch (e: Exception) {
            }
            runOnUiThread { result.success(out) }
        }
    }

    private fun drawableToPng(d: Drawable, size: Int): ByteArray {
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        d.setBounds(0, 0, size, size)
        d.draw(c)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        bmp.recycle()
        return out.toByteArray()
    }

    private fun appIcon(pkg: String?, size: Int, result: MethodChannel.Result) {
        pool.execute {
            var bytes: ByteArray? = null
            try {
                val d = packageManager.getApplicationIcon(pkg!!)
                bytes = drawableToPng(d, size.coerceIn(32, 192))
            } catch (e: Throwable) {
            }
            runOnUiThread { result.success(bytes) }
        }
    }

    @Suppress("DEPRECATION")
    private fun hasUsageAccess(): Boolean {
        return try {
            val ops = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val mode = if (Build.VERSION.SDK_INT >= 29) {
                ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
            } else {
                ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
            }
            mode == AppOpsManager.MODE_ALLOWED
        } catch (e: Exception) {
            false
        }
    }

    /** pkg -> {app, data, cache, last}. Empty when "Usage access" is not allowed. */
    @Suppress("DEPRECATION")
    private fun appStats(only: List<String>?, result: MethodChannel.Result) {
        pool.execute {
            val out = HashMap<String, Map<String, Long>>()
            try {
                if (hasUsageAccess() && Build.VERSION.SDK_INT >= 26) {
                    val ssm = getSystemService(Context.STORAGE_STATS_SERVICE) as StorageStatsManager
                    val usm = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
                    val now = System.currentTimeMillis()
                    val usage = try {
                        usm.queryAndAggregateUsageStats(now - 365L * 24 * 3600 * 1000, now)
                    } catch (e: Exception) {
                        null
                    }
                    for (ai in packageManager.getInstalledApplications(0)) {
                        if (only != null && !only.contains(ai.packageName)) continue
                        try {
                            val st = ssm.queryStatsForPackage(StorageManager.UUID_DEFAULT, ai.packageName, Process.myUserHandle())
                            val last = usage?.get(ai.packageName)?.lastTimeUsed ?: 0L
                            out[ai.packageName] = mapOf(
                                "app" to st.appBytes,
                                "data" to st.dataBytes,
                                "cache" to st.cacheBytes,
                                "last" to last,
                            )
                        } catch (e: Exception) {
                        }
                    }
                }
            } catch (e: Exception) {
            }
            runOnUiThread { result.success(out) }
        }
    }

    private fun extractApk(pkg: String?, result: MethodChannel.Result) {
        pool.execute {
            var path: String? = null
            try {
                val ai = packageManager.getApplicationInfo(pkg!!, 0)
                val dir = File(cacheDir, "apk_backup")
                dir.mkdirs()
                val out = File(dir, "$pkg.apk")
                File(ai.sourceDir).inputStream().use { i -> FileOutputStream(out).use { o -> i.copyTo(o) } }
                path = out.absolutePath
            } catch (e: Exception) {
            }
            runOnUiThread { result.success(path) }
        }
    }

    @Suppress("DEPRECATION")
    private fun clearAllCache(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 30) {
            result.success("unsupported")
            return
        }
        try {
            clearCacheResult = result
            startActivityForResult(Intent(StorageManager.ACTION_CLEAR_APP_CACHE), reqClearCache)
        } catch (e: Exception) {
            clearCacheResult = null
            result.success("error: " + e.message)
        }
    }

    // ------------------------------------------------------------------ video

    private fun numberOf(f: MediaFormat, key: String): Double? {
        if (!f.containsKey(key)) return null
        try {
            return f.getInteger(key).toDouble()
        } catch (e: Exception) {
        }
        try {
            return f.getFloat(key).toDouble()
        } catch (e: Exception) {
        }
        try {
            return f.getLong(key).toDouble()
        } catch (e: Exception) {
        }
        return null
    }

    /** Container + stream details of a video (or audio) file. Never throws. */
    private fun videoInfo(path: String?, result: MethodChannel.Result) {
        infoPool.execute {
            val out = HashMap<String, Any?>()
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(path!!)
                out["durationMs"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                out["width"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
                out["height"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
                out["rotation"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                out["bitrate"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toLongOrNull() ?: 0L
                out["mime"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE)
            } catch (e: Exception) {
            } finally {
                try {
                    r.release()
                } catch (e: Exception) {
                }
            }
            val tracks = ArrayList<Map<String, Any?>>()
            val ex = MediaExtractor()
            try {
                ex.setDataSource(path!!)
                for (i in 0 until ex.trackCount) {
                    val f = ex.getTrackFormat(i)
                    val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                    val t = HashMap<String, Any?>()
                    t["mime"] = mime
                    t["type"] = when {
                        mime.startsWith("video/") -> "video"
                        mime.startsWith("audio/") -> "audio"
                        mime.startsWith("text/") || mime.contains("subrip") || mime.contains("vtt") || mime.contains("ssa") || mime.contains("subtitle") -> "text"
                        else -> "other"
                    }
                    if (f.containsKey(MediaFormat.KEY_LANGUAGE)) t["lang"] = f.getString(MediaFormat.KEY_LANGUAGE)
                    numberOf(f, MediaFormat.KEY_CHANNEL_COUNT)?.let { t["channels"] = it.toInt() }
                    numberOf(f, MediaFormat.KEY_SAMPLE_RATE)?.let { t["sampleRate"] = it.toInt() }
                    numberOf(f, MediaFormat.KEY_WIDTH)?.let { t["width"] = it.toInt() }
                    numberOf(f, MediaFormat.KEY_HEIGHT)?.let { t["height"] = it.toInt() }
                    numberOf(f, MediaFormat.KEY_FRAME_RATE)?.let { t["fps"] = it }
                    numberOf(f, MediaFormat.KEY_BIT_RATE)?.let { t["bitrate"] = it.toLong() }
                    tracks.add(t)
                }
            } catch (e: Exception) {
            } finally {
                try {
                    ex.release()
                } catch (e: Exception) {
                }
            }
            for (tr in tracks) {
                if (tr["type"] == "video" && tr["fps"] != null) {
                    out["fps"] = tr["fps"]
                    break
                }
            }
            out["tracks"] = tracks
            runOnUiThread { result.success(out) }
        }
    }

    // ------------------------------------------------------------------ Session 25: music tags + artwork

    /** Tags and technical facts of one audio file. Missing values are simply left out (never invented). */
    private fun audioInfo(path: String?, result: MethodChannel.Result) {
        infoPool.execute {
            val out = HashMap<String, Any?>()
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(path!!)
                fun tag(key: Int): String? = r.extractMetadata(key)?.trim()?.takeIf { it.isNotEmpty() }
                tag(MediaMetadataRetriever.METADATA_KEY_TITLE)?.let { out["title"] = it }
                tag(MediaMetadataRetriever.METADATA_KEY_ARTIST)?.let { out["artist"] = it }
                tag(MediaMetadataRetriever.METADATA_KEY_ALBUM)?.let { out["album"] = it }
                tag(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST)?.let { out["albumArtist"] = it }
                tag(MediaMetadataRetriever.METADATA_KEY_GENRE)?.let { out["genre"] = it }
                tag(MediaMetadataRetriever.METADATA_KEY_YEAR)?.let { out["year"] = it }
                tag(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER)?.let { out["track"] = it }
                out["durationMs"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                out["bitrate"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toLongOrNull() ?: 0L
                out["mime"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE)
                out["hasArt"] = r.embeddedPicture != null
            } catch (e: Exception) {
            } finally {
                try {
                    r.release()
                } catch (e: Exception) {
                }
            }
            val ex = MediaExtractor()
            try {
                ex.setDataSource(path!!)
                for (i in 0 until ex.trackCount) {
                    val f = ex.getTrackFormat(i)
                    val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                    if (mime.startsWith("audio/")) {
                        out["codec"] = mime
                        numberOf(f, MediaFormat.KEY_SAMPLE_RATE)?.let { out["sampleRate"] = it.toInt() }
                        numberOf(f, MediaFormat.KEY_CHANNEL_COUNT)?.let { out["channels"] = it.toInt() }
                        break
                    }
                }
            } catch (e: Exception) {
            } finally {
                try {
                    ex.release()
                } catch (e: Exception) {
                }
            }
            runOnUiThread { result.success(out) }
        }
    }

    /** Session 27: DATE_ADDED of every song in the Android media database (path -> milliseconds). Empty when Android does not allow the query. */
    private fun audioDates(result: MethodChannel.Result) {
        infoPool.execute {
            val out = HashMap<String, Long>()
            try {
                val projection = arrayOf(android.provider.MediaStore.Audio.Media.DATA, android.provider.MediaStore.Audio.Media.DATE_ADDED)
                contentResolver.query(android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, projection, null, null, null)?.use { c ->
                    val di = c.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.DATA)
                    val ai = c.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.DATE_ADDED)
                    while (c.moveToNext()) {
                        val path = c.getString(di)
                        val sec = c.getLong(ai)
                        if (path != null && sec > 0) out[path] = sec * 1000L
                    }
                }
            } catch (e: Throwable) {
            }
            runOnUiThread { result.success(out) }
        }
    }

    /** JPEG bytes of the cover picture inside the file (scaled down to at most [maxSize] px), or null when there is none. */
    private fun audioArt(path: String?, maxSize: Int, result: MethodChannel.Result) {
        infoPool.execute {
            var bytes: ByteArray? = null
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(path!!)
                val raw = r.embeddedPicture
                if (raw != null) {
                    val bounds = android.graphics.BitmapFactory.Options()
                    bounds.inJustDecodeBounds = true
                    android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size, bounds)
                    var sample = 1
                    val limit = maxSize.coerceIn(128, 1600)
                    while (bounds.outWidth / (sample * 2) >= limit && bounds.outHeight / (sample * 2) >= limit) sample *= 2
                    val opts = android.graphics.BitmapFactory.Options()
                    opts.inSampleSize = sample
                    val bmp = android.graphics.BitmapFactory.decodeByteArray(raw, 0, raw.size, opts)
                    if (bmp != null) {
                        val bos = ByteArrayOutputStream()
                        bmp.compress(Bitmap.CompressFormat.JPEG, 88, bos)
                        bmp.recycle()
                        bytes = bos.toByteArray()
                    }
                }
            } catch (e: Exception) {
            } finally {
                try {
                    r.release()
                } catch (e: Exception) {
                }
            }
            runOnUiThread { result.success(bytes) }
        }
    }

    private fun scaleJpeg(bmp: Bitmap, width: Int): ByteArray {
        val w = width.coerceIn(64, 1024)
        val h = (bmp.height.toLong() * w / bmp.width.coerceAtLeast(1)).toInt().coerceAtLeast(1)
        val scaled = if (bmp.width == w) bmp else Bitmap.createScaledBitmap(bmp, w, h, true)
        val bos = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 80, bos)
        if (scaled !== bmp) scaled.recycle()
        return bos.toByteArray()
    }

    /** The thumbnail Android itself keeps for this video (made by the system, no decoder of ours). */
    private fun mediaStoreThumb(path: String, width: Int): ByteArray? {
        if (Build.VERSION.SDK_INT < 29) return null
        try {
            val base = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            contentResolver.query(base, arrayOf(MediaStore.Video.Media._ID), MediaStore.Video.Media.DATA + "=?", arrayOf(path), null)?.use { c ->
                if (c.moveToFirst()) {
                    val uri = ContentUris.withAppendedId(base, c.getLong(0))
                    val bmp = contentResolver.loadThumbnail(uri, Size(width, width), null)
                    try {
                        return scaleJpeg(bmp, width)
                    } finally {
                        bmp.recycle()
                    }
                }
            }
        } catch (e: Throwable) {
        }
        return null
    }

    /**
     * Last resort: decode one frame ourselves. It runs in its own thread with a time limit, and when an earlier
     * extraction is still stuck NO new one is started (a stuck extraction can hold the phone's video decoder).
     */
    private fun frameThumb(path: String, width: Int, timeoutMs: Long): ByteArray? {
        val running = frameThread
        if (running != null && running.isAlive) return null
        val holder = arrayOfNulls<ByteArray>(1)
        val t = Thread {
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(path)
                val dur = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                val atUs = if (dur > 3000L) 1_000_000L else 0L
                val bmp = r.getFrameAtTime(atUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                if (bmp != null) {
                    try {
                        holder[0] = scaleJpeg(bmp, width)
                    } finally {
                        bmp.recycle()
                    }
                }
            } catch (e: Throwable) {
            } finally {
                try {
                    r.release()
                } catch (e: Exception) {
                }
            }
        }
        t.priority = Thread.MIN_PRIORITY
        frameThread = t
        t.start()
        t.join(timeoutMs)
        return if (t.isAlive) null else holder[0]
    }

    private fun videoThumb(path: String?, width: Int, result: MethodChannel.Result) {
        if (path == null) {
            result.success(null)
            return
        }
        thumbPool.execute {
            var bytes: ByteArray? = mediaStoreThumb(path, width)
            if (bytes == null) bytes = frameThumb(path, width, 4000L)
            runOnUiThread { result.success(bytes) }
        }
    }

    /** Which decoders this phone has for a codec (and whether the picked one is hardware or software). */
    private fun decoderCheck(mime: String?, width: Int, height: Int, isVideo: Boolean, result: MethodChannel.Result) {
        infoPool.execute {
            val out = HashMap<String, Any?>()
            try {
                if (mime != null) {
                    val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
                    val fmt = if (isVideo) {
                        MediaFormat.createVideoFormat(mime, width.coerceAtLeast(16), height.coerceAtLeast(16))
                    } else {
                        MediaFormat.createAudioFormat(mime, 48000, 2)
                    }
                    val picked = list.findDecoderForFormat(fmt)
                    val names = ArrayList<String>()
                    var anyHardware = false
                    var pickedSoftware = false
                    for (info in list.codecInfos) {
                        if (info.isEncoder) continue
                        if (info.supportedTypes.none { it.equals(mime, ignoreCase = true) }) continue
                        names.add(info.name)
                        val software = if (Build.VERSION.SDK_INT >= 29) {
                            info.isSoftwareOnly
                        } else {
                            info.name.startsWith("OMX.google.") || info.name.startsWith("c2.android.")
                        }
                        if (!software) anyHardware = true
                        if (info.name == picked) pickedSoftware = software
                    }
                    // how big a picture can the decoders handle? (for 4K / 6K / 8K videos)
                    var pickedMaxW = 0
                    var pickedMaxH = 0
                    var anyMaxW = 0
                    var anyMaxH = 0
                    var sizeOk = true
                    if (isVideo) {
                        for (info in list.codecInfos) {
                            if (info.isEncoder) continue
                            if (info.supportedTypes.none { it.equals(mime, ignoreCase = true) }) continue
                            try {
                                val vc = info.getCapabilitiesForType(mime).videoCapabilities
                                if (vc != null) {
                                    val mw = vc.supportedWidths.upper
                                    val mh = vc.supportedHeights.upper
                                    anyMaxW = maxOf(anyMaxW, mw)
                                    anyMaxH = maxOf(anyMaxH, mh)
                                    if (info.name == picked) {
                                        pickedMaxW = mw
                                        pickedMaxH = mh
                                        val w = width.coerceAtLeast(16)
                                        val h = height.coerceAtLeast(16)
                                        sizeOk = vc.isSizeSupported(w, h) || vc.isSizeSupported(h, w)
                                    }
                                }
                            } catch (e: Throwable) {
                            }
                        }
                    }
                    out["supported"] = picked != null
                    out["name"] = picked
                    out["software"] = picked != null && pickedSoftware
                    out["hardware"] = anyHardware
                    out["decoders"] = names
                    out["maxW"] = pickedMaxW
                    out["maxH"] = pickedMaxH
                    out["anyMaxW"] = anyMaxW
                    out["anyMaxH"] = anyMaxH
                    out["sizeOk"] = sizeOk
                }
            } catch (e: Throwable) {
            }
            runOnUiThread { result.success(out) }
        }
    }

    // ------------------------------------------------------------------ Dash helpers

    private fun openHotspotSettings(result: MethodChannel.Result) {
        try {
            val i = Intent()
            i.setClassName("com.android.settings", "com.android.settings.TetherSettings")
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(i)
            result.success(true)
        } catch (e: Exception) {
            try {
                val i = Intent(Settings.ACTION_WIRELESS_SETTINGS)
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                result.success(true)
            } catch (e2: Exception) {
                result.success(false)
            }
        }
    }

    private fun setMulticastLock(on: Boolean) {
        if (on) {
            if (multicastLock == null) {
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                val l = wifi.createMulticastLock("fyleon-dash")
                l.setReferenceCounted(false)
                multicastLock = l
            }
            multicastLock?.acquire()
        } else {
            val l = multicastLock
            if (l != null && l.isHeld) l.release()
        }
    }

    // ------------------------------------------------------------------ GPS Camera: save to the gallery

    /** Decimal degrees -> EXIF "d/1,m/1,s/10000" text. */
    private fun exifDms(v: Double): String {
        val a = Math.abs(v)
        val d = Math.floor(a).toLong()
        val mFull = (a - d) * 60.0
        val m = Math.floor(mFull).toLong()
        val s = Math.round((mFull - m) * 60.0 * 10000.0)
        return "$d/1,$m/1,$s/10000"
    }

    /** Writes the date taken (always) and the GPS position (only when [exif] has lat + lon) into the EXIF part of [f]. */
    private fun applyExif(f: File, exif: Map<String, Any?>?, takenMs: Long) {
        try {
            val e = android.media.ExifInterface(f.absolutePath)
            val fmt = java.text.SimpleDateFormat("yyyy:MM:dd HH:mm:ss", java.util.Locale.US)
            val dt = fmt.format(java.util.Date(takenMs))
            e.setAttribute(android.media.ExifInterface.TAG_DATETIME_ORIGINAL, dt)
            e.setAttribute(android.media.ExifInterface.TAG_DATETIME, dt)
            e.setAttribute(android.media.ExifInterface.TAG_SOFTWARE, "Fyleon GPS Camera")
            val lat = (exif?.get("lat") as? Number)?.toDouble()
            val lon = (exif?.get("lon") as? Number)?.toDouble()
            if (lat != null && lon != null) {
                e.setAttribute(android.media.ExifInterface.TAG_GPS_LATITUDE, exifDms(lat))
                e.setAttribute(android.media.ExifInterface.TAG_GPS_LATITUDE_REF, if (lat >= 0) "N" else "S")
                e.setAttribute(android.media.ExifInterface.TAG_GPS_LONGITUDE, exifDms(lon))
                e.setAttribute(android.media.ExifInterface.TAG_GPS_LONGITUDE_REF, if (lon >= 0) "E" else "W")
                val alt = (exif?.get("alt") as? Number)?.toDouble()
                if (alt != null) {
                    e.setAttribute(android.media.ExifInterface.TAG_GPS_ALTITUDE, "${Math.round(Math.abs(alt) * 100)}/100")
                    e.setAttribute(android.media.ExifInterface.TAG_GPS_ALTITUDE_REF, if (alt >= 0) "0" else "1")
                }
                val method = exif?.get("method") as? String
                if (method != null) e.setAttribute(android.media.ExifInterface.TAG_GPS_PROCESSING_METHOD, method)
            }
            e.saveAttributes()
        } catch (t: Throwable) {
        }
    }

    /**
     * Copies [src] into the gallery folder Pictures/[album] (MediaStore on Android 10+, no permission needed).
     * The EXIF data is written into a temporary COPY, so [src] is never changed. Returns uri + path, or null on failure.
     */
    private fun saveImageToGallery(src: File, name: String, album: String, takenMs: Long, exif: Map<String, Any?>?): Map<String, Any?>? {
        if (!src.exists() || !src.isFile) return null
        val tmp = File(cacheDir, "gps_save_" + System.nanoTime() + ".jpg")
        try {
            src.copyTo(tmp, overwrite = true)
            applyExif(tmp, exif, takenMs)
            val safeAlbum = album.trim('/').ifEmpty { "Fyleon GPS Camera" }
            if (Build.VERSION.SDK_INT >= 29) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, name)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/" + safeAlbum)
                    put(MediaStore.Images.Media.DATE_TAKEN, takenMs)
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return null
                try {
                    val out = contentResolver.openOutputStream(uri) ?: throw IllegalStateException("no stream")
                    out.use { o -> tmp.inputStream().use { it.copyTo(o) } }
                    val done = ContentValues()
                    done.put(MediaStore.Images.Media.IS_PENDING, 0)
                    contentResolver.update(uri, done, null, null)
                } catch (e: Exception) {
                    try {
                        contentResolver.delete(uri, null, null)
                    } catch (x: Exception) {
                    }
                    return null
                }
                var real: String? = null
                try {
                    @Suppress("DEPRECATION")
                    contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use { c ->
                        if (c.moveToFirst()) real = c.getString(0)
                    }
                } catch (e: Exception) {
                }
                return mapOf("uri" to uri.toString(), "path" to real)
            }
            // Android 9 and older: write the file ourselves (WRITE_EXTERNAL_STORAGE up to API 28 is in the manifest)
            @Suppress("DEPRECATION")
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), safeAlbum)
            dir.mkdirs()
            var target = File(dir, name)
            var n = 1
            while (target.exists() && n < 10000) {
                target = File(dir, name.substringBeforeLast('.') + " (" + n + ")." + name.substringAfterLast('.', "jpg"))
                n++
            }
            tmp.copyTo(target, overwrite = true)
            MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), arrayOf("image/jpeg"), null)
            return mapOf("uri" to null, "path" to target.absolutePath)
        } finally {
            tmp.delete()
        }
    }

    // ------------------------------------------------------------------ incoming files

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        val route = fyleonRouteForAction(action)
        if (route != null) {
            // home-screen widget / app shortcut: open that feature directly (handled once)
            intent.action = null
            pendingRoute = route
            channel?.invokeMethod("routeReady", null)
            return
        }
        if (action != Intent.ACTION_VIEW && action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        val uris = ArrayList<Uri>()
        val data = intent.data
        if (data != null) uris.add(data)
        val clip = intent.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) {
                val u = clip.getItemAt(i).uri
                if (u != null) uris.add(u)
            }
        }
        if (uris.isEmpty()) return

        // handled once (a screen rotation must not import the file again)
        intent.action = null
        // "Share" / "Send to" Fyleon = the user hands the file over: keep a real copy in Download/Fyleon/Shared,
        // so it is in the phone's storage and stays when Fyleon is uninstalled (was: only in Fyleon's cache).
        // "Open with" (VIEW) only views the file: that copy stays in the cache.
        val keep = action == Intent.ACTION_SEND || action == Intent.ACTION_SEND_MULTIPLE

        Thread {
            for (uri in uris.distinct()) {
                var path = copyToCache(uri)
                if (path != null && keep && uri.scheme != "file") {
                    try {
                        val cached = File(path)
                        val pub = publishToDownloads(cached, "Fyleon/Shared")
                        if (pub != null && File(pub).canRead()) {
                            cached.delete()
                            path = pub
                        }
                    } catch (e: Exception) {
                    }
                }
                if (path != null) {
                    synchronized(ready) { ready.add(path) }
                }
            }
            runOnUiThread { channel?.invokeMethod("filesReady", null) }
        }.start()
    }

    private fun copyToCache(uri: Uri): String? {
        try {
            if (uri.scheme == "file") {
                val p = uri.path ?: return null
                val f = File(p)
                return if (f.exists()) f.absolutePath else null
            }
            var name: String? = null
            if (uri.scheme == ContentResolver.SCHEME_CONTENT) {
                val cursor = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                if (cursor != null) {
                    cursor.use { c ->
                        if (c.moveToFirst()) {
                            val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (idx >= 0) name = c.getString(idx)
                        }
                    }
                }
            }
            val rawName = name ?: uri.lastPathSegment ?: "file"
            val safeName = rawName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            val dir = File(cacheDir, "incoming/" + System.currentTimeMillis())
            dir.mkdirs()
            val out = File(dir, safeName)
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { i ->
                FileOutputStream(out).use { o -> i.copyTo(o) }
            }
            return out.absolutePath
        } catch (e: Exception) {
            return null
        }
    }
}
