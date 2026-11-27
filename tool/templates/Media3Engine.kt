@file:OptIn(androidx.media3.common.util.UnstableApi::class)

package com.fyleon.app

import android.content.Context
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.text.CueGroup
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File

// Copied next to MainActivity by tool/patch_android.py.
// "Quality engine": Media3 ExoPlayer with its own picture surface (SurfaceView = the phone's display hardware scales the
// picture; TextureView only when the picture colour is changed). Flutter draws the buttons on top.
// Everything here is wrapped in try/catch: when anything fails Flutter falls back to the standard player.

class FyPlayer(
    private val ctx: Context,
    val id: Int,
    private val emitter: (Map<String, Any?>) -> Unit,
    path: String,
    /** "hw" = hardware decoders first (default), "sw" = software decoders first (like MX Player's SW). */
    val decoderMode: String = "hw",
) {
    private val handler = Handler(Looper.getMainLooper())
    private val selector = DefaultTrackSelector(ctx)
    lateinit var player: ExoPlayer
        private set

    private var surfaceView: SurfaceView? = null
    private var textureView: TextureView? = null
    private var released = false
    private var initializedSent = false

    // picture colour (contrast / brightness / saturation) -> only possible on a TextureView
    private var colorFilter: ColorMatrixColorFilter? = null

    // sound effects (equalizer, bass, surround, volume boost) on this player's audio session
    private val fx = FxChain()

    // which decoders are really used (shown in the HW / SW chip and in Video details)
    private var videoDecoder: String? = null
    private var audioDecoder: String? = null

    private val listener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            if (playbackState == Player.STATE_READY && !initializedSent) {
                initializedSent = true
                sendInitialized()
            }
            sendState()
            if (playbackState == Player.STATE_ENDED) emit("completed", emptyMap())
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            sendState()
        }

        override fun onPlayerError(error: PlaybackException) {
            emit("error", mapOf("code" to error.errorCodeName, "message" to (error.message ?: "")))
        }

        override fun onVideoSizeChanged(videoSize: VideoSize) {
            emit("size", sizeMap(videoSize))
        }

        override fun onTracksChanged(tracks: Tracks) {
            emit("tracks", mapOf("tracks" to tracksToList(tracks)))
        }

        override fun onCues(cueGroup: CueGroup) {
            val text = cueGroup.cues.mapNotNull { it.text?.toString() }.joinToString("\n")
            emit("cues", mapOf("text" to text))
        }

        override fun onRenderedFirstFrame() {
            emit("firstFrame", emptyMap())
        }

        override fun onAudioSessionIdChanged(audioSessionId: Int) {
            attachFx(audioSessionId)
        }
    }

    private val ticker = object : Runnable {
        override fun run() {
            if (released) return
            val dur = player.duration
            emit(
                "position",
                mapOf(
                    "pos" to player.currentPosition,
                    "dur" to (if (dur < 0) 0L else dur),
                    "buf" to player.bufferedPosition,
                ),
            )
            handler.postDelayed(this, if (player.isPlaying) 250L else 700L)
        }
    }

    init {
        val renderers = DefaultRenderersFactory(ctx).setEnableDecoderFallback(true)
        if (decoderMode == "sw") {
            // software decoders first, hardware only when the phone has no software one for this format
            renderers.setMediaCodecSelector { mime, secure, tunneling ->
                MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunneling).sortedBy { if (it.softwareOnly) 0 else 1 }
            }
        }
        player = ExoPlayer.Builder(ctx, renderers)
            .setTrackSelector(selector)
            .setAudioAttributes(AudioAttributes.DEFAULT, true)
            .setHandleAudioBecomingNoisy(true)
            .build()
        player.addListener(listener)
        player.addAnalyticsListener(object : AnalyticsListener {
            override fun onVideoDecoderInitialized(eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long) {
                videoDecoder = decoderName
                emit("decoder", decoderInfo())
            }

            override fun onAudioDecoderInitialized(eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long) {
                audioDecoder = decoderName
                emit("decoder", decoderInfo())
            }
        })
        attachFx(player.audioSessionId)
        player.setMediaItem(MediaItem.fromUri(Uri.fromFile(File(path))))
        player.prepare()
        handler.postDelayed(ticker, 300L)
    }

    private fun emit(type: String, data: Map<String, Any?>) {
        if (released) return
        val m = HashMap<String, Any?>(data)
        m["id"] = id
        m["type"] = type
        emitter(m)
    }

    private fun sizeMap(vs: VideoSize): Map<String, Any?> {
        val w = (vs.width * (if (vs.pixelWidthHeightRatio > 0f) vs.pixelWidthHeightRatio else 1f)).toInt()
        return mapOf("width" to w, "height" to vs.height)
    }

    private fun sendInitialized() {
        val dur = player.duration
        val m = HashMap<String, Any?>(sizeMap(player.videoSize))
        m["durationMs"] = if (dur < 0) 0L else dur
        emit("initialized", m)
    }

    private fun sendState() {
        val st = player.playbackState
        emit(
            "state",
            mapOf(
                "playing" to player.isPlaying,
                "buffering" to (st == Player.STATE_BUFFERING),
                "ended" to (st == Player.STATE_ENDED),
            ),
        )
    }

    // ------------------------------------------------------------------ picture surface

    fun attachSurfaceView(v: SurfaceView) {
        surfaceView = v
        textureView = null
        if (!released) player.setVideoSurfaceView(v)
    }

    fun detachSurfaceView(v: SurfaceView) {
        if (surfaceView === v) {
            surfaceView = null
            if (!released) player.clearVideoSurfaceView(v)
        }
    }

    fun attachTextureView(v: TextureView) {
        textureView = v
        surfaceView = null
        if (!released) player.setVideoTextureView(v)
        applyColorToView()
    }

    fun detachTextureView(v: TextureView) {
        if (textureView === v) {
            textureView = null
            if (!released) player.clearVideoTextureView(v)
        }
    }

    private fun applyColorToView() {
        val v = textureView ?: return
        val f = colorFilter
        if (f == null) {
            v.setLayerType(View.LAYER_TYPE_NONE, null)
        } else {
            val p = Paint()
            p.colorFilter = f
            v.setLayerType(View.LAYER_TYPE_HARDWARE, p)
        }
    }

    /**
     * contrast / brightness / saturation, each -1..1 (0 = untouched). Returns true when the picture needs a TextureView
     * (colour changes cannot be applied to a SurfaceView).
     */
    fun setEnhance(contrast: Double, brightness: Double, saturation: Double): Boolean {
        if (contrast == 0.0 && brightness == 0.0 && saturation == 0.0) {
            colorFilter = null
        } else {
            val cm = ColorMatrix()
            cm.setSaturation((1.0 + saturation).toFloat().coerceIn(0f, 2f))
            val scale = (1.0 + contrast).toFloat().coerceIn(0.2f, 2f)
            val shift = 128f * (1f - scale) + brightness.toFloat().coerceIn(-1f, 1f) * 255f
            val cb = ColorMatrix(
                floatArrayOf(
                    scale, 0f, 0f, 0f, shift,
                    0f, scale, 0f, 0f, shift,
                    0f, 0f, scale, 0f, shift,
                    0f, 0f, 0f, 1f, 0f,
                ),
            )
            cm.postConcat(cb)
            colorFilter = ColorMatrixColorFilter(cm)
        }
        applyColorToView()
        return colorFilter != null
    }

    // ------------------------------------------------------------------ playback

    fun play() {
        player.playWhenReady = true
        if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
        player.play()
    }

    fun pause() {
        player.pause()
    }

    fun seekTo(ms: Long) {
        player.seekTo(ms.coerceAtLeast(0L))
    }

    fun setSpeed(v: Double) {
        player.setPlaybackSpeed(v.toFloat().coerceIn(0.1f, 4f))
    }

    fun setVolume(v: Double) {
        player.volume = v.toFloat().coerceIn(0f, 1f)
    }

    fun setLooping(on: Boolean) {
        player.repeatMode = if (on) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
    }

    fun setSkipSilence(on: Boolean) {
        player.setSkipSilenceEnabled(on)
    }

    // ------------------------------------------------------------------ tracks

    private fun typeConst(type: String): Int = when (type) {
        "video" -> C.TRACK_TYPE_VIDEO
        "audio" -> C.TRACK_TYPE_AUDIO
        else -> C.TRACK_TYPE_TEXT
    }

    private fun hdrName(f: androidx.media3.common.Format): String? {
        val t = f.colorInfo?.colorTransfer
        if (t == C.COLOR_TRANSFER_ST2084) return "HDR10"
        if (t == C.COLOR_TRANSFER_HLG) return "HLG"
        if (f.sampleMimeType == "video/dolby-vision") return "Dolby Vision"
        return null
    }

    private fun tracksToList(tracks: Tracks): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        var gi = 0
        for (g in tracks.groups) {
            val type = when (g.type) {
                C.TRACK_TYPE_VIDEO -> "video"
                C.TRACK_TYPE_AUDIO -> "audio"
                C.TRACK_TYPE_TEXT -> "text"
                else -> null
            }
            if (type != null) {
                for (ti in 0 until g.length) {
                    val f = g.getTrackFormat(ti)
                    val m = HashMap<String, Any?>()
                    m["type"] = type
                    m["group"] = gi
                    m["track"] = ti
                    m["selected"] = g.isTrackSelected(ti)
                    m["supported"] = g.isTrackSupported(ti)
                    m["mime"] = f.sampleMimeType
                    m["codecs"] = f.codecs
                    m["lang"] = f.language
                    m["label"] = f.label
                    if (f.width > 0) m["w"] = f.width
                    if (f.height > 0) m["h"] = f.height
                    if (f.frameRate > 0f) m["fps"] = f.frameRate.toDouble()
                    if (f.bitrate > 0) m["bitrate"] = f.bitrate
                    if (f.channelCount > 0) m["channels"] = f.channelCount
                    if (f.sampleRate > 0) m["sampleRate"] = f.sampleRate
                    m["hdr"] = hdrName(f)
                    out.add(m)
                }
            }
            gi++
        }
        return out
    }

    fun currentTracks(): List<Map<String, Any?>> = tracksToList(player.currentTracks)

    fun selectTrack(type: String, group: Int, track: Int) {
        val groups = player.currentTracks.groups
        if (group < 0 || group >= groups.size) return
        val g = groups[group]
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(typeConst(type), false)
            .setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, track))
            .build()
    }

    fun disableType(type: String) {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(typeConst(type), true)
            .build()
    }

    fun autoType(type: String) {
        val c = typeConst(type)
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .clearOverridesOfType(c)
            .setTrackTypeDisabled(c, false)
            .build()
    }

    /** 0 = no limit. Only matters for files with several picture sizes (adaptive / multi-quality). */
    fun setMaxVideoSize(w: Int, h: Int) {
        val mw = if (w <= 0) Int.MAX_VALUE else w
        val mh = if (h <= 0) Int.MAX_VALUE else h
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setMaxVideoSize(mw, mh)
            .build()
    }

    // ------------------------------------------------------------------ sound effects

    // FIX (session 17): effects were only attached in onAudioSessionIdChanged. ExoPlayer creates its audio session
    // in the constructor, so that callback never came and equalizer / bass / surround / boost did NOTHING (UI only).
    // Now they are attached right after the player is built (init) and again if the session ever changes.
    private fun attachFx(session: Int) {
        if (released) return
        if (fx.attach(session)) emit("fxInfo", fx.info())
    }

    fun fxInfo(): Map<String, Any?> = fx.info()

    fun applyFx(m: Map<String, Any?>) = fx.apply(m)

    fun decoderInfo(): Map<String, Any?> = mapOf("video" to videoDecoder, "audio" to audioDecoder, "mode" to decoderMode)

    // ------------------------------------------------------------------ end

    fun release() {
        if (released) return
        released = true
        handler.removeCallbacksAndMessages(null)
        fx.release()
        try { player.removeListener(listener) } catch (t: Throwable) {}
        try { player.release() } catch (t: Throwable) {}
    }
}

