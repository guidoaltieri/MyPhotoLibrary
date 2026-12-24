package io.github.guidoaltieri.myphotolibrary.core

import java.io.ByteArrayOutputStream

/**
 * Miniatura incorporata nelle foto HEIC (iPhone: 320×240, una decina di KB) come piccolo file HEIC
 * a sé, che Android sa aprire. Per una foto sul cloud si leggono l'intestazione e quel pezzetto,
 * non i 2 MB della foto.
 */
object HeicThumb {
    private class Box(val type: String, val start: Int, val body: Int, val end: Int)

    private class Reader(val b: ByteArray) {
        fun u8(p: Int) = b[p].toInt() and 0xFF
        fun u16(p: Int) = (u8(p) shl 8) or u8(p + 1)
        fun u32(p: Int) = (u16(p).toLong() shl 16) or u16(p + 2).toLong()
        fun uint(p: Int, n: Int): Long = (0 until n).fold(0L) { a, i -> (a shl 8) or u8(p + i).toLong() }
        fun type(p: Int) = String(b, p, 4, Charsets.ISO_8859_1)

        fun boxes(from: Int, to: Int): List<Box> {
            val out = mutableListOf<Box>()
            var p = from
            while (p + 8 <= to) {
                var size = u32(p); var head = 8
                if (size == 1L) { if (p + 16 > to) break; size = uint(p + 8, 8); head = 16 }
                if (size == 0L) size = (to - p).toLong()
                if (size < head || p + size > to) break
                out += Box(type(p + 4), p, p + head, (p + size).toInt())
                p += size.toInt()
            }
            return out
        }
    }

    private class Found(val item: ByteArray, val props: List<ByteArray>)

    /** [read] legge un pezzo del file (posizione, lunghezza). Null se non c'è una miniatura utilizzabile. */
    fun extract(read: (Long, Int) -> ByteArray): ByteArray? = try {
        find(read)?.let(::build)
    } catch (e: IndexOutOfBoundsException) {
        null                                          // intestazione danneggiata o di una forma non prevista
    }

    private fun find(read: (Long, Int) -> ByteArray): Found? {
        var head = read(0, FIRST_READ)
        if (head.size < 16 || Reader(head).type(4) != "ftyp") return null
        val ftyp = Reader(head).u32(0)
        if (ftyp + 8 > head.size || Reader(head).type(ftyp.toInt() + 4) != "meta") return null
        val metaEnd = ftyp + Reader(head).u32(ftyp.toInt())
        if (metaEnd > MAX_META) return null
        if (metaEnd > head.size) head = read(0, metaEnd.toInt())
        if (head.size < metaEnd) return null
        val r = Reader(head)
        val meta = r.boxes(ftyp.toInt() + 12, metaEnd.toInt()).associateBy { it.type }

        val primary = meta["pitm"]?.let { if (r.u8(it.body) == 0) r.u16(it.body + 4).toLong() else r.u32(it.body + 4) } ?: return null
        val iref = meta["iref"] ?: return null
        val wide = r.u8(iref.body) != 0
        val n = if (wide) 4 else 2
        // «thmb»: dalla miniatura alla foto principale
        val thumb = r.boxes(iref.body + 4, iref.end).firstOrNull { b ->
            b.type == "thmb" && (0 until r.u16(b.body + n)).any { r.uint(b.body + n + 2 + it * n, n) == primary }
        }?.let { r.uint(it.body, n) } ?: return null
        if (itemType(r, meta["iinf"] ?: return null, thumb) != "hvc1") return null

        val iprp = meta["iprp"] ?: return null
        val inner = r.boxes(iprp.body, iprp.end)
        val all = inner.firstOrNull { it.type == "ipco" }?.let { r.boxes(it.body, it.end) } ?: return null
        val assoc = inner.filter { it.type == "ipma" }
        fun props(id: Long) = assoc.flatMap { associations(r, it, id) }.mapNotNull { all.getOrNull(it - 1) }
        var own = props(thumb).filter { it.type in KEEP }
        if (own.none { it.type == "hvcC" }) return null
        // l'orientamento è della foto: se la miniatura non lo ripete si prende da lì
        if (own.none { it.type in ORIENT }) own = own + props(primary).filter { it.type in ORIENT }

        val (pos, len) = location(r, meta["iloc"] ?: return null, thumb, meta["idat"]?.body) ?: return null
        if (len !in 1..MAX_THUMB) return null
        val data = if (pos + len <= head.size) head.copyOfRange(pos.toInt(), (pos + len).toInt()) else read(pos, len.toInt())
        if (data.size < len) return null
        return Found(data, own.map { head.copyOfRange(it.start, it.end) })
    }

