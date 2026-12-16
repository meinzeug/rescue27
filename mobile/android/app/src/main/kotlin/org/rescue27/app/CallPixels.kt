package org.rescue27.app

import java.nio.ByteBuffer
import kotlin.math.roundToInt

/** YUV_420_888 has separate Y, U and V views. In particular U and V may
 * point into interleaved data with padding and distinct initial positions. */
internal class CallPixels {
    class Plane(val data: ByteBuffer, val row: Int, val pixel: Int) {
        private val base = data.position()
        fun sample(x: Int, y: Int) = data.get(base + y * row + x * pixel).toInt() and 255
    }

    val rgb = IntArray(320 * 240)
    var width = 0
        private set
    var height = 0
        private set

    fun convert(
        y: Plane, u: Plane, v: Plane, left: Int, top: Int,
        cropWidth: Int, cropHeight: Int, clockwise: Int
    ) {
        require(cropWidth > 0 && cropHeight > 0)
        val landscape = cropWidth >= cropHeight
        val scale = minOf(1.0, (if (landscape) 320.0 else 240.0) / cropWidth,
            (if (landscape) 240.0 else 320.0) / cropHeight)
        val w = maxOf(1, (cropWidth * scale).roundToInt())
        val h = maxOf(1, (cropHeight * scale).roundToInt())
        width = if (clockwise % 180 == 0) w else h
        height = if (clockwise % 180 == 0) h else w
        for (r in 0 until h) {
            val sy = top + (2 * r + 1) * cropHeight / (2 * h)
            for (c in 0 until w) {
                val sx = left + (2 * c + 1) * cropWidth / (2 * w)
                val luma = (y.sample(sx, sy) - 16).coerceAtLeast(0) * 298
                val cb = u.sample(sx / 2, sy / 2) - 128
                val cr = v.sample(sx / 2, sy / 2) - 128
                val red = ((luma + 409 * cr + 128) shr 8).coerceIn(0, 255)
                val green = ((luma - 100 * cb - 208 * cr + 128) shr 8).coerceIn(0, 255)
                val blue = ((luma + 516 * cb + 128) shr 8).coerceIn(0, 255)
                val i = when (clockwise) {
                    0 -> r * w + c
                    90 -> c * h + (h - 1 - r)
                    180 -> (h - 1 - r) * w + (w - 1 - c)
                    270 -> (w - 1 - c) * h + r
                    else -> error("Ungültige Bilddrehung")
                }
                rgb[i] = -0x1000000 or (red shl 16) or (green shl 8) or blue
            }
        }
    }
}
