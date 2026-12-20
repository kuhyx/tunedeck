package com.kuhy.tunedeck

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Process
import android.util.Log
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The core's `shrink` hook (shrink.py): re-encodes a download to Opus at the bitrate the core
 * chose, so it fits under 10 MB. Platform codecs only (no ffmpeg on Android): MediaExtractor +
 * the decoder, downmix to [channels], a windowed-sinc resample to [sampleRate], the Opus encoder
 * (CBR, complexity 10), then [Mp4OpusWriter]. About 14x realtime on a Pixel 6a (the AAC decoder
 * is most of it); runs at background priority on the core's shrink thread.
 */
object AudioShrink {
    private const val TAG = "tunedeck"
    private const val OPUS = "audio/opus"

    /** True when [dst] holds the encoded file; never throws. */
    @JvmStatic
    fun run(src: String, dst: String, bitrate: Int, sampleRate: Int, channels: Int): Boolean {
        val priority = Process.getThreadPriority(Process.myTid())
        Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
        ShrinkService.hold() // else Android freezes the app mid-file once it leaves the screen
        return try {
            transcode(src, File(dst), bitrate, sampleRate, channels)
            true
        } catch (e: Throwable) {
            Log.w(TAG, "shrink $src failed", e)
            File(dst).delete()
            false
        } finally {
            File("$dst.mdat").delete()
            ShrinkService.release()
            Process.setThreadPriority(priority)
        }
    }

    /** The 19-byte OpusHead inside Android's csd-0 ("AOPUSHDR" + length + OpusHead + ...). */
    private fun opusHead(all: ByteArray): ByteArray? {
        for (i in 0..all.size - 19) {
            if (all[i] == 'O'.code.toByte() && all[i + 1] == 'p'.code.toByte() &&
                all[i + 4] == 'H'.code.toByte() && all[i + 7] == 'd'.code.toByte()
            ) return all.copyOfRange(i, i + 19)
        }
        return null
    }

    private fun audioTrack(ex: MediaExtractor): Int =
        (0 until ex.trackCount).firstOrNull {
            ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
        } ?: error("no audio track")

