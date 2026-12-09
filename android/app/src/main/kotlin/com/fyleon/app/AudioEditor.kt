package com.fyleon.app

import android.media.MediaCodec
import android.media.MediaCodecList
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

// Session 28-36 (Music phases M4 + M6): native audio editor engine. No extra library: MediaExtractor + MediaCodec (decode) ->
// optional fade / gain -> MediaCodec AAC-LC encoder -> MediaMuxer (.m4a). Works for every format the phone can decode.
// One job at a time on its own thread; a cancel flag stops it within a few milliseconds and removes the half-written file.
object AudioEditor {
    private val pool = Executors.newSingleThreadExecutor()

    // Session 34: the waveform has its OWN thread and its own cancel counter, so a long waveform can never block a save,
    // and leaving the editor (or opening another file) stops the old waveform job within milliseconds.
    private val peakPool = Executors.newSingleThreadExecutor()

    @Volatile
    private var peaksGen = 0

    fun cancelPeaks() {
        peaksGen++
    }

    @Volatile
    var cancelled = false

    class Cancelled : RuntimeException()

    /** Decodes [path] to 16-bit PCM between [startUs] and [endUs] (endUs <= 0 = to the end). sink(pcm, offsetInShorts, frames, sampleRate, channels). */
    private fun decode(path: String, startUs: Long, endUs: Long, cancelCheck: () -> Boolean = { cancelled }, sink: (ShortArray, Int, Int, Int, Int) -> Unit) {
        val ex = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            ex.setDataSource(path)
            var track = -1
            var fmt: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                if ((f.getString(MediaFormat.KEY_MIME) ?: "").startsWith("audio/")) {
                    track = i
                    fmt = f
                    break
                }
            }
            if (track < 0 || fmt == null) throw IllegalStateException("No audio in this file")
            ex.selectTrack(track)
            if (startUs > 0) ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            var sr = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var ch = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            val c = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
            codec = c
            // not real-time playback: tell the codec it may run as fast as it can (API 23+, ignored when unsupported)
            try {
                fmt.setInteger(MediaFormat.KEY_PRIORITY, 1)
            } catch (e: Exception) {
            }
            c.configure(fmt, null, null, 0)
            c.start()
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            while (!outputDone) {
                if (cancelCheck()) throw Cancelled()
                if (!inputDone) {
                    val ii = c.dequeueInputBuffer(10000)
                    if (ii >= 0) {
                        val buf = c.getInputBuffer(ii)!!
                        val n = ex.readSampleData(buf, 0)
                        val t = ex.sampleTime
                        if (n < 0 || (endUs > 0 && t > endUs)) {
                            c.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            c.queueInputBuffer(ii, 0, n, t, 0)
                            ex.advance()
                        }
                    }
                }
                val oi = c.dequeueOutputBuffer(info, 10000)
                if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val nf = c.outputFormat
                    sr = nf.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    ch = nf.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                } else if (oi >= 0) {
                    if (info.size > 0 && ch > 0) {
                        val out = c.getOutputBuffer(oi)!!
                        out.position(info.offset)
                        out.limit(info.offset + info.size)
                        val sb = out.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                        val arr = ShortArray(sb.remaining())
                        sb.get(arr)
                        val frames = arr.size / ch
                        val pts = info.presentationTimeUs
                        var skip = 0
                        if (pts < startUs) skip = ((startUs - pts) * sr / 1_000_000L).toInt().coerceIn(0, frames)
                        var keep = frames - skip
                        if (endUs > 0) {
                            val firstUs = pts + skip * 1_000_000L / sr
                            val allowed = ((endUs - firstUs) * sr / 1_000_000L).toInt()
                            if (allowed <= 0) {
                                keep = 0
                                inputDone = true
                                outputDone = true
                            } else if (allowed < keep) {
                                keep = allowed
                            }
                        }
                        if (keep > 0) sink(arr, skip * ch, keep, sr, ch)
                    }
                    c.releaseOutputBuffer(oi, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) outputDone = true
                }
            }
        } finally {
            try {
                codec?.stop()
            } catch (e: Exception) {
            }
            try {
                codec?.release()
            } catch (e: Exception) {
            }
            try {
                ex.release()
            } catch (e: Exception) {
            }
        }
    }

    /**
     * Waveform: [buckets] loudest values (0..1) over the whole file plus the overall peak (0..1).
     * Runs on its own thread; progress(0..99) while decoding; a newer call or cancelPeaks() stops the old job (done(null)).
     */
    fun peaks(path: String, buckets: Int, progress: (Int) -> Unit, done: (Map<String, Any>?) -> Unit) {
        val myGen = ++peaksGen
        peakPool.execute {
            try {
                val probe = MediaExtractor()
                var durationUs = 0L
                try {
                    probe.setDataSource(path)
                    for (i in 0 until probe.trackCount) {
                        val f = probe.getTrackFormat(i)
                        if ((f.getString(MediaFormat.KEY_MIME) ?: "").startsWith("audio/")) {
                            if (f.containsKey(MediaFormat.KEY_DURATION)) durationUs = f.getLong(MediaFormat.KEY_DURATION)
                            break
                        }
                    }
                } finally {
                    probe.release()
                }
                val n = buckets.coerceIn(20, 2000)
                val arr = FloatArray(n)
                var peak = 0f
                var index = 0L
                var rate = 44100
                var chans = 2
                var counted = 0L
                var lastPct = -10
                decode(path, 0, 0, { peaksGen != myGen }) { pcm, off, frames, sr, ch ->
                    rate = sr
                    chans = ch
                    val total = if (durationUs > 0) durationUs * sr / 1_000_000L else 0L
                    for (f in 0 until frames) {
                        var m = 0
                        for (c in 0 until ch) {
                            val v = abs(pcm[off + f * ch + c].toInt())
                            if (v > m) m = v
                        }
                        val a = m / 32768f
                        if (a > peak) peak = a
                        val b = if (total > 0) ((index * n) / total).toInt().coerceIn(0, n - 1) else 0
                        if (a > arr[b]) arr[b] = a
                        index++
                    }
                    counted += frames
                    if (total > 0) {
                        val pct = ((index * 100) / total).toInt().coerceIn(0, 99)
                        if (pct >= lastPct + 2) {
                            lastPct = pct
                            progress(pct)
                        }
                    }
                }
                if (peaksGen != myGen) {
                    done(null)
                } else if (durationUs <= 0 && counted > 0) {
                    // no length in the file: only the overall peak is reliable
                    val out = FloatArray(n)
                    out[0] = peak
                    done(mapOf("peaks" to out.map { it.toDouble() }, "peak" to peak.toDouble(), "sampleRate" to rate, "channels" to chans))
                } else {
                    done(mapOf("peaks" to arr.map { it.toDouble() }, "peak" to peak.toDouble(), "sampleRate" to rate, "channels" to chans))
                }
            } catch (e: Throwable) {
                done(null)
            }
        }
    }

    /** One piece of a job: [startMs, endMs) of a file (endMs <= 0 = to the end). */
    class Segment(val path: String, val startMs: Long, val endMs: Long)

    /** A short note about the last finished export for the owner (for example the loudness before and after). */
    @Volatile
    var lastInfo: String? = null

    private class Measurement(val loudness: Double?, val peak: Double)

    /** Output formats this phone can really write: m4a and wav always, flac / opus only when the phone has the encoder (opus: Android 10+). */
    fun availableFormats(): List<String> {
        val out = arrayListOf("m4a", "wav")
        try {
            val infos = MediaCodecList(MediaCodecList.ALL_CODECS).codecInfos
            fun has(mime: String) = infos.any { it.isEncoder && it.supportedTypes.any { t -> t.equals(mime, ignoreCase = true) } }
            if (has("audio/flac")) out.add("flac")
            if (Build.VERSION.SDK_INT >= 29 && has("audio/opus")) out.add("opus")
        } catch (e: Throwable) {
        }
        return out
    }

    /** Cuts [startMs, endMs), applies fades and gain, writes an AAC .m4a. (one segment; kept for the simple editor path) */
    fun export(
        input: String,
        output: String,
        startMs: Long,
        endMs: Long,
        fadeInMs: Long,
        fadeOutMs: Long,
        gainDb: Double,
        bitrate: Int,
        progress: (Int) -> Unit,
        done: (Boolean, String?) -> Unit,
    ) {
        exportSegments(listOf(Segment(input, startMs, endMs)), output, "m4a", bitrate, 0L, fadeInMs, fadeOutMs, gainDb, null, null, null, progress, done)
    }

    /**
     * Joins [segments] one after the other (optionally with [gapMs] of silence between them), applies voice clean-up [fx], an optional
     * background-music [bed] (with ducking), fade in / out and gain over the WHOLE result and writes "m4a" (AAC), "opus", "flac" or "wav".
     * Different sample rates / channel counts are converted to the format of the first piece. With [lufsTarget] the whole job runs twice:
     * the first pass only measures the loudness (ITU-R BS.1770), the second writes the file with the gain that reaches the target
     * (never louder than the loudest peak allows).
     */
    fun exportSegments(
        segments: List<Segment>,
        output: String,
        format: String,
        bitrate: Int,
        gapMs: Long,
        fadeInMs: Long,
        fadeOutMs: Long,
        gainDb: Double,
        fx: Map<String, Any?>?,
        bed: Map<String, Any?>?,
        lufsTarget: Double?,
        progress: (Int) -> Unit,
        done: (Boolean, String?) -> Unit,
    ) {
        pool.execute {
            cancelled = false
            lastInfo = null
            val part = File("$output.part")
            val bedFile = File("$output.bed")
            try {
                if (segments.isEmpty()) throw IllegalStateException("Nothing to save")
                var extra = 1f
                if (lufsTarget != null) {
                    val m = runJob(segments, part, format, bitrate, gapMs, fadeInMs, fadeOutMs, gainDb, 1f, fx, bed, bedFile, true) { p -> progress(p / 2) }
                    val loud = m?.loudness
                    if (m != null && loud != null && m.peak > 0.0) {
                        var g = 10.0.pow((lufsTarget - loud) / 20.0)
                        var limited = false
                        if (m.peak * g > 0.98) {
                            g = 0.98 / m.peak
                            limited = true
                        }
                        g = g.coerceIn(0.1, 10.0)
                        extra = g.toFloat()
                        val after = loud + 20.0 * log10(g)
                        lastInfo = String.format(Locale.US, "Loudness %.1f -> %.1f LUFS%s", loud, after, if (limited) " (the loudest peak limits it)" else "")
                    } else {
                        lastInfo = "Too quiet to measure the loudness: volume left unchanged"
                    }
                    runJob(segments, part, format, bitrate, gapMs, fadeInMs, fadeOutMs, gainDb, extra, fx, bed, bedFile, false) { p -> progress(50 + p / 2) }
                } else {
                    runJob(segments, part, format, bitrate, gapMs, fadeInMs, fadeOutMs, gainDb, 1f, fx, bed, bedFile, false) { p -> progress(p) }
                }
                val target = File(output)
                if (target.exists()) target.delete()
                if (!part.renameTo(target)) {
                    part.copyTo(target, overwrite = true)
                    part.delete()
                }
                progress(100)
                done(true, null)
            } catch (e: Cancelled) {
                part.delete()
                bedFile.delete()
                done(false, "cancelled")
            } catch (e: Throwable) {
                part.delete()
                bedFile.delete()
                done(false, e.message ?: e.javaClass.simpleName)
            }
        }
    }

    private fun makeWriter(format: String, file: File, sr: Int, ch: Int, bitrate: Int): PcmSink = when (format) {
        "wav" -> WavWriter(file.path, sr, ch)
        "flac" -> FlacWriter(file.path, sr, ch)
        "opus" -> MuxWriter(file.path, sr, ch, bitrate, "audio/opus", MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG)
        else -> MuxWriter(file.path, sr, ch, bitrate, MediaFormat.MIMETYPE_AUDIO_AAC, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    }

    /**
     * One full pass over the job. [measure] = true: nothing is written, the loudness and the loudest peak of the result are measured.
     * Order of the processing: voice clean-up -> background music (with ducking) -> fades -> volume (+ loudness gain) -> encoder.
     */
    private fun runJob(
        segments: List<Segment>,
        outFile: File,
        format: String,
        bitrate: Int,
        gapMs: Long,
        fadeInMs: Long,
        fadeOutMs: Long,
        gainDb: Double,
        extraGain: Float,
        fx: Map<String, Any?>?,
        bed: Map<String, Any?>?,
        bedFile: File,
        measure: Boolean,
        progress: (Int) -> Unit,
    ): Measurement? {
        var writer: PcmSink? = null
        var voiceFx: VoiceFx? = null
        var bedReader: BedReader? = null
        var meter: LoudnessMeter? = null
        val bedGain = 10.0.pow(((bed?.get("gainDb") as? Number)?.toDouble() ?: -18.0) / 20.0).toFloat()
        val duckDb = (bed?.get("duckDb") as? Number)?.toDouble() ?: 0.0
        val duckOn = duckDb < 0.0
        val duckTarget = 10.0.pow(duckDb / 20.0).toFloat()
        var duckEnv = 0f
        var duckGain = 1f
        var duckAtk = 0f
        var duckRel = 0f
        var duckFollow = 0f
        try {
            val gain = 10.0.pow(gainDb / 20.0).toFloat() * extraGain
            var written = 0L
            var totalFrames = 0L
            var fadeIn = 0L
            var fadeOut = 0L
            var dstRate = 0
            var dstCh = 0
            var totalMs = 0L
            for (sg in segments) {
                val len = if (sg.endMs > 0) sg.endMs - sg.startMs else durationMsOf(sg.path) - sg.startMs
                totalMs += len.coerceAtLeast(0L)
            }
            totalMs += gapMs * (segments.size - 1)

            // everything that is already clean-up processed: music + ducking, fades, volume, loudness meter, encoder
            fun emitProcessed(pcm: ShortArray, off: Int, n: Int) {
                if (n <= 0) return
                val ch = dstCh
                val bedChunk = bedReader?.read(n)
                val out = ShortArray(n * ch)
                for (f in 0 until n) {
                    val idx = written + f
                    var g = gain
                    if (fadeIn > 0 && idx < fadeIn) g *= idx.toFloat() / fadeIn
                    if (fadeOut > 0) {
                        val left = totalFrames - idx
                        if (left < fadeOut) g *= left.coerceAtLeast(0L).toFloat() / fadeOut
                    }
                    var bedMul = bedGain
                    if (bedChunk != null && duckOn) {
                        // ducking: the music gets quieter while the voice speaks
                        var lvl = 0f
                        for (c in 0 until ch) {
                            val a = abs(pcm[off + f * ch + c].toInt()) / 32768f
                            if (a > lvl) lvl = a
                        }
                        duckEnv = if (lvl > duckEnv) lvl else duckEnv * duckFollow + lvl * (1f - duckFollow)
                        val t = if (duckEnv > 0.0056f) duckTarget else 1f
                        duckGain += (t - duckGain) * (if (t < duckGain) duckAtk else duckRel)
                        bedMul *= duckGain
                    }
                    for (c in 0 until ch) {
                        val raw = pcm[off + f * ch + c].toInt() + (if (bedChunk != null) (bedChunk[f * ch + c] * bedMul).toInt() else 0)
                        out[f * ch + c] = (raw * g).toInt().coerceIn(-32768, 32767).toShort()
                    }
                }
                meter?.add(out, n)
                writer!!.write(out, n)
                written += n
                if (totalFrames > 0) progress(((written * 100) / totalFrames).toInt().coerceIn(0, 99))
            }

            fun emit(pcmIn: ShortArray, offIn: Int, frames: Int) {
                val processed = voiceFx?.process(pcmIn, offIn, frames)
                if (processed != null) emitProcessed(processed, 0, processed.size / dstCh) else emitProcessed(pcmIn, offIn, frames)
            }

            for ((si, sg) in segments.withIndex()) {
                var conv: Converter? = null
                decode(sg.path, sg.startMs * 1000L, if (sg.endMs > 0) sg.endMs * 1000L else 0L) { pcm, off, frames, sr, ch ->
                    if (writer == null) {
                        dstRate = if (format == "opus" || sr > 48000) 48000 else sr
                        dstCh = if (ch > 2) 2 else ch
                        totalFrames = totalMs * dstRate / 1000L
                        fadeIn = fadeInMs * dstRate / 1000L
                        fadeOut = fadeOutMs * dstRate / 1000L
                        writer = if (measure) NullSink() else makeWriter(format, outFile, dstRate, dstCh, bitrate)
                        if (measure) meter = LoudnessMeter(dstRate, dstCh)
                        if (fx != null && fx.isNotEmpty()) voiceFx = VoiceFx(dstRate, dstCh, fx)
                        duckAtk = (1.0 - exp(-1.0 / (0.04 * dstRate))).toFloat()
                        duckRel = (1.0 - exp(-1.0 / (0.5 * dstRate))).toFloat()
                        duckFollow = exp(-1.0 / (0.1 * dstRate)).toFloat()
                        val bedPath = bed?.get("path") as? String
                        if (bedPath != null && bedPath.isNotEmpty()) {
                            // the bed is decoded once into the result's format (max 10 minutes, it loops), then mixed while the main audio is processed
                            if (decodeBedToFile(bedPath, dstRate, dstCh, bedFile)) bedReader = BedReader(bedFile, dstCh)
                        }
                    }
                    if (conv == null) conv = Converter(sr, ch, dstRate, dstCh)
                    val c = conv!!.convert(pcm, off, frames)
                    if (c.second > 0) emit(c.first, 0, c.second)
                }
                if (writer != null && gapMs > 0 && si < segments.size - 1) {
                    val gapFrames = (gapMs * dstRate / 1000L).toInt()
                    var left = gapFrames
                    val block = ShortArray(4096 * dstCh)
                    while (left > 0) {
                        if (cancelled) throw Cancelled()
                        val n = minOf(left, 4096)
                        emit(block, 0, n)
                        left -= n
                    }
                }
            }
            // the noise reducer holds back a short tail: write it too
            val tail = voiceFx?.flush()
            if (tail != null && tail.isNotEmpty()) emitProcessed(tail, 0, tail.size / dstCh)
            val w = writer ?: throw IllegalStateException("There is no audio in the selected part")
            w.finish()
            writer = null
            try {
                bedReader?.close()
            } catch (e: Exception) {
            }
            bedFile.delete()
            return if (measure) Measurement(meter?.integrated(), meter?.peak ?: 0.0) else null
        } catch (e: Throwable) {
            writer?.abort()
            try {
                bedReader?.close()
            } catch (x: Exception) {
            }
            bedFile.delete()
            throw e
        }
    }

    /** Decodes [path] into raw 16-bit PCM (little endian) in the format [dstRate] / [dstCh], at most 10 minutes. false = nothing usable. */
    private fun decodeBedToFile(path: String, dstRate: Int, dstCh: Int, target: File): Boolean {
        val maxFrames = 10L * 60L * dstRate
        var frames = 0L
        var conv: Converter? = null
        val os = BufferedOutputStream(FileOutputStream(target))
        try {
            try {
                decode(path, 0, 0, { cancelled || frames >= maxFrames }) { pcm, off, fr, sr, ch ->
                    if (conv == null) conv = Converter(sr, ch, dstRate, dstCh)
                    val c = conv!!.convert(pcm, off, fr)
                    if (c.second > 0) {
                        val bb = ByteBuffer.allocate(c.second * dstCh * 2).order(ByteOrder.LITTLE_ENDIAN)
                        bb.asShortBuffer().put(c.first, 0, c.second * dstCh)
                        os.write(bb.array())
                        frames += c.second
                    }
                }
            } catch (e: Cancelled) {
                // reaching the 10 minute limit stops the decoder the same way; a real cancel must go on
                if (cancelled) throw e
            }
        } finally {
            os.close()
        }
        return frames > 0
    }

    private fun durationMsOf(path: String): Long {
        val ex = MediaExtractor()
        try {
            ex.setDataSource(path)
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                if ((f.getString(MediaFormat.KEY_MIME) ?: "").startsWith("audio/") && f.containsKey(MediaFormat.KEY_DURATION)) {
                    return f.getLong(MediaFormat.KEY_DURATION) / 1000L
                }
            }
        } catch (e: Exception) {
        } finally {
            try {
                ex.release()
            } catch (e: Exception) {
            }
        }
        return 0L
    }
}

