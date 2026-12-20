package com.kuhy.tunedeck

import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

/**
 * Writes Opus packets as an `.m4a` (ISO BMFF with an `Opus` sample entry and its `dOps` box,
 * "Encapsulation of Opus in ISO Base Media File Format").
 *
 * Android's MediaMuxer refuses Opus in MPEG-4 ("Unsupported mime 'audio/opus'"), and the
 * downloads stay `.m4a` (mutagen tags them, the app plays them by path), so this is the
 * smallest writer that ExoPlayer, MediaExtractor, ffmpeg and mutagen all read: one track,
 * one `mdat`, `moov` at the end, timescale 48 kHz. A CBR stream's packets share one size,
 * so its `stsz` is a single number; otherwise packets under 256 bytes go in an 8-bit `stz2`.
 */
internal object Mp4OpusWriter {
    private const val TIMESCALE = 48_000
    private const val PER_CHUNK = 50
    private val MATRIX = intArrayOf(0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000)

    private fun bytes(body: DataOutputStream.() -> Unit): ByteArray {
        val out = ByteArrayOutputStream()
        DataOutputStream(out).body()
        return out.toByteArray()
    }

    private fun box(type: String, vararg parts: ByteArray): ByteArray = bytes {
        writeInt(8 + parts.sumOf { it.size })
        writeBytes(type)
        parts.forEach { write(it) }
    }

    /**
     * [payload] holds the packets back to back, [sizes] their lengths, [frame] the samples
     * (48 kHz) per packet; [head] is the encoder's 19-byte OpusHead (channels, pre-skip).
     */
    fun write(out: File, payload: File, sizes: IntArray, frame: Int, head: ByteArray, inputRate: Int) {
        val n = sizes.size
        val duration = n.toLong() * frame
        val ftyp = box("ftyp", bytes { writeBytes("M4A "); writeInt(0); writeBytes("M4A mp42isom") })
        val offsets = LongArray((n + PER_CHUNK - 1) / PER_CHUNK)
        var at = ftyp.size + 8L
        for (i in 0 until n) {
            if (i % PER_CHUNK == 0) offsets[i / PER_CHUNK] = at
            at += sizes[i]
        }
        val channels = head[9].toInt() and 0xff
        val preSkip = (head[10].toInt() and 0xff) or ((head[11].toInt() and 0xff) shl 8)
        val dOps = box("dOps", bytes {
            writeByte(0); writeByte(channels); writeShort(preSkip); writeInt(inputRate)
            writeShort(0); writeByte(0)
        })
        val entry = box("Opus", bytes {
            write(ByteArray(6)); writeShort(1); write(ByteArray(8))
            writeShort(channels); writeShort(16); writeInt(0); writeInt(TIMESCALE shl 16)
        }, dOps)
        val stbl = box(
            "stbl",
            box("stsd", bytes { writeInt(0); writeInt(1) }, entry),
            box("stts", bytes { writeInt(0); writeInt(1); writeInt(n); writeInt(frame) }),
            box("stsc", bytes {
                val full = n / PER_CHUNK
                val rest = n % PER_CHUNK
                writeInt(0)
                writeInt((if (full > 0) 1 else 0) + (if (rest > 0) 1 else 0))
                if (full > 0) { writeInt(1); writeInt(PER_CHUNK); writeInt(1) }
                if (rest > 0) { writeInt(full + 1); writeInt(rest); writeInt(1) }
            }),
            sampleSizes(sizes),
            box("stco", bytes { writeInt(0); writeInt(offsets.size); offsets.forEach { writeInt(it.toInt()) } }),
        )
        val minf = box(
            "minf",
            box("smhd", ByteArray(8)),
            box("dinf", box("dref", bytes { writeInt(0); writeInt(1) }, box("url ", bytes { writeInt(1) }))),
            stbl,
        )
        val mdia = box(
            "mdia",
            box("mdhd", bytes {
                writeInt(0); writeInt(0); writeInt(0); writeInt(TIMESCALE); writeInt(duration.toInt())
                writeShort(0x55C4); writeShort(0)
            }),
            box("hdlr", bytes {
                writeInt(0); writeInt(0); writeBytes("soun"); write(ByteArray(12))
                writeBytes("SoundHandler"); writeByte(0)
            }),
            minf,
        )
        val tkhd = box("tkhd", bytes {
            writeInt(7); writeInt(0); writeInt(0); writeInt(1); writeInt(0); writeInt(duration.toInt())
            write(ByteArray(8)); writeShort(0); writeShort(0); writeShort(0x100); writeShort(0)
            MATRIX.forEach { writeInt(it) }
            writeInt(0); writeInt(0)
        })
        val mvhd = box("mvhd", bytes {
            writeInt(0); writeInt(0); writeInt(0); writeInt(TIMESCALE); writeInt(duration.toInt())
            writeInt(0x10000); writeShort(0x100); write(ByteArray(10))
            MATRIX.forEach { writeInt(it) }
            write(ByteArray(24)); writeInt(2)
        })
        val moov = box("moov", mvhd, box("trak", tkhd, mdia))
        DataOutputStream(BufferedOutputStream(FileOutputStream(out), 1 shl 16)).use { o ->
            o.write(ftyp)
            o.writeInt((8 + payload.length()).toInt())
            o.writeBytes("mdat")
            BufferedInputStream(FileInputStream(payload), 1 shl 16).use { it.copyTo(o, 1 shl 16) }
            o.write(moov)
        }
    }

    private fun sampleSizes(sizes: IntArray): ByteArray {
        val constant = sizes.isNotEmpty() && sizes.all { it == sizes[0] }
        if (!constant && sizes.all { it < 256 }) {
            return box("stz2", bytes {
                writeInt(0); writeByte(0); writeByte(0); writeByte(0); writeByte(8); writeInt(sizes.size)
                sizes.forEach { writeByte(it) }
            })
        }
        return box("stsz", bytes {
            writeInt(0); writeInt(if (constant) sizes[0] else 0); writeInt(sizes.size)
            if (!constant) sizes.forEach { writeInt(it) }
        })
    }
}