    private fun transcode(src: String, out: File, bitrate: Int, outRate: Int, wantChannels: Int) {
        val ex = MediaExtractor().apply { setDataSource(src) }
        val track = audioTrack(ex)
        ex.selectTrack(track)
        val inFormat = ex.getTrackFormat(track)
        var srcRate = inFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var srcChannels = inFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val outChannels = wantChannels.coerceIn(1, 2).coerceAtMost(srcChannels)
        val dec = MediaCodec.createDecoderByType(inFormat.getString(MediaFormat.KEY_MIME)!!)
        val enc = MediaCodec.createEncoderByType(OPUS)
        val payload = File(out.path + ".mdat")
        try {
            dec.configure(inFormat, null, null, 0)
            dec.start()
            val encFormat = MediaFormat.createAudioFormat(OPUS, outRate, outChannels).apply {
                setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                setInteger(MediaFormat.KEY_COMPLEXITY, 10)
                setInteger(MediaFormat.KEY_BITRATE_MODE, 2) // CBR: one packet size, a tiny stsz
            }
            enc.configure(encFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            enc.start()
            var sizes = IntArray(4096)
            var count = 0
            val pts = LongArray(2)
            var head: ByteArray? = null
            var resampler = Resampler(srcRate, outRate, outChannels)
            var isFloat = false
            var pending = ShortArray(16384)
            var pendLen = 0 // interleaved shorts
            var fed = 0L // frames handed to the encoder
            var inDone = false
            var decDone = false
            var eosQueued = false
            var encDone = false
            val info = MediaCodec.BufferInfo()
            var scratch = ByteArray(4096)
            BufferedOutputStream(FileOutputStream(payload), 1 shl 16).use { sink ->
                while (!encDone) {
                    var busy = false
                    while (!inDone) {
                        val i = dec.dequeueInputBuffer(0)
                        if (i < 0) break
                        busy = true
                        val read = ex.readSampleData(dec.getInputBuffer(i)!!, 0)
                        if (read < 0) {
                            dec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inDone = true
                        } else {
                            dec.queueInputBuffer(i, 0, read, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                    while (!decDone && pendLen < 16384) {
                        val o = dec.dequeueOutputBuffer(info, 0)
                        if (o == MediaCodec.INFO_TRY_AGAIN_LATER) break
                        busy = true
                        if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                            val f = dec.outputFormat
                            srcChannels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                            isFloat = f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                                f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                            val rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                            if (rate != srcRate) {
                                srcRate = rate
                                resampler = Resampler(srcRate, outRate, outChannels)
                            }
                        } else if (o >= 0) {
                            val b = dec.getOutputBuffer(o)!!.order(ByteOrder.nativeOrder())
                            b.position(info.offset)
                            b.limit(info.offset + info.size)
                            resampler.push(b, srcChannels, isFloat)
                            val eos = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                            if (eos) {
                                resampler.finish()
                                decDone = true
                            }
                            dec.releaseOutputBuffer(o, false)
                            if (pending.size < pendLen + resampler.available()) {
                                pending = pending.copyOf((pendLen + resampler.available()) * 2)
                            }
                            pendLen += resampler.drain(pending, pendLen)
                        }
                    }
                    while (!eosQueued && (pendLen > 0 || decDone)) {
                        val i = enc.dequeueInputBuffer(0)
                        if (i < 0) break
                        busy = true
                        val b = enc.getInputBuffer(i)!!.order(ByteOrder.nativeOrder())
                        val take = minOf(pendLen, b.remaining() / 2 / outChannels * outChannels)
                        b.asShortBuffer().put(pending, 0, take)
                        System.arraycopy(pending, take, pending, 0, pendLen - take)
                        pendLen -= take
                        val eos = decDone && pendLen == 0
                        val time = fed * 1_000_000L / outRate
                        fed += take / outChannels
                        enc.queueInputBuffer(i, 0, take * 2, time, if (eos) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                        eosQueued = eos
                    }
                    while (true) {
                        val o = enc.dequeueOutputBuffer(info, if (busy) 0 else 2000)
                        if (o == MediaCodec.INFO_TRY_AGAIN_LATER) break
                        busy = true
                        if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                            enc.outputFormat.getByteBuffer("csd-0")?.let { head = head ?: opusHead(bytesOf(it)) }
                            continue
                        }
                        if (o < 0) continue
                        val b = enc.getOutputBuffer(o)!!
                        if (scratch.size < info.size) scratch = ByteArray(info.size)
                        b.position(info.offset)
                        b.get(scratch, 0, info.size)
                        if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                            head = head ?: opusHead(scratch.copyOf(info.size))
                        } else if (info.size > 0) {
                            sink.write(scratch, 0, info.size)
                            if (count == sizes.size) sizes = sizes.copyOf(count * 2)
                            if (count < 2) pts[count] = info.presentationTimeUs
                            sizes[count++] = info.size
                        }
                        enc.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            encDone = true
                            break
                        }
                    }
                }
            }
            check(count > 0) { "the encoder wrote nothing" }
            val frame = if (count > 1 && pts[1] > pts[0]) ((pts[1] - pts[0]) * 48 / 1000).toInt() else 960
            Mp4OpusWriter.write(out, payload, sizes.copyOf(count), frame, head ?: error("no OpusHead"), outRate)
        } finally {
            payload.delete()
            runCatching { enc.stop() }
            enc.release()
            runCatching { dec.stop() }
            dec.release()
            ex.release()
        }
    }

    private fun bytesOf(buffer: ByteBuffer): ByteArray = ByteArray(buffer.remaining()).also { buffer.get(it) }
}
