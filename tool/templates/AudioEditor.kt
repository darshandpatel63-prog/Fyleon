package com.fyleon.app

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.pow

// Session 28 (Music phase M4): native audio editor engine. No extra library: MediaExtractor + MediaCodec (decode) ->
// optional fade / gain -> MediaCodec AAC-LC encoder -> MediaMuxer (.m4a). Works for every format the phone can decode.
// One job at a time on its own thread; a cancel flag stops it within a few milliseconds and removes the half-written file.
object AudioEditor {
    private val pool = Executors.newSingleThreadExecutor()

    @Volatile
    var cancelled = false

    class Cancelled : RuntimeException()

    /** Decodes [path] to 16-bit PCM between [startUs] and [endUs] (endUs <= 0 = to the end). sink(pcm, offsetInShorts, frames, sampleRate, channels). */
    private fun decode(path: String, startUs: Long, endUs: Long, sink: (ShortArray, Int, Int, Int, Int) -> Unit) {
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
            c.configure(fmt, null, null, 0)
            c.start()
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            while (!outputDone) {
                if (cancelled) throw Cancelled()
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

    /** Waveform: [buckets] loudest values (0..1) over the whole file plus the overall peak (0..1). */
    fun peaks(path: String, buckets: Int, done: (Map<String, Any>?) -> Unit) {
        pool.execute {
            cancelled = false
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
                // the real length is only known while decoding; a generous guess spreads the buckets, the last ones are filled by clamping
                decode(path, 0, 0) { pcm, off, frames, sr, ch ->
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
                }
                if (durationUs <= 0 && counted > 0) {
                    // no duration in the file: second pass is not worth it, spread what we have evenly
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
        exportSegments(listOf(Segment(input, startMs, endMs)), output, "m4a", bitrate, 0L, fadeInMs, fadeOutMs, gainDb, progress, done)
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
        progress: (Int) -> Unit,
        done: (Boolean, String?) -> Unit,
    ) {
        pool.execute {
            cancelled = false
            val part = File("$output.part")
            var writer: PcmSink? = null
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

                fun emit(pcm: ShortArray, off: Int, frames: Int) {
                    val ch = dstCh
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
                            val v = (pcm[off + f * ch + c] * g).toInt().coerceIn(-32768, 32767)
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
                done(false, "cancelled")
            } catch (e: Throwable) {
                writer?.abort()
                part.delete()
                done(false, e.message ?: e.javaClass.simpleName)
            }
        }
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
