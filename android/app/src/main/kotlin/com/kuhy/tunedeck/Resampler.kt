package com.kuhy.tunedeck

import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Decoded PCM -> [channels] channels at [dstRate], for [AudioShrink]. A Hann-windowed sinc
 * (8 zero crossings, cutoff 92 % of the lower Nyquist) from a 256-phase table: alias-free
 * enough for speech at 16 kHz and cheap next to the decoder. Mono averages every source
 * channel; stereo keeps the first two.
 */
internal class Resampler(srcRate: Int, dstRate: Int, private val channels: Int) {
    private val step = srcRate.toDouble() / dstRate
    private val half: Int
    private val table: Array<FloatArray>
    private var history = Array(channels) { FloatArray(8192) }
    private var length: Int
    private var position: Double

    init {
        val cutoff = min(1.0, 1.0 / step) * CUTOFF
        half = ceil(ZERO_CROSSINGS / cutoff).toInt()
        table = Array(PHASES + 1) { phase ->
            val frac = phase.toDouble() / PHASES
            val taps = FloatArray(2 * half) { k ->
                val x = (k - half + 1) - frac
                val sinc = if (x == 0.0) 1.0 else sin(PI * cutoff * x) / (PI * cutoff * x)
                val window = if (abs(x) >= half) 0.0 else 0.5 + 0.5 * cos(PI * x / half)
                (sinc * window).toFloat()
            }
            val sum = taps.sum()
            FloatArray(taps.size) { taps[it] / sum }
        }
        length = half - 1 // leading silence: the first output is centred on the first input
        position = (half - 1).toDouble()
    }

    /** Append the frames of [pcm] (16-bit or float, [srcChannels] interleaved). */
    fun push(pcm: ByteBuffer, srcChannels: Int, isFloat: Boolean) {
        val frames = pcm.remaining() / ((if (isFloat) 4 else 2) * srcChannels)
        ensure(frames)
        val frame = FloatArray(srcChannels)
        repeat(frames) {
            for (c in 0 until srcChannels) frame[c] = if (isFloat) pcm.float else pcm.short / 32768f
            if (channels == 1) {
                history[0][length] = frame.sum() / srcChannels
            } else {
                for (c in 0 until channels) history[c][length] = frame[min(c, srcChannels - 1)]
            }
            length++
        }
    }

    /** End of input: trailing silence so the last frames come out. */
    fun finish() {
        ensure(2 * half)
        repeat(2 * half) {
            for (c in 0 until channels) history[c][length] = 0f
            length++
        }
    }

    /** Upper bound of the shorts the next [drain] writes. */
    fun available(): Int = (((length - position) / step).toInt() + 2) * channels

    /** Write every output frame now computable into [out] at [offset]; returns the shorts written. */
    fun drain(out: ShortArray, offset: Int): Int {
        var at = offset
        while (position + half < length) {
            val base = position.toInt()
            val taps = table[((position - base) * PHASES).roundToInt()]
            val start = base - half + 1
            for (c in 0 until channels) {
                val h = history[c]
                var acc = 0f
                for (k in taps.indices) acc += h[start + k] * taps[k]
                out[at++] = (acc * 32767f).roundToInt().coerceIn(-32768, 32767).toShort()
            }
            position += step
        }
        val drop = maxOf(0, position.toInt() - half)
        for (c in 0 until channels) System.arraycopy(history[c], drop, history[c], 0, length - drop)
        length -= drop
        position -= drop
        return at - offset
    }

    private fun ensure(extra: Int) {
        if (history[0].size >= length + extra) return
        history = Array(channels) { history[it].copyOf((length + extra) * 2) }
    }

    private companion object {
        const val PHASES = 256
        const val ZERO_CROSSINGS = 8
        const val CUTOFF = 0.92
    }
}
