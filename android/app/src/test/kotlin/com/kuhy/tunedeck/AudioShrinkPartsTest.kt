package com.kuhy.tunedeck

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import kotlin.math.sqrt

/** The pure halves of [AudioShrink]: the resampler and the Opus-in-MP4 writer. */
class AudioShrinkPartsTest {
    private fun stereo(frames: Int, rate: Int, hz: Double): ByteBuffer {
        val b = ByteBuffer.allocate(frames * 4).order(ByteOrder.nativeOrder())
        repeat(frames) {
            val v = (sin(2 * PI * hz * it / rate) * 16000).toInt().toShort()
            b.putShort(v)
            b.putShort(v)
        }
        b.flip()
        return b
    }

    private fun resample(src: Int, dst: Int, frames: Int, hz: Double): ShortArray {
        val r = Resampler(src, dst, 1)
        r.push(stereo(frames, src, hz), 2, false)
        r.finish()
        val out = ShortArray(r.available())
        return out.copyOf(r.drain(out, 0))
    }

    private fun rms(x: ShortArray, from: Int, to: Int): Double =
        sqrt((from until to).sumOf { x[it].toDouble() * x[it] } / (to - from))

    @Test
    fun downsamplingKeepsTheLengthAndASpeechTone() {
        val out = resample(48_000, 16_000, 48_000, 440.0)
        assertTrue("${out.size} frames", abs(out.size - 16_000) <= 20)
        // A 440 Hz tone at amplitude 16000 has an RMS of ~11314 and passes untouched.
        assertEquals(16000 / sqrt(2.0), rms(out, 1000, 15000), 300.0)
    }

    @Test
    fun downsamplingDropsToneAboveTheNewNyquist() {
        val out = resample(44_100, 16_000, 44_100, 12_000.0)
        assertTrue("alias rms ${rms(out, 1000, 15000)}", rms(out, 1000, 15000) < 300)
    }

    @Test
    fun drainingInPiecesMatchesOneDrain() {
        val whole = resample(44_100, 24_000, 10_000, 1000.0)
        val r = Resampler(44_100, 24_000, 1)
        val pcm = stereo(10_000, 44_100, 1000.0)
        val pieces = ArrayList<Short>()
        while (pcm.hasRemaining()) {
            val chunk = pcm.slice().order(ByteOrder.nativeOrder())
            chunk.limit(minOf(chunk.remaining(), 4 * 777))
            pcm.position(pcm.position() + chunk.limit())
            r.push(chunk, 2, false)
            val out = ShortArray(r.available())
            pieces += out.copyOf(r.drain(out, 0)).toList()
        }
        r.finish()
        val out = ShortArray(r.available())
        pieces += out.copyOf(r.drain(out, 0)).toList()
        assertArrayEquals(whole, pieces.toShortArray())
    }

    private class Box(val type: String, val start: Int, val size: Int)

    private fun boxes(data: ByteArray, from: Int, to: Int): List<Box> {
        val out = ArrayList<Box>()
        var at = from
        while (at < to) {
            val size = ByteBuffer.wrap(data, at, 4).int
            out += Box(String(data, at + 4, 4, Charsets.US_ASCII), at, size)
            assertTrue("box at $at overruns", size >= 8 && at + size <= to)
            at += size
        }
        assertEquals(to, at)
        return out
    }

    private fun find(data: ByteArray, path: List<String>): Box {
        var range = 0 to data.size
        var found: Box? = null
        for (type in path) {
            found = boxes(data, range.first, range.second).single { it.type == type }
            val skip = if (type == "stsd") 16 else 8
            range = found.start + skip to found.start + found.size
        }
        return found!!
    }

    private fun write(sizes: IntArray): ByteArray {
        val dir = Files.createTempDirectory("shrink").toFile()
        try {
            val payload = File(dir, "p").apply { writeBytes(ByteArray(sizes.sum()) { 7 }) }
            val out = File(dir, "o.m4a")
            val head = ByteArray(19).also { it[9] = 1; it[10] = 0x38; it[11] = 0x01 }
            Mp4OpusWriter.write(out, payload, sizes, 960, head, 16_000)
            return out.readBytes()
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun cbrPacketsShareOneSampleSize() {
        val data = write(IntArray(120) { 22 })
        assertEquals(listOf("ftyp", "mdat", "moov"), boxes(data, 0, data.size).map { it.type })
        val stsz = find(data, listOf("moov", "trak", "mdia", "minf", "stbl", "stsz"))
        assertEquals(20, stsz.size) // header, version, one size, the count: no table
        assertEquals(22, ByteBuffer.wrap(data, stsz.start + 12, 4).int)
        assertEquals(120, ByteBuffer.wrap(data, stsz.start + 16, 4).int)
        val mdhd = find(data, listOf("moov", "trak", "mdia", "mdhd"))
        assertEquals(120 * 960, ByteBuffer.wrap(data, mdhd.start + 24, 4).int)
        val entry = find(data, listOf("moov", "trak", "mdia", "minf", "stbl", "stsd", "Opus"))
        // the dOps box follows the 28-byte audio sample entry; its pre-skip is 2 bytes in
        assertEquals(0x138, ByteBuffer.wrap(data, entry.start + 8 + 28 + 10, 2).short.toInt())
    }

    @Test
    fun chunkOffsetsPointAtEachChunksFirstPacket() {
        val sizes = IntArray(101) { 20 + it % 7 }
        val data = write(sizes)
        assertEquals("stz2", find(data, listOf("moov", "trak", "mdia", "minf", "stbl", "stz2")).type)
        val stco = find(data, listOf("moov", "trak", "mdia", "minf", "stbl", "stco"))
        val mdat = find(data, listOf("mdat"))
        assertEquals(3, ByteBuffer.wrap(data, stco.start + 12, 4).int)
        assertEquals(mdat.start + 8, ByteBuffer.wrap(data, stco.start + 16, 4).int)
        assertEquals(mdat.start + 8 + sizes.take(50).sum(), ByteBuffer.wrap(data, stco.start + 20, 4).int)
        assertEquals(mdat.start + 8 + sizes.take(100).sum(), ByteBuffer.wrap(data, stco.start + 24, 4).int)
    }
}