class FyVideoView(context: Context, private val p: FyPlayer?, useTexture: Boolean) : PlatformView {
    private val sv: SurfaceView? = if (useTexture) null else SurfaceView(context)
    private val tv: TextureView? = if (useTexture) TextureView(context) else null

    init {
        if (p != null) {
            if (sv != null) p.attachSurfaceView(sv)
            if (tv != null) p.attachTextureView(tv)
        }
    }

    override fun getView(): View = sv ?: tv!!

    override fun dispose() {
        if (sv != null) p?.detachSurfaceView(sv)
        if (tv != null) p?.detachTextureView(tv)
    }
}

class FyVideoViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val m = args as? Map<*, *>
        val id = (m?.get("id") as? Number)?.toInt() ?: -1
        val useTexture = m?.get("texture") == true
        return FyVideoView(context, Media3Engine.players[id], useTexture)
    }
}

object Media3Engine {
    val players = HashMap<Int, FyPlayer>()
    private var nextId = 1
    private var sessionFx: FxChain? = null
    private var channel: MethodChannel? = null

    fun register(engine: FlutterEngine, context: Context) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "fyleon/video")
        channel = ch
        val appContext = context.applicationContext
        ch.setMethodCallHandler { call, result -> handle(appContext, call, result) }
        engine.platformViewsController.registry.registerViewFactory("fyleon/video_view", FyVideoViewFactory())
    }

    private fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        try {
            if (call.method == "available") {
                result.success(true)
                return
            }
            if (call.method == "create") {
                val path = call.argument<String>("path")
                if (path == null) {
                    result.error("arg", "no path", null)
                    return
                }
                val id = nextId++
                val mode = if (call.argument<String>("decoder") == "sw") "sw" else "hw"
                players[id] = FyPlayer(context, id, { m -> channel?.invokeMethod("event", m) }, path, mode)
                result.success(id)
                return
            }
            // effects on ANOTHER player's audio session (audio-only / background mode uses just_audio)
            if (call.method == "sessionFx") {
                val session = call.argument<Int>("session") ?: 0
                @Suppress("UNCHECKED_CAST")
                val m = (call.argument<Map<String, Any?>>("fx")) ?: HashMap()
                if (session <= 0) {
                    result.success(null)
                    return
                }
                if (sessionFx?.session != session) {
                    sessionFx?.release()
                    sessionFx = FxChain().also { it.attach(session) }
                }
                sessionFx?.apply(m)
                result.success(sessionFx?.info())
                return
            }
            if (call.method == "sessionFxRelease") {
                sessionFx?.release()
                sessionFx = null
                result.success(true)
                return
            }
            val id = call.argument<Int>("id")
            val p = if (id == null) null else players[id]
            if (p == null) {
                result.success(false)
                return
            }
            when (call.method) {
                "play" -> p.play()
                "pause" -> p.pause()
                "seekTo" -> p.seekTo(call.argument<Number>("ms")?.toLong() ?: 0L)
                "speed" -> p.setSpeed(call.argument<Number>("v")?.toDouble() ?: 1.0)
                "volume" -> p.setVolume(call.argument<Number>("v")?.toDouble() ?: 1.0)
                "loop" -> p.setLooping(call.argument<Boolean>("on") == true)
                "skipSilence" -> p.setSkipSilence(call.argument<Boolean>("on") == true)
                "tracks" -> {
                    result.success(p.currentTracks())
                    return
                }
                "selectTrack" -> p.selectTrack(
                    call.argument<String>("kind") ?: "audio",
                    call.argument<Int>("group") ?: 0,
                    call.argument<Int>("track") ?: 0,
                )
                "disableTrack" -> p.disableType(call.argument<String>("kind") ?: "text")
                "autoTrack" -> p.autoType(call.argument<String>("kind") ?: "audio")
                "maxSize" -> p.setMaxVideoSize(call.argument<Int>("w") ?: 0, call.argument<Int>("h") ?: 0)
                "enhance" -> {
                    val tex = p.setEnhance(
                        call.argument<Number>("c")?.toDouble() ?: 0.0,
                        call.argument<Number>("b")?.toDouble() ?: 0.0,
                        call.argument<Number>("s")?.toDouble() ?: 0.0,
                    )
                    result.success(tex)
                    return
                }
                "audioFx" -> {
                    @Suppress("UNCHECKED_CAST")
                    val m = (call.arguments as? Map<String, Any?>) ?: HashMap()
                    p.applyFx(m)
                }
                "fxInfo" -> {
                    result.success(p.fxInfo())
                    return
                }
                "decoderInfo" -> {
                    result.success(p.decoderInfo())
                    return
                }
                "dispose" -> {
                    p.release()
                    players.remove(id)
                }
                else -> {
                    result.notImplemented()
                    return
                }
            }
            result.success(true)
        } catch (t: Throwable) {
            result.error("engine", t.message, null)
        }
    }
}