/** Second-order filter section (RBJ cookbook, transposed direct form II). */
private class Biquad(private val b0: Double, private val b1: Double, private val b2: Double, private val a1: Double, private val a2: Double) {
    private var z1 = 0.0
    private var z2 = 0.0

    fun process(x: Double): Double {
        val y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }

    companion object {
        fun highPass(fs: Int, f: Double, q: Double = 0.7071): Biquad {
            val w0 = 2 * PI * f / fs
            val c = cos(w0)
            val alpha = sin(w0) / (2 * q)
            val a0 = 1 + alpha
            return Biquad((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0, -2 * c / a0, (1 - alpha) / a0)
        }

        fun notch(fs: Int, f: Double, q: Double = 30.0): Biquad {
            val w0 = 2 * PI * f / fs
            val c = cos(w0)
            val alpha = sin(w0) / (2 * q)
            val a0 = 1 + alpha
            return Biquad(1 / a0, -2 * c / a0, 1 / a0, -2 * c / a0, (1 - alpha) / a0)
        }

        fun peaking(fs: Int, f: Double, q: Double, gainDb: Double): Biquad {
            val a = 10.0.pow(gainDb / 40.0)
            val w0 = 2 * PI * f / fs
            val c = cos(w0)
            val alpha = sin(w0) / (2 * q)
            val a0 = 1 + alpha / a
            return Biquad((1 + alpha * a) / a0, -2 * c / a0, (1 - alpha * a) / a0, -2 * c / a0, (1 - alpha / a) / a0)
        }

        /** High shelf (used by the loudness meter's K-weighting). */
        fun highShelf(fs: Int, f: Double, q: Double, gainDb: Double): Biquad {
            val a = 10.0.pow(gainDb / 40.0)
            val w0 = 2 * PI * f / fs
            val c = cos(w0)
            val alpha = sin(w0) / (2 * q)
            val sa = sqrt(a)
            val b0 = a * ((a + 1) + (a - 1) * c + 2 * sa * alpha)
            val b1 = -2 * a * ((a - 1) + (a + 1) * c)
            val b2 = a * ((a + 1) + (a - 1) * c - 2 * sa * alpha)
            val a0 = (a + 1) - (a - 1) * c + 2 * sa * alpha
            val a1 = 2 * ((a - 1) - (a + 1) * c)
            val a2 = (a + 1) - (a - 1) * c - 2 * sa * alpha
            return Biquad(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
        }
    }
}

/** 1024-point complex FFT (radix 2, in place). Checked against numpy in the development notes (error 1e-13). */
private object Fft1024 {
    const val N = 1024
    private val cosT = DoubleArray(N / 2) { cos(2 * PI * it / N) }
    private val sinT = DoubleArray(N / 2) { -sin(2 * PI * it / N) }
    private val rev = IntArray(N) {
        var r = 0
        for (b in 0 until 10) r = (r shl 1) or ((it shr b) and 1)
        r
    }

    fun transform(re: DoubleArray, im: DoubleArray, inverse: Boolean) {
        for (i in 0 until N) {
            val j = rev[i]
            if (j > i) {
                val tr = re[i]
                re[i] = re[j]
                re[j] = tr
                val ti = im[i]
                im[i] = im[j]
                im[j] = ti
            }
        }
        var len = 2
        while (len <= N) {
            val half = len / 2
            val step = N / len
            var i = 0
            while (i < N) {
                for (k in 0 until half) {
                    val wr = cosT[k * step]
                    val wi = if (inverse) -sinT[k * step] else sinT[k * step]
                    val ur = re[i + k]
                    val ui = im[i + k]
                    val xr = re[i + k + half]
                    val xi = im[i + k + half]
                    val vr = xr * wr - xi * wi
                    val vi = xr * wi + xi * wr
                    re[i + k] = ur + vr
                    im[i + k] = ui + vi
                    re[i + k + half] = ur - vr
                    im[i + k + half] = ui - vi
                }
                i += len
            }
            len = len shl 1
        }
        if (inverse) {
            for (i in 0 until N) {
                re[i] /= N
                im[i] /= N
            }
        }
    }
}

/**
 * Session 36 (Music phase M6): spectral noise reduction for ONE channel. 1024-sample frames every 512 samples (sqrt-Hann windows,
 * overlap-add = exact reconstruction), the noise floor of every frequency is followed by a "minimum statistics" estimate
 * (it drops at once, rises slowly), each frequency is turned down by a smoothed gain 1 - alpha * noise / level, never below
 * [reductionDb]. The first 512 output samples (pre-roll) are dropped, flush() delivers the tail. Developed and measured in Python
 * first: 5.6 / 9.8 / 16.3 dB less noise in silent parts for light / medium / strong, speech level change under 2 dB.
 */
private class SpectralDenoise(reductionDb: Double, private val alpha: Double) {
    private val n = Fft1024.N
    private val hop = n / 2
    private val floorGain = 10.0.pow(-reductionDb / 20.0)
    private val win = DoubleArray(n) { sqrt(0.5 * (1 - cos(2 * PI * it / n))) }
    private val frame = DoubleArray(n)
    private val acc = DoubleArray(n)
    private val re = DoubleArray(n)
    private val im = DoubleArray(n)
    private val bins = n / 2 + 1
    private val smooth = DoubleArray(bins)
    private val noise = DoubleArray(bins)
    private val gs = DoubleArray(bins) { 1.0 }
    private val pending = DoubleArray(hop)
    private var pendingCount = 0
    private var started = false
    private var primed = false
    private var drop = hop

    /** Feeds samples, returns the samples that are ready (a multiple of 512, possibly none). */
    fun push(x: DoubleArray): DoubleArray {
        val out = DoubleArray(((x.size + pendingCount) / hop) * hop)
        var o = 0
        for (v in x) {
            pending[pendingCount++] = v
            if (pendingCount == hop) {
                o = processFrame(out, o)
                pendingCount = 0
            }
        }
        return if (o == out.size) out else out.copyOf(o)
    }

    /** Feeds silence until everything that was pushed has left the pipeline. */
    fun flush(): DoubleArray {
        val pad = ((hop - pendingCount) % hop) + hop
        return push(DoubleArray(pad))
    }

    private fun processFrame(out: DoubleArray, o0: Int): Int {
        if (primed) {
            System.arraycopy(frame, hop, frame, 0, hop)
        } else {
            java.util.Arrays.fill(frame, 0, hop, 0.0)
            primed = true
        }
        System.arraycopy(pending, 0, frame, hop, hop)
        for (i in 0 until n) {
            re[i] = frame[i] * win[i]
            im[i] = 0.0
        }
        Fft1024.transform(re, im, false)
        for (k in 0 until bins) {
            val mag = hypot(re[k], im[k])
            if (!started) {
                smooth[k] = mag
                noise[k] = mag
            } else {
                smooth[k] = 0.6 * smooth[k] + 0.4 * mag
                noise[k] = if (smooth[k] < noise[k]) smooth[k] else noise[k] + (smooth[k] - noise[k]) * 0.003
            }
            val g = max(floorGain, 1.0 - alpha * (noise[k] * 1.5) / max(mag, 1e-9))
            gs[k] = if (g > gs[k]) g else 0.7 * gs[k] + 0.3 * g
            re[k] *= gs[k]
            im[k] *= gs[k]
        }
        started = true
        for (k in 1 until n / 2) {
            re[n - k] = re[k]
            im[n - k] = -im[k]
        }
        Fft1024.transform(re, im, true)
        for (i in 0 until n) acc[i] += re[i] * win[i]
        var o = o0
        if (drop > 0) {
            drop -= hop // the first block is only the pre-roll
        } else {
            System.arraycopy(acc, 0, out, o, hop)
            o += hop
        }
        System.arraycopy(acc, hop, acc, 0, hop)
        java.util.Arrays.fill(acc, hop, n, 0.0)
        return o
    }
}

/**
 * Offline voice clean-up with classic DSP (no AI, no network). Stages: high-pass (rumble) -> mains-hum notch (50 / 60 Hz + 2nd
 * harmonic) -> de-click (single-sample spikes) -> spectral noise reduction -> noise gate -> speech presence boost -> compressor ->
 * soft limiter. Parameters come from Dart (see VoiceFxPreset / EnhanceSettings). process() may return fewer or more samples than it
 * got (the noise reducer works in blocks); flush() returns the rest at the end.
 */
private class VoiceFx(private val sr: Int, private val ch: Int, private val p: Map<String, Any?>) {
    private fun d(key: String, def: Double): Double = (p[key] as? Number)?.toDouble() ?: def

    private val hp: Array<Biquad>? = d("hpHz", 0.0).let { hz -> if (hz > 0) Array(ch) { Biquad.highPass(sr, hz) } else null }
    private val notch: Array<Array<Biquad>>? = d("humHz", 0.0).let { hz ->
        if (hz > 0 && hz * 2 < sr / 2.0) Array(ch) { arrayOf(Biquad.notch(sr, hz), Biquad.notch(sr, hz * 2)) } else null
    }
    private val eq: Array<Biquad>? = if (p["speechEq"] == true) Array(ch) { Biquad.peaking(sr, 3000.0, 0.9, 3.0) } else null

    private val declickOn = p["declick"] == true
    private val declickT = d("declickT", 0.25)
    private val dc1 = DoubleArray(ch)
    private val dc2 = DoubleArray(ch)
    private var primedFrames = 0L

    private val reduceDb = d("denoiseDb", 0.0)
    private val denoise: Array<SpectralDenoise>? = if (reduceDb > 0) Array(ch) { SpectralDenoise(reduceDb, d("denoiseAlpha", 1.6)) } else null
    private var inCount = 0L
    private var outCount = 0L

    private val gateOn = p.containsKey("gateDb")
    private val gateThresh = 10.0.pow(d("gateDb", -50.0) / 20.0)
    private val gateFloor = 10.0.pow(d("gateRangeDb", -18.0) / 20.0)
    private val holdSamples = (0.10 * sr).toInt()
    private val gateOpenCoef = 1 - exp(-1.0 / (0.005 * sr))
    private val gateCloseCoef = 1 - exp(-1.0 / (0.15 * sr))
    private val envAttack = exp(-1.0 / (0.001 * sr))
    private val envRelease = exp(-1.0 / (0.08 * sr))
    private var gateEnv = 0.0
    private var gateGain = 1.0
    private var hold = 0

    private val compOn = p.containsKey("compThreshDb")
    private val compThresh = d("compThreshDb", -20.0)
    private val compRatio = d("compRatio", 3.0).coerceAtLeast(1.0)
    private val makeup = d("makeupDb", 0.0)
    private val compAttack = exp(-1.0 / (0.010 * sr))
    private val compRelease = exp(-1.0 / (0.150 * sr))
    private var compEnv = 0.0

    private val buf = DoubleArray(ch)

    fun process(pcm: ShortArray, off: Int, frames: Int): ShortArray {
        val a = DoubleArray(frames * ch)
        for (f in 0 until frames) {
            for (c in 0 until ch) {
                var v = pcm[off + f * ch + c] / 32768.0
                if (hp != null) v = hp[c].process(v)
                if (notch != null) {
                    v = notch[c][0].process(v)
                    v = notch[c][1].process(v)
                }
                if (declickOn) {
                    // one-sample delay: the middle one of three samples is replaced when it is an isolated spike
                    val prev1 = dc1[c]
                    val prev2 = dc2[c]
                    var mid = prev1
                    if (primedFrames >= 2) {
                        val up = mid - prev2
                        val dn = mid - v
                        if (abs(up) > declickT && abs(dn) > declickT && up * dn > 0) mid = (prev2 + v) / 2
                    }
                    dc2[c] = mid
                    dc1[c] = v
                    v = mid
                }
                a[f * ch + c] = v
            }
            primedFrames++
        }
        val m = if (denoise != null) denoiseBlock(a, frames) else a
        return finishStage(m)
    }

    private fun denoiseBlock(a: DoubleArray, frames: Int): DoubleArray {
        val dn = denoise!!
        inCount += frames
        val chOut = Array(ch) { c -> dn[c].push(DoubleArray(frames) { a[it * ch + c] }) }
        val produced = chOut[0].size
        outCount += produced
        val m = DoubleArray(produced * ch)
        for (f in 0 until produced) for (c in 0 until ch) m[f * ch + c] = chOut[c][f]
        return m
    }

    /** The tail the noise reducer held back (null when there is none). */
    fun flush(): ShortArray? {
        val dn = denoise ?: return null
        val remaining = (inCount - outCount).toInt()
        if (remaining <= 0) return null
        val chOut = Array(ch) { c -> dn[c].flush() }
        val n = minOf(remaining, chOut[0].size)
        if (n <= 0) return null
        val m = DoubleArray(n * ch) { chOut[it % ch][it / ch] }
        outCount += n
        return finishStage(m)
    }

    /** Noise gate, speech boost, compressor and soft limiter on interleaved samples (-1..1). */
    private fun finishStage(m: DoubleArray): ShortArray {
        val frames = m.size / ch
        val out = ShortArray(frames * ch)
        for (f in 0 until frames) {
            var level = 0.0
            for (c in 0 until ch) {
                buf[c] = m[f * ch + c]
                val x = abs(buf[c])
                if (x > level) level = x
            }
            if (gateOn) {
                gateEnv = if (level > gateEnv) envAttack * gateEnv + (1 - envAttack) * level else envRelease * gateEnv + (1 - envRelease) * level
                if (gateEnv >= gateThresh) hold = holdSamples else if (hold > 0) hold--
                val target = if (hold > 0) 1.0 else gateFloor
                gateGain += (target - gateGain) * (if (target > gateGain) gateOpenCoef else gateCloseCoef)
            }
            var postLevel = 0.0
            for (c in 0 until ch) {
                var v = buf[c] * gateGain
                if (eq != null) v = eq[c].process(v)
                buf[c] = v
                val x = abs(v)
                if (x > postLevel) postLevel = x
            }
            var gain = 1.0
            if (compOn) {
                compEnv = if (postLevel > compEnv) compAttack * compEnv + (1 - compAttack) * postLevel else compRelease * compEnv + (1 - compRelease) * postLevel
                val db = 20 * log10(max(compEnv, 1e-6))
                val over = db - compThresh
                val reduction = if (over > 0) over * (1 - 1 / compRatio) else 0.0
                gain = 10.0.pow((makeup - reduction) / 20.0)
            }
            for (c in 0 until ch) {
                var v = buf[c] * gain
                // soft limiter: smooth above 0.9, never over 1.0
                val x = abs(v)
                if (x > 0.9) v = (if (v < 0) -1.0 else 1.0) * (0.9 + 0.1 * tanh((x - 0.9) / 0.1))
                out[f * ch + c] = (v * 32767.0).toInt().coerceIn(-32768, 32767).toShort()
            }
        }
        return out
    }
}

/**
 * Integrated loudness (ITU-R BS.1770-4): K-weighting (high shelf + high-pass), 400 ms blocks every 100 ms, absolute gate -70 LUFS,
 * relative gate -10 LU. Measured against a Python reference (1 kHz sine: within 0.3 LU). [peak] = loudest sample (0..1).
 */
private class LoudnessMeter(sr: Int, private val ch: Int) {
    private val shelf = Array(ch) { Biquad.highShelf(sr, 1681.9744509555319, 0.7071752369554196, 3.999843853973347) }
    private val hpf = Array(ch) { Biquad.highPass(sr, 38.13547087613982, 0.5003270373238773) }
    private val sub = Math.round(sr * 0.1).toInt()
    private var acc = 0.0
    private var cnt = 0
    private val subs = ArrayList<Double>()
    var peak = 0.0
        private set

    fun add(pcm: ShortArray, frames: Int) {
        for (f in 0 until frames) {
            var tot = 0.0
            for (c in 0 until ch) {
                val v = pcm[f * ch + c] / 32768.0
                val a = abs(v)
                if (a > peak) peak = a
                val y = hpf[c].process(shelf[c].process(v))
                tot += y * y
            }
            acc += tot
            cnt++
            if (cnt == sub) {
                subs.add(acc / cnt)
                acc = 0.0
                cnt = 0
            }
        }
    }

    /** LUFS of the whole job, or null when it is too short or silent. */
    fun integrated(): Double? {
        if (subs.size < 4) return null
        val blocks = DoubleArray(subs.size - 3) { (subs[it] + subs[it + 1] + subs[it + 2] + subs[it + 3]) / 4.0 }
        fun lufs(ms: Double) = -0.691 + 10.0 * log10(ms)
        val g1 = blocks.filter { it > 0.0 && lufs(it) > -70.0 }
        if (g1.isEmpty()) return null
        val rel = lufs(g1.average()) - 10.0
        val g2 = g1.filter { lufs(it) > rel }
        if (g2.isEmpty()) return null
        return lufs(g2.average())
    }
}

/** Reads the decoded background music again and again (loops at the end). */
private class BedReader(file: File, private val ch: Int) {
    private val raf = RandomAccessFile(file, "r")
    private val len = raf.length()

    fun read(frames: Int): ShortArray {
        val n = frames * ch
        val out = ShortArray(n)
        if (len <= 0L) return out
        val bytes = ByteArray(n * 2)
        var got = 0
        while (got < bytes.size) {
            val r = raf.read(bytes, got, bytes.size - got)
            if (r <= 0) {
                raf.seek(0)
            } else {
                got += r
            }
        }
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(out)
        return out
    }

    fun close() {
        raf.close()
    }
}


/** Where the finished PCM goes: a file writer (AAC / Opus / FLAC / WAV) or a null sink for the loudness measuring pass. */
private interface PcmSink {
    fun write(pcm: ShortArray, frames: Int)

    fun finish()

    fun abort()
}

/** Measuring pass: the audio is thrown away. */
private class NullSink : PcmSink {
    override fun write(pcm: ShortArray, frames: Int) {
        if (AudioEditor.cancelled) throw AudioEditor.Cancelled()
    }

    override fun finish() {}

    override fun abort() {}
}

/** A MediaCodec audio encoder fed with 16-bit PCM; subclasses decide where the encoded data goes. */
private abstract class EncoderWriter(val sampleRate: Int, val channels: Int, mime: String, configure: (MediaFormat) -> Unit) : PcmSink {
    private val codec: MediaCodec
    private val info = MediaCodec.BufferInfo()
    private var framesIn = 0L

    init {
        val fmt = MediaFormat.createAudioFormat(mime, sampleRate, channels)
        configure(fmt)
        codec = MediaCodec.createEncoderByType(mime)
        codec.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
    }

    /** The encoder told its real output format (needed by a muxer, or carries the FLAC header). */
    abstract fun onFormat(format: MediaFormat)

    /** One piece of encoded data (flags may contain BUFFER_FLAG_CODEC_CONFIG). */
    abstract fun onData(data: ByteBuffer, info: MediaCodec.BufferInfo)

    /** Close the output; [success] = false when the job was cancelled or failed. May throw to report a bad result. */
    abstract fun closeOutput(success: Boolean)

    override fun write(pcm: ShortArray, frames: Int) {
        val total = frames * channels
        var pos = 0
        while (pos < total) {
            if (AudioEditor.cancelled) throw AudioEditor.Cancelled()
            val ii = codec.dequeueInputBuffer(10000)
            if (ii >= 0) {
                val buf = codec.getInputBuffer(ii)!!
                buf.clear()
                var n = minOf(total - pos, buf.capacity() / 2)
                n -= n % channels
                if (n <= 0) n = channels
                buf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().put(pcm, pos, n)
                val pts = framesIn * 1_000_000L / sampleRate
                codec.queueInputBuffer(ii, 0, n * 2, pts, 0)
                framesIn += n / channels
                pos += n
            }
            drain(false)
        }
    }

    override fun finish() {
        var sent = false
        while (!sent) {
            if (AudioEditor.cancelled) throw AudioEditor.Cancelled()
            val ii = codec.dequeueInputBuffer(10000)
            if (ii >= 0) {
                codec.queueInputBuffer(ii, 0, 0, framesIn * 1_000_000L / sampleRate, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                sent = true
            } else {
                drain(false)
            }
        }
        drain(true)
        try {
            codec.stop()
        } catch (e: Exception) {
        }
        codec.release()
        closeOutput(true)
    }

    override fun abort() {
        try {
            codec.stop()
        } catch (e: Exception) {
        }
        try {
            codec.release()
        } catch (e: Exception) {
        }
        try {
            closeOutput(false)
        } catch (e: Exception) {
        }
    }

    private fun drain(untilEnd: Boolean) {
        while (true) {
            if (AudioEditor.cancelled) throw AudioEditor.Cancelled()
            val oi = codec.dequeueOutputBuffer(info, if (untilEnd) 10000 else 0)
            if (oi == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!untilEnd) return
            } else if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                onFormat(codec.outputFormat)
            } else if (oi >= 0) {
                val out = codec.getOutputBuffer(oi)!!
                if (info.size > 0) onData(out, info)
                codec.releaseOutputBuffer(oi, false)
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
            }
        }
    }
}

/** AAC-LC in an .m4a (MPEG-4) or Opus in an Ogg file, written through MediaMuxer. */
private class MuxWriter(path: String, sr: Int, ch: Int, bitrate: Int, mime: String, muxFormat: Int) : EncoderWriter(sr, ch, mime, { fmt ->
    fmt.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
    if (mime == MediaFormat.MIMETYPE_AUDIO_AAC) {
        fmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 65536)
    }
}) {
    private val muxer = MediaMuxer(path, muxFormat)
    private var track = -1
    private var started = false

    override fun onFormat(format: MediaFormat) {
        track = muxer.addTrack(format)
        muxer.start()
        started = true
    }

    override fun onData(data: ByteBuffer, info: MediaCodec.BufferInfo) {
        if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) return
        if (started) {
            data.position(info.offset)
            data.limit(info.offset + info.size)
            muxer.writeSampleData(track, data, info)
        }
    }

    override fun closeOutput(success: Boolean) {
        try {
            if (started) muxer.stop()
        } catch (e: Exception) {
        }
        try {
            muxer.release()
        } catch (e: Exception) {
        }
    }
}

