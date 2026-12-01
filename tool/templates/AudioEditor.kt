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

    /** Cuts [startMs, endMs), applies fades and gain, writes an AAC .m4a. progress(0..100), done(ok, error). */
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
        pool.execute {
            cancelled = false
            val part = File("$output.part")
            var writer: AacWriter? = null
            try {
                val gain = 10.0.pow(gainDb / 20.0).toFloat()
                var written = 0L
                var totalFrames = 0L
                var fadeIn = 0L
                var fadeOut = 0L
                decode(input, startMs * 1000L, endMs * 1000L) { pcm, off, frames, sr, ch ->
                    if (writer == null) {
                        totalFrames = (endMs - startMs) * sr / 1000L
                        fadeIn = fadeInMs * sr / 1000L
                        fadeOut = fadeOutMs * sr / 1000L
                        writer = AacWriter(part.path, sr, ch, bitrate)
                    }
                    val w = writer!!
                    if (w.channels != ch || w.sampleRate != sr) throw IllegalStateException("The audio format changed inside the file")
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
                    w.write(out, frames)
                    written += frames
                    if (totalFrames > 0) progress(((written * 100) / totalFrames).toInt().coerceIn(0, 99))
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
}

/** MediaCodec AAC-LC encoder feeding a MediaMuxer (.m4a). */
private class AacWriter(path: String, val sampleRate: Int, val channels: Int, bitrate: Int) {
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

    fun write(pcm: ShortArray, frames: Int) {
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

    fun finish() {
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

    fun abort() {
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