/**
 * Android sound effects on one audio session: Equalizer, BassBoost, Virtualizer (surround), LoudnessEnhancer (boost).
 * Priority 1000 so Fyleon gets control even when another app (Dolby, a system EQ...) also has effects on.
 * Every call is wrapped: a phone without one effect just skips that effect.
 */
class FxChain {
    var session = 0
        private set
    private var eq: Equalizer? = null
    private var bass: BassBoost? = null
    private var virt: Virtualizer? = null
    private var loud: LoudnessEnhancer? = null
    private var last: Map<String, Any?>? = null

    /** true when (re)attached to a new session. */
    fun attach(newSession: Int): Boolean {
        if (newSession == C.AUDIO_SESSION_ID_UNSET || newSession <= 0) return false
        if (newSession == session && eq != null) return false
        release()
        session = newSession
        try { eq = Equalizer(1000, newSession) } catch (t: Throwable) {}
        try { bass = BassBoost(1000, newSession) } catch (t: Throwable) {}
        try { virt = Virtualizer(1000, newSession) } catch (t: Throwable) {}
        try { loud = LoudnessEnhancer(newSession) } catch (t: Throwable) {}
        last?.let { apply(it) }
        return true
    }

    fun info(): Map<String, Any?> {
        val bands = ArrayList<Map<String, Any?>>()
        val presets = ArrayList<String>()
        val e = eq
        var control = false
        if (e != null) {
            try {
                control = e.hasControl()
                val range = e.bandLevelRange
                val n = e.numberOfBands.toInt()
                for (b in 0 until n) {
                    bands.add(
                        mapOf(
                            "freq" to (e.getCenterFreq(b.toShort()) / 1000),
                            "min" to range[0].toInt(),
                            "max" to range[1].toInt(),
                            "level" to e.getBandLevel(b.toShort()).toInt(),
                        ),
                    )
                }
                val np = e.numberOfPresets.toInt()
                for (i in 0 until np) presets.add(e.getPresetName(i.toShort()))
            } catch (t: Throwable) {
            }
        }
        return mapOf(
            "bands" to bands,
            "presets" to presets,
            "bass" to (try { bass?.strengthSupported ?: false } catch (t: Throwable) { false }),
            "virtualizer" to (try { virt?.strengthSupported ?: false } catch (t: Throwable) { false }),
            "loudness" to (loud != null),
            "control" to control,
            "session" to session,
        )
    }