/** FLAC: the phone's FLAC encoder gives the file header ("fLaC" + STREAMINFO) and then the frames; they are written one after the other. */
private class FlacWriter(path: String, sr: Int, ch: Int) : EncoderWriter(sr, ch, "audio/flac", { fmt ->
    try {
        fmt.setInteger(MediaFormat.KEY_FLAC_COMPRESSION_LEVEL, 5)
    } catch (e: Exception) {
    }
}) {
    private val os = BufferedOutputStream(FileOutputStream(path))
    private var headerDone = false

    private fun writeHeader(b: ByteArray) {
        val magic = b.size >= 4 && b[0] == 'f'.code.toByte() && b[1] == 'L'.code.toByte() && b[2] == 'a'.code.toByte() && b[3] == 'C'.code.toByte()
        if (!magic) os.write("fLaC".toByteArray())
        os.write(b)
        headerDone = true
    }

    override fun onFormat(format: MediaFormat) {
        if (!headerDone) {
            val csd = format.getByteBuffer("csd-0")
            if (csd != null) {
                val b = ByteArray(csd.remaining())
                csd.duplicate().get(b)
                if (b.isNotEmpty()) writeHeader(b)
            }
        }
    }

    override fun onData(data: ByteBuffer, info: MediaCodec.BufferInfo) {
        val bytes = ByteArray(info.size)
        data.position(info.offset)
        data.limit(info.offset + info.size)
        data.get(bytes)
        if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
            if (!headerDone) writeHeader(bytes)
        } else {
            os.write(bytes)
        }
    }

    override fun closeOutput(success: Boolean) {
        try {
            os.close()
        } catch (e: Exception) {
        }
        if (success && !headerDone) throw IllegalStateException("This phone's FLAC encoder gave no file header")
    }
}

