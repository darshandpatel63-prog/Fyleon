package com.fyleon.app

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.tanh

// Session 28 (Music phase M4): native audio editor engine. No extra library: MediaExtractor + MediaCodec (decode) ->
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
        exportSegments(listOf(Segment(input, startMs, endMs)), output, "m4a", bitrate, 0L, fadeInMs, fadeOutMs, gainDb, null, null, progress, done)
    }

    /**
     * Session 31: joins [segments] one after the other (optionally with [gapMs] of silence between them), applies fade in / out and gain
     * over the WHOLE result and writes it as "m4a" (AAC) or "wav" (16-bit PCM). Different sample rates / channel counts are converted
     * to the format of the first piece (mono <-> stereo, linear resampling). Used for trim, cut-out, split, merge and "extract audio".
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
        progress: (Int) -> Unit,
        done: (Boolean, String?) -> Unit,
    ) {
        pool.execute {
            cancelled = false
            val part = File("$output.part")
            var writer: PcmSink? = null
            var voiceFx: VoiceFx? = null
            var bedReader: BedReader? = null
            val bedGain = 10.0.pow(((bed?.get("gainDb") as? Number)?.toDouble() ?: -18.0) / 20.0).toFloat()
            val bedFile = File("$output.bed")
            try {
                if (segments.isEmpty()) throw IllegalStateException("Nothing to save")
                val gain = 10.0.pow(gainDb / 20.0).toFloat()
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

                fun emit(pcmIn: ShortArray, offIn: Int, frames: Int) {
                    val ch = dstCh
                    // voice clean-up first (filters, gate, speech EQ, compressor, limiter), then fades and volume
                    val processed = voiceFx?.process(pcmIn, offIn, frames)
                    val pcm = processed ?: pcmIn
                    val off = if (processed != null) 0 else offIn
                    // background music: read the same number of frames from the (looping) bed and add it quietly
                    val bedChunk = bedReader?.read(frames)
                    val out = ShortArray(frames * ch)
                    for (f in 0 until frames) {
                        val idx = written + f
                        var g = gain
                        if (fadeIn > 0 && idx < fadeIn) g *= idx.toFloat() / fadeIn
                        if (fadeOut > 0) {
                            val left = totalFrames - idx
                            if (left < fadeOut) g *= left.coerceAtLeast(0L).toFloat() / fadeOut
                        }
                        for (c in 0 until ch) {
                            val raw = pcm[off + f * ch + c].toInt() + (if (bedChunk != null) (bedChunk[f * ch + c] * bedGain).toInt() else 0)
                            val v = (raw * g).toInt().coerceIn(-32768, 32767)
                            out[f * ch + c] = v.toShort()
                        }
                    }
                    writer!!.write(out, frames)
                    written += frames
                    if (totalFrames > 0) progress(((written * 100) / totalFrames).toInt().coerceIn(0, 99))
                }

                for ((si, sg) in segments.withIndex()) {
                    var conv: Converter? = null
                    decode(sg.path, sg.startMs * 1000L, if (sg.endMs > 0) sg.endMs * 1000L else 0L) { pcm, off, frames, sr, ch ->
                        if (writer == null) {
                            dstRate = sr
                            dstCh = if (ch > 2) 2 else ch
                            totalFrames = totalMs * dstRate / 1000L
                            fadeIn = fadeInMs * dstRate / 1000L
                            fadeOut = fadeOutMs * dstRate / 1000L
                            writer = if (format == "wav") WavWriter(part.path, dstRate, dstCh) else AacWriter(part.path, dstRate, dstCh, bitrate)
                            if (fx != null && fx.isNotEmpty()) voiceFx = VoiceFx(dstRate, dstCh, fx)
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
                val w = writer ?: throw IllegalStateException("There is no audio in the selected part")
                w.finish()
                writer = null
                try {
                    bedReader?.close()
                } catch (e: Exception) {
                }
                bedFile.delete()
                val target = File(output)
                if (target.exists()) target.delete()
                if (!part.renameTo(target)) {
                    part.copyTo(target, overwrite = true)
                    part.delete()
                }
                progress(100)
                done(true, null)
            } catch (e: Cancelled) {
                writer?.abort()
                part.delete()
                try {
                    bedReader?.close()
                } catch (x: Exception) {
                }
                bedFile.delete()
                done(false, "cancelled")
            } catch (e: Throwable) {
                writer?.abort()
                part.delete()
                try {
                    bedReader?.close()
                } catch (x: Exception) {
                }
                bedFile.delete()
                done(false, e.message ?: e.javaClass.simpleName)
            }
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
    }
}

/**
 * Session 33 (Music phase M6): offline voice clean-up with classic DSP (no AI, no network):
 * high-pass (rumble), mains-hum notch (50 / 60 Hz + 2nd harmonic), noise gate (quiet hiss between words), speech presence boost,
 * compressor (even loudness) and a soft limiter (no clipping). Parameters come from Dart (see VoiceFxPreset).
 */
