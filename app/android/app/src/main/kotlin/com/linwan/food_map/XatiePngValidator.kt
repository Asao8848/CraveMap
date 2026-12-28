package com.linwan.food_map

import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.CRC32
import java.util.zip.Inflater

/**
 * 席帖成品 PNG 的原生侧完整校验，与 Dart 侧 xatie_png.dart 同口径：
 * 1080×1440、8 位、RGB 或 RGBA（逐像素 alpha 全 255）、非隔行、无透明色键。
 * 逐块核对长度与 CRC，IDAT 拼接后完整解压，核对解压长度、每行滤镜与不透明度。
 * 任何异常、截断、多余字节、伪造块一律返回 false，不抛出。
 */
internal object XatiePngValidator {
    private const val WIDTH = 1080
    private const val HEIGHT = 1440
    private val SIGNATURE = byteArrayOf(
        0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    )

    fun isValid(file: File): Boolean {
        return try {
            validate(file.readBytes())
        } catch (_: Exception) {
            false
        }
    }

    fun isValid(bytes: ByteArray): Boolean {
        return try {
            validate(bytes)
        } catch (_: Exception) {
            false
        }
    }

    private fun validate(b: ByteArray): Boolean {
        if (b.size < 8) return false
        for (i in 0 until 8) {
            if (b[i] != SIGNATURE[i]) return false
        }

        var offset = 8
        var seenIhdr = false
        var seenIdat = false
        var idatClosed = false
        var seenIend = false
        var seenPlte = false
        var colorType = -1
        var idat = ByteArrayOutputStream()

        while (offset < b.size) {
            if (offset + 12 > b.size) return false
            val len = u32(b, offset)
            if (len > 0x7FFFFFFFL) return false
            val typeStart = offset + 4
            val dataStart = offset + 8
            val dataEndLong = dataStart.toLong() + len
            val nextLong = dataEndLong + 4
            if (nextLong > b.size) return false
            val dataEnd = dataEndLong.toInt()
            val next = nextLong.toInt()

            for (i in 0 until 4) {
                val c = b[typeStart + i].toInt() and 0xFF
                val upper = c in 0x41..0x5A
                val lower = c in 0x61..0x7A
                if (!upper && !lower) return false
            }
            val type = String(b, typeStart, 4, Charsets.US_ASCII)
            val crc = CRC32()
            crc.update(b, typeStart, 4 + len.toInt())
            if (crc.value != u32(b, dataEnd)) return false

            if (!seenIhdr) {
                if (type != "IHDR" || len != 13L) return false
                val width = u32(b, dataStart)
                val height = u32(b, dataStart + 4)
                val bitDepth = b[dataStart + 8].toInt() and 0xFF
                val ct = b[dataStart + 9].toInt() and 0xFF
                val compression = b[dataStart + 10].toInt() and 0xFF
                val filter = b[dataStart + 11].toInt() and 0xFF
                val interlace = b[dataStart + 12].toInt() and 0xFF
                if (width != WIDTH.toLong() || height != HEIGHT.toLong()) return false
                if (bitDepth != 8) return false
                if (ct != 2 && ct != 6) return false
                if (compression != 0 || filter != 0 || interlace != 0) return false
                colorType = ct
                seenIhdr = true
                offset = next
                continue
            }

            if (type != "IDAT" && seenIdat) idatClosed = true

            when (type) {
                "IHDR" -> return false
                "IDAT" -> {
                    if (idatClosed) return false
                    idat.write(b, dataStart, len.toInt())
                    seenIdat = true
                }
                "PLTE" -> {
                    if (seenIdat || seenPlte) return false
                    if (len < 3L || len > 768L || len % 3L != 0L) return false
                    seenPlte = true
                }
                // 色键或调色板透明都会破坏「整张不透明」的成品约定。
                "tRNS" -> return false
                "IEND" -> {
                    if (len != 0L) return false
                    if (!seenIdat || next != b.size) return false
                    seenIend = true
                }
                else -> {
                    val first = b[typeStart].toInt() and 0xFF
                    val isCritical = first in 0x41..0x5A
                    // 未知关键块没法跳过理解，直接拒；辅助块已过 CRC，允许。
                    if (isCritical) return false
                }
            }

            offset = next
            if (seenIend) break
        }

        if (!seenIhdr || !seenIdat || !seenIend || offset != b.size) return false
        val compressed = idat.toByteArray()
        if (compressed.isEmpty()) return false

        val channels = if (colorType == 6) 4 else 3
        val stride = WIDTH * channels
        val expected = HEIGHT * (1 + stride)
        val raw = ByteArray(expected)
        val inflater = Inflater()
        try {
            inflater.setInput(compressed)
            var total = 0
            while (total < expected) {
                val n = inflater.inflate(raw, total, expected - total)
                if (n == 0) break
                total += n
            }
            if (total != expected) return false
            // 输出已填满，但流尾未必已被读掉：再给 1 字节空间把 inflater 推到流尾。
            // 还能解出哪怕 1 字节，说明解压结果超长；推进不动（缺输入／要字典）也是坏流。
            val spare = ByteArray(1)
            while (!inflater.finished()) {
                val n = inflater.inflate(spare, 0, 1)
                if (n > 0) return false
                if (inflater.needsDictionary() || inflater.needsInput()) return false
                if (!inflater.finished()) return false
            }
            // 流结束后输入必须恰好用完：尾随字节、第二段 zlib 流都会留在这里。
            if (inflater.remaining != 0) return false
            if (inflater.bytesRead != compressed.size.toLong()) return false
        } finally {
            inflater.end()
        }

        if (colorType == 2) {
            // 无 alpha 通道即整张不透明；只需每行滤镜在合法取值内。
            for (y in 0 until HEIGHT) {
                if ((raw[y * (1 + stride)].toInt() and 0xFF) > 4) return false
            }
            return true
        }

        val prev = IntArray(WIDTH)
        val curr = IntArray(WIDTH)
        for (y in 0 until HEIGHT) {
            val rowStart = y * (1 + stride)
            val filter = raw[rowStart].toInt() and 0xFF
            if (filter > 4) return false
            val base = rowStart + 1
            for (x in 0 until WIDTH) {
                val filt = raw[base + x * 4 + 3].toInt() and 0xFF
                val left = if (x > 0) curr[x - 1] else 0
                val up = prev[x]
                val upLeft = if (x > 0) prev[x - 1] else 0
                val value = when (filter) {
                    0 -> filt
                    1 -> filt + left
                    2 -> filt + up
                    3 -> filt + ((left + up) shr 1)
                    4 -> filt + paeth(left, up, upLeft)
                    else -> return false
                }
                val alpha = value and 0xFF
                if (alpha != 255) return false
                curr[x] = alpha
            }
            System.arraycopy(curr, 0, prev, 0, WIDTH)
        }
        return true
    }

    private fun paeth(a: Int, b: Int, c: Int): Int {
        val p = a + b - c
        val pa = kotlin.math.abs(p - a)
        val pb = kotlin.math.abs(p - b)
        val pc = kotlin.math.abs(p - c)
        if (pa <= pb && pa <= pc) return a
        if (pb <= pc) return b
        return c
    }

    private fun u32(b: ByteArray, at: Int): Long {
        return ((b[at].toLong() and 0xFF) shl 24) or
            ((b[at + 1].toLong() and 0xFF) shl 16) or
            ((b[at + 2].toLong() and 0xFF) shl 8) or
            (b[at + 3].toLong() and 0xFF)
    }
}