/** Converts decoded PCM to the channel count and sample rate of the result (channel mix + linear resampling, keeps state between chunks). */
private class Converter(val srcRate: Int, val srcCh: Int, val dstRate: Int, val dstCh: Int) {
    private val ratio = srcRate.toDouble() / dstRate
    private var pos = 1.0
    private var started = false
    private val prev = ShortArray(dstCh)

    /** Returns (pcm, frames) in the destination format. */
    fun convert(pcm: ShortArray, off: Int, frames: Int): Pair<ShortArray, Int> {
        // 1) channel mix
        val mixed: ShortArray
        if (srcCh == dstCh) {
            mixed = if (off == 0 && pcm.size == frames * srcCh) pcm else pcm.copyOfRange(off, off + frames * srcCh)
        } else {
            mixed = ShortArray(frames * dstCh)
            for (f in 0 until frames) {
                val b = off + f * srcCh
                if (dstCh == 1) {
                    var sum = 0
                    for (c in 0 until srcCh) sum += pcm[b + c].toInt()
                    mixed[f] = (sum / srcCh).toShort()
                } else {
                    val l = pcm[b]
                    val r = if (srcCh >= 2) pcm[b + 1] else pcm[b]
                    mixed[f * 2] = l
                    mixed[f * 2 + 1] = r
                }
            }
        }
        if (srcRate == dstRate) return Pair(mixed, frames)
        if (frames == 0) return Pair(mixed, 0)
        // 2) resample (virtual buffer: index 0 = last frame of the previous chunk, index k = frame k-1 of this chunk)
        if (!started) {
            for (c in 0 until dstCh) prev[c] = mixed[c]
            started = true
        }
        val cap = ((frames + 1) / ratio).toInt() + 4
        val out = ShortArray(cap * dstCh)
        var o = 0
        val n = frames
        while (true) {
            val i0 = pos.toInt()
            if (i0 + 1 > n || o >= cap) break
            val frac = (pos - i0).toFloat()
            for (c in 0 until dstCh) {
                val a = if (i0 == 0) prev[c].toInt() else mixed[(i0 - 1) * dstCh + c].toInt()
                val b = mixed[i0 * dstCh + c].toInt()
                out[o * dstCh + c] = (a + (b - a) * frac).toInt().coerceIn(-32768, 32767).toShort()
            }
            o++
            pos += ratio
        }
        for (c in 0 until dstCh) prev[c] = mixed[(n - 1) * dstCh + c]
        pos -= n
        return Pair(out, o)
    }
}