    private fun itemType(r: Reader, iinf: Box, id: Long): String? {
        val first = iinf.body + 4 + if (r.u8(iinf.body) == 0) 2 else 4
        for (e in r.boxes(first, iinf.end)) {
            if (e.type != "infe") continue
            val v = r.u8(e.body)
            if (v < 2) continue
            val n = if (v == 2) 2 else 4
            if (r.uint(e.body + 4, n) == id) return r.type(e.body + 4 + n + 2)
        }
        return null
    }

    private fun associations(r: Reader, ipma: Box, id: Long): List<Int> {
        val wideId = r.u8(ipma.body) >= 1
        val wideIndex = r.u8(ipma.body + 3) and 1 == 1
        var p = ipma.body + 8
        repeat(r.u32(ipma.body + 4).toInt()) {
            val item = if (wideId) r.u32(p) else r.u16(p).toLong()
            p += if (wideId) 4 else 2
            val count = r.u8(p++)
            val list = (0 until count).map { if (wideIndex) r.u16(p + it * 2) and 0x7FFF else r.u8(p + it) and 0x7F }
            p += count * if (wideIndex) 2 else 1
            if (item == id) return list
        }
        return emptyList()
    }

    private fun location(r: Reader, iloc: Box, id: Long, idat: Int?): Pair<Long, Long>? {
        val v = r.u8(iloc.body)
        val sizes = r.u16(iloc.body + 4)
        val offsetSize = sizes shr 12 and 15; val lengthSize = sizes shr 8 and 15; val baseSize = sizes shr 4 and 15
        val indexSize = if (v == 0) 0 else sizes and 15
        var p = iloc.body + 6
        val count = if (v < 2) r.u16(p).also { p += 2 } else r.u32(p).toInt().also { p += 4 }
        repeat(count) {
            val item = if (v < 2) r.u16(p).toLong().also { p += 2 } else r.u32(p).also { p += 4 }
            val method = if (v == 0) 0 else (r.u16(p) and 15).also { p += 2 }
            p += 2                                    // data_reference_index
            val base = r.uint(p, baseSize); p += baseSize
            val extents = r.u16(p); p += 2
            if (item == id) {
                if (extents != 1 || method > 1) return null
                p += indexSize
                val start = base + r.uint(p, offsetSize) + if (method == 1) (idat ?: return null).toLong() else 0L
                return start to r.uint(p + offsetSize, lengthSize)
            }
            p += extents * (indexSize + offsetSize + lengthSize)
        }
        return null
    }

    private fun box(type: String, vararg parts: ByteArray): ByteArray = ByteArrayOutputStream().also { o ->
        o.write(int4(8 + parts.sumOf { it.size })); o.write(type.toByteArray(Charsets.ISO_8859_1)); parts.forEach(o::write)
    }.toByteArray()

    private fun int4(v: Int) = byteArrayOf((v shr 24).toByte(), (v shr 16).toByte(), (v shr 8).toByte(), v.toByte())
    private fun int2(v: Int) = byteArrayOf((v shr 8).toByte(), v.toByte())
    private val NONE = ByteArray(4)                   // versione e flag

    /** File HEIC con la sola miniatura come immagine principale. */
    private fun build(f: Found): ByteArray {
        val ftyp = box("ftyp", "heic".toByteArray(), ByteArray(4), "mif1heic".toByteArray())
        fun meta(offset: Int) = box("meta", NONE,
            box("hdlr", NONE, ByteArray(4), "pict".toByteArray(), ByteArray(13)),
            box("pitm", NONE, int2(1)),
            box("iloc", NONE, byteArrayOf(0x44, 0), int2(1), int2(1), int2(0), int2(1), int4(offset), int4(f.item.size)),
            box("iinf", NONE, int2(1), box("infe", byteArrayOf(2, 0, 0, 0), int2(1), int2(0), "hvc1".toByteArray(), ByteArray(1))),
            box("iprp", box("ipco", *f.props.toTypedArray()),
                box("ipma", NONE, int4(1), int2(1), byteArrayOf(f.props.size.toByte()),
                    // hvcC e orientamento sono essenziali (bit alto), le dimensioni no
                    ByteArray(f.props.size) { i -> ((i + 1) or if (String(f.props[i], 4, 4, Charsets.ISO_8859_1) in setOf("ispe", "colr", "pixi")) 0 else 0x80).toByte() })))
        val offset = ftyp.size + meta(0).size + 8
        return ftyp + meta(offset) + box("mdat", f.item)
    }

    private val ORIENT = setOf("irot", "imir")
    private val KEEP = setOf("hvcC", "ispe", "colr", "pixi") + ORIENT
    private const val FIRST_READ = 48 * 1024
    private const val MAX_META = 4 * 1024 * 1024
    private const val MAX_THUMB = 512 * 1024
}