private class VoiceFx(private val sr: Int, private val ch: Int, private val p: Map<String, Any?>) {
    private fun d(key: String, def: Double): Double = (p[key] as? Number)?.toDouble() ?: def

    private val hp: Array<Biquad>? = d("hpHz", 0.0).let { hz -> if (hz > 0) Array(ch) { Biquad.highPass(sr, hz) } else null }
    private val notch: Array<Array<Biquad>>? = d("humHz", 0.0).let { hz ->
        if (hz > 0 && hz * 2 < sr / 2.0) Array(ch) { arrayOf(Biquad.notch(sr, hz), Biquad.notch(sr, hz * 2)) } else null
    }
    private val eq: Array<Biquad>? = if (p["speechEq"] == true) Array(ch) { Biquad.peaking(sr, 3000.0, 0.9, 3.0) } else null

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
        val out = ShortArray(frames * ch)
        for (f in 0 until frames) {
            var level = 0.0
            for (c in 0 until ch) {
                var v = pcm[off + f * ch + c] / 32768.0
                if (hp != null) v = hp[c].process(v)
                if (notch != null) {
                    v = notch[c][0].process(v)
                    v = notch[c][1].process(v)
                }
                buf[c] = v
                val a = abs(v)
                if (a > level) level = a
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
                val a = abs(v)
                if (a > postLevel) postLevel = a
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
                val a = abs(v)
                if (a > 0.9) v = (if (v < 0) -1.0 else 1.0) * (0.9 + 0.1 * tanh((a - 0.9) / 0.1))
                out[f * ch + c] = (v * 32767.0).toInt().coerceIn(-32768, 32767).toShort()
            }
        }
        return out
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

/** Where the finished PCM goes: an AAC .m4a or a WAV file. */
private interface PcmSink {
    fun write(pcm: ShortArray, frames: Int)

    fun finish()

    fun abort()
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

/** MediaCodec AAC-LC encoder feeding a MediaMuxer (.m4a). */
private class AacWriter(path: String, val sampleRate: Int, val channels: Int, bitrate: Int) : PcmSink {
    private val codec: MediaCodec
    private val muxer: MediaMuxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private var track = -1
    private var muxStarted = false
    private val info = MediaCodec.BufferInfo()
    private var framesIn = 0L

    init {
        val fmt = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, channels)
        fmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        fmt.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
        fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 65536)
        codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        codec.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
    }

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
        if (muxStarted) muxer.stop()
        muxer.release()
    }

    private fun drain(untilEnd: Boolean) {
        while (true) {
            if (AudioEditor.cancelled) throw AudioEditor.Cancelled()
            val oi = codec.dequeueOutputBuffer(info, if (untilEnd) 10000 else 0)
            if (oi == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!untilEnd) return
            } else if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(codec.outputFormat)
                muxer.start()
                muxStarted = true
            } else if (oi >= 0) {
                val out = codec.getOutputBuffer(oi)!!
                if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) info.size = 0
                if (info.size > 0 && muxStarted) {
                    out.position(info.offset)
                    out.limit(info.offset + info.size)
                    muxer.writeSampleData(track, out, info)
                }
                codec.releaseOutputBuffer(oi, false)
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
            }
        }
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
            if (muxStarted) muxer.stop()
        } catch (e: Exception) {
        }
        try {
            muxer.release()
        } catch (e: Exception) {
        }
    }
}