/** 16-bit PCM WAV writer (44-byte header, sizes written when finished). */
private class WavWriter(path: String, val sampleRate: Int, val channels: Int) : PcmSink {
    private val file = java.io.RandomAccessFile(path, "rw")
    private var bytes = 0L

    init {
        file.setLength(0)
        file.write(ByteArray(44))
    }

    override fun write(pcm: ShortArray, frames: Int) {
        if (AudioEditor.cancelled) throw AudioEditor.Cancelled()
        val n = frames * channels
        val bb = java.nio.ByteBuffer.allocate(n * 2).order(ByteOrder.LITTLE_ENDIAN)
        bb.asShortBuffer().put(pcm, 0, n)
        file.write(bb.array(), 0, n * 2)
        bytes += n * 2L
    }

    override fun finish() {
        val h = java.nio.ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        h.put("RIFF".toByteArray())
        h.putInt((36 + bytes).toInt())
        h.put("WAVE".toByteArray())
        h.put("fmt ".toByteArray())
        h.putInt(16)
        h.putShort(1)
        h.putShort(channels.toShort())
        h.putInt(sampleRate)
        h.putInt(sampleRate * channels * 2)
        h.putShort((channels * 2).toShort())
        h.putShort(16)
        h.put("data".toByteArray())
        h.putInt(bytes.toInt())
        file.seek(0)
        file.write(h.array())
        file.close()
    }

    override fun abort() {
        try {
            file.close()
        } catch (e: Exception) {
        }
    }
}