    /**
     * m: eq (bool), preset (int, -1 = use levels), levels (list of millibel per band),
     * bass (0..1000), virt (0..1000), loud (0..2000 millibel of extra volume)
     */
    fun apply(m: Map<String, Any?>) {
        last = m
        try {
            val e = eq
            if (e != null) {
                val on = m["eq"] == true
                e.setEnabled(on)
                if (on) {
                    val preset = (m["preset"] as? Number)?.toInt() ?: -1
                    val np = e.numberOfPresets.toInt()
                    if (preset in 0 until np) {
                        e.usePreset(preset.toShort())
                    } else {
                        val levels = m["levels"] as? List<*>
                        if (levels != null) {
                            val n = e.numberOfBands.toInt()
                            val r = e.bandLevelRange
                            for (i in 0 until minOf(n, levels.size)) {
                                val v = (levels[i] as? Number)?.toInt() ?: 0
                                e.setBandLevel(i.toShort(), v.coerceIn(r[0].toInt(), r[1].toInt()).toShort())
                            }
                        }
                    }
                }
            }
        } catch (t: Throwable) {
        }
        try {
            val b = bass
            if (b != null && b.strengthSupported) {
                val s = ((m["bass"] as? Number)?.toInt() ?: 0).coerceIn(0, 1000)
                b.setStrength(s.toShort())
                b.setEnabled(s > 0)
            }
        } catch (t: Throwable) {
        }
        try {
            val v = virt
            if (v != null && v.strengthSupported) {
                val s = ((m["virt"] as? Number)?.toInt() ?: 0).coerceIn(0, 1000)
                v.setStrength(s.toShort())
                v.setEnabled(s > 0)
            }
        } catch (t: Throwable) {
        }
        try {
            val l = loud
            if (l != null) {
                val g = ((m["loud"] as? Number)?.toInt() ?: 0).coerceIn(0, 2000)
                l.setTargetGain(g)
                l.setEnabled(g > 0)
            }
        } catch (t: Throwable) {
        }
    }

    fun release() {
        try { eq?.release() } catch (t: Throwable) {}
        try { bass?.release() } catch (t: Throwable) {}
        try { virt?.release() } catch (t: Throwable) {}
        try { loud?.release() } catch (t: Throwable) {}
        eq = null
        bass = null
        virt = null
        loud = null
        session = 0
    }
}
