package io.github.guidoaltieri.myphotolibrary.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.io.SequenceInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream

/**
 * Archivi di Google Takeout: le foto di Google Foto con i loro dati (data, luogo, didascalia, preferita).
 *
 * Google non permette più alle app di leggere tutta la fototeca (dal 31 marzo 2025): l'unica copia completa è
 * quella di Takeout, che può ripetersi da sola ogni due mesi e finire su Drive, Dropbox, OneDrive o Box. Gli
 * archivi .zip si leggono dove sono, chiedendo solo i pezzi che servono: niente viene scaricato per intero.
 */
class Takeout(archives: List<Archive>) {
    /** Un file .zip sul telefono o su un cloud; [open] legge da una posizione (fino a [length] byte, -1 = tutto). */
    interface Archive {
        val name: String
        val size: Long
        fun open(offset: Long, length: Long = -1): InputStream
    }

    /** Una foto o un video dell'esportazione. */
    class Item(val folder: String, val name: String, val size: Long, val crc: Long, val open: () -> InputStream, val sidecar: (() -> InputStream)?) {
        /** Il contenuto, non il nome: la stessa foto torna in ogni esportazione completa e negli album. */
        val id = "$PREFIX%08x:%d".format(crc, size)
    }

    /** I dati di Google di una foto. */
    data class Details(val title: String = "", val taken: Double? = null, val lat: Double? = null, val lon: Double? = null,
                       val caption: String? = null, val favorite: Boolean = false, val trashed: Boolean = false)

    /** Archivi non leggibili (.tgz, o ancora in caricamento). */
    val problems = mutableListOf<String>()

    /** Foto e video, una volta sola anche se sono in più album. */
    val items: List<Item>

    init {
        val media = mutableListOf<Triple<String, String, ZipIndex.Entry>>()
        val sidecars = HashMap<String, HashMap<String, () -> InputStream>>()
        for (a in archives.sortedBy { it.name }) {
            val low = a.name.lowercase()
            if ("takeout" in low && (low.endsWith(".tgz") || low.endsWith(".tar.gz"))) problems += "${a.name}: scegli il formato .zip in Takeout"
            if (!low.endsWith(".zip")) continue
            val entries = try { ZipIndex.read(a) } catch (e: ZipIndex.BadZip) { problems += "${a.name}: archivio incompleto"; continue }
            for (e in entries) {
                val folder = dirname(e.name); val name = basename(e.name)
                if (name.lowercase().endsWith(".json")) sidecars.getOrPut(folder) { HashMap() }[name.dropLast(5)] = e::open
                else if (MediaInfo.isMedia(name)) media += Triple(folder, name, e)
            }
        }
        val out = LinkedHashMap<String, Item>()
        for ((folder, name, e) in media) {
            val side = findSidecar(name, sidecars[folder] ?: emptyMap())
            // il resto dell'esportazione (Drive, Chat…) non c'entra: vale solo ciò che ha i dati di Google Foto
            if (side == null && folder.split("/").none { it.lowercase().startsWith("google ") }) continue
            val item = Item(folder, name, e.size, e.crc, e::open, side)
            val old = out[item.id]
            if (old == null || (old.sidecar == null && side != null)) out[item.id] = item
        }
        items = out.values.toList()
    }

    companion object {
        const val PREFIX = "google:"
        private const val SUFFIX = ".supplemental-metadata"      // Takeout accorcia i nomi lunghi: «….jpg.supplemental-me.json»
        private val EDITED = Regex("-(edited|modificat[oa]|bearbeitet|modifié|editad[oa]|bewerkt|edytowane)$", RegexOption.IGNORE_CASE)
        private val COPY = Regex("\\(\\d+\\)$")

        /** Il .json di [name] tra quelli della stessa cartella (nome senza «.json» → valore). */
        fun <T : Any> findSidecar(name: String, sidecars: Map<String, T>): T? {
            var stem = name.substringBeforeLast('.', name)
            val ext = name.removePrefix(stem)
            val copy = COPY.find(stem)?.value ?: ""              // «IMG(1).jpg» → «IMG.jpg(1).json»
            stem = stem.removeSuffix(copy)
            for (s in listOf(stem, stem.replace(EDITED, "")).distinct()) {
                val full = s + ext + SUFFIX
                for (n in full.length downTo minOf(s.length + ext.length, 40)) sidecars[full.take(n) + copy]?.let { return it }
            }
            if (ext.lowercase() in setOf(".mp4", ".mov"))        // il video di una Live Photo usa i dati della foto
                for (e in listOf(".HEIC", ".heic", ".JPG", ".jpg", ".JPEG", ".jpeg"))
                    for (full in listOf(stem + e + SUFFIX + copy, stem + e + copy)) sidecars[full]?.let { return it }
            return null
        }

        fun parseDetails(text: String): Details {
            val d = Json.parseToJsonElement(text) as JsonObject
            fun prim(o: JsonObject?, k: String) = o?.get(k) as? JsonPrimitive
            // il luogo corretto a mano su Google viene prima; 0,0 = nessun luogo
            val geo = listOf("geoData", "geoDataExif").mapNotNull { k ->
                val g = d[k] as? JsonObject
                val lat = prim(g, "latitude")?.doubleOrNull ?: 0.0; val lon = prim(g, "longitude")?.doubleOrNull ?: 0.0
                if (lat != 0.0 || lon != 0.0) lat to lon else null
            }.firstOrNull()
            return Details(prim(d, "title")?.contentOrNull ?: "", prim(d["photoTakenTime"] as? JsonObject, "timestamp")?.contentOrNull?.toDoubleOrNull(),
                geo?.first, geo?.second, prim(d, "description")?.contentOrNull?.trim()?.ifEmpty { null },
                prim(d, "favorited")?.booleanOrNull == true, prim(d, "trashed")?.booleanOrNull == true)
        }

        /**
         * (data, stimata). Google dà l'istante senza il fuso: se il file ha la stessa data con l'ora del luogo dello
         * scatto, vale quella (come per le altre foto). Se sono diverse, è stata corretta su Google.
         */
        fun bestDate(item: Item, google: Double?, exif: Double?): Pair<Double, Boolean> {
            if (google != null) {
                val diff = if (exif == null) null else Math.abs(exif - google)
                val same = diff != null && diff <= 14 * 3600 + 60 && minOf(diff % 900, 900 - diff % 900) <= 2
                return (if (same) exif!! else google) to false
            }
            if (exif != null) return exif to false
            MediaInfo.dateFromName(item.name)?.let { return it to true }
            val year = Regex("\\b((?:19|20)\\d\\d)$").find(item.folder)?.groupValues?.get(1)?.toInt()
            return (year?.let { MediaInfo.ts(it, 1, 1) } ?: Library.now()) to true
        }
    }
}

/** L'indice di uno zip (anche oltre 4 GB) letto dal fondo, e i suoi file letti uno alla volta. */
internal object ZipIndex {
    class BadZip : IOException("archivio incompleto")

    class Entry(private val archive: Takeout.Archive, val name: String, val size: Long, val crc: Long, private val packed: Long,
                private val method: Int, val offset: Long) {
        fun open(): InputStream {
            val s = archive.open(offset)
            try {
                val h = bytes(s, 30)
                if (h.getInt(0) != 0x04034b50) throw IOException("«$name»: archivio rovinato")
                bytes(s, h.u16(26) + h.u16(28))
                val body = Limited(s, packed)
                return Checked(when (method) {
                    0 -> body
                    8 -> Unpacked(body)
                    else -> throw IOException("«$name»: compressione non supportata")
                }, name, size, crc)
            } catch (e: Exception) {
                s.close(); throw e
            }
        }
    }

    private fun ByteBuffer.u16(at: Int) = getShort(at).toInt() and 0xffff
    private fun ByteBuffer.u32(at: Int) = getInt(at).toLong() and 0xffffffffL

    private fun bytes(s: InputStream, n: Int): ByteBuffer {
        val b = ByteArray(n); var got = 0
        while (got < n) { val r = s.read(b, got, n - got); if (r < 0) throw EOFException("archivio interrotto"); got += r }
        return ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN)
    }

    private fun range(a: Takeout.Archive, offset: Long, n: Int) = a.open(offset, n.toLong()).use { bytes(it, n) }

    fun read(a: Takeout.Archive): List<Entry> {
        if (a.size < 22) throw BadZip()
        val n = minOf(a.size, 65557L).toInt()
        val base = a.size - n
        val tail = range(a, base, n)
        val end = (n - 22 downTo 0).firstOrNull { tail.getInt(it) == 0x06054b50 && it + 22 + tail.u16(it + 20) == n } ?: throw BadZip()
        var count = tail.u16(end + 10).toLong(); var length = tail.u32(end + 12); var start = tail.u32(end + 16)
        if (end >= 20 && tail.getInt(end - 20) == 0x07064b50) {                       // zip64
            val z = range(a, tail.getLong(end - 12), 56)
            if (z.getInt(0) != 0x06064b50) throw BadZip()
            count = z.getLong(32); length = z.getLong(40); start = z.getLong(48)
        }
        if (start < 0 || length < 0 || start + length > a.size || length > Int.MAX_VALUE) throw BadZip()
        val d = if (start >= base) tail.duplicate().order(ByteOrder.LITTLE_ENDIAN).apply { position((start - base).toInt()) }.slice().order(ByteOrder.LITTLE_ENDIAN)
        else range(a, start, length.toInt())
        val out = ArrayList<Entry>()
        var p = 0
        for (i in 0 until count) {
            if (p + 46 > length || d.getInt(p) != 0x02014b50) throw BadZip()
            val nameLen = d.u16(p + 28); val extraLen = d.u16(p + 30)
            var packed = d.u32(p + 20); var size = d.u32(p + 24); var offset = d.u32(p + 42)
            val raw = ByteArray(nameLen) { d.get(p + 46 + it) }
            var x = p + 46 + nameLen; val xEnd = x + extraLen
            while (x + 4 <= xEnd) {
                val len = d.u16(x + 2)
                if (d.u16(x) == 1) {                                                    // valori a 64 bit, solo quelli che servono
                    var at = x + 4
                    fun next() = d.getLong(at).also { at += 8 }
                    if (size == 0xffffffffL) size = next()
                    if (packed == 0xffffffffL) packed = next()
                    if (offset == 0xffffffffL) offset = next()
                }
                x += 4 + len
            }
            val name = String(raw, Charsets.UTF_8)
            if (!name.endsWith("/")) out += Entry(a, name, size, d.u32(p + 16), packed, d.u16(p + 10), offset)
            p = xEnd + d.u16(p + 32)
        }
        return out.sortedBy { it.offset }
    }

    private class Limited(private val s: InputStream, private var left: Long) : InputStream() {
        override fun read(): Int { val b = ByteArray(1); return if (read(b, 0, 1) < 1) -1 else b[0].toInt() and 0xff }
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (left <= 0) return -1
            val r = s.read(b, off, minOf(len.toLong(), left).toInt())
            if (r < 0) throw EOFException("archivio interrotto")
            left -= r
            return r
        }
        override fun close() = s.close()
    }

    private class Unpacked(s: InputStream) : InflaterInputStream(s, Inflater(true), 1 shl 16) {
        override fun close() { super.close(); inf.end() }
    }

    /** Alla fine controlla dimensione e impronta: un file letto male non si segna come copiato. */
    private class Checked(private val s: InputStream, private val name: String, private val size: Long, private val crc: Long) : InputStream() {
        private val sum = CRC32(); private var n = 0L
        override fun read(): Int { val b = ByteArray(1); return if (read(b, 0, 1) < 1) -1 else b[0].toInt() and 0xff }
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (len == 0) return 0
            val r = s.read(b, off, len)
            if (r > 0) { sum.update(b, off, r); n += r }
            if ((r < 0 || n >= size) && (n != size || sum.value != crc)) throw IOException("«$name»: letto male dall'archivio")
            return r
        }
        override fun close() = s.close()
    }
}

/**
 * Copia di Google Foto in una cartella, con lo stesso motore di iCloud ([ICloudSync]): cartelle per data, foto subito in
 * libreria con i dati di Google. [exifDate] legge la data di scatto dall'inizio di un file (null se non c'è).
 */
class GoogleSync(private val lib: Library, private val source: Source, private val takeout: Takeout, private val dest: ICloudSync.Destination,
                 private val layout: String, private val useExisting: Boolean, private val log: (String) -> Unit = {},
                 private val exifDate: (String, ByteArray) -> Double?) {

    private fun details(i: Takeout.Item) = i.sidecar?.let { s -> Takeout.parseDetails(s().use { it.readBytes().decodeToString() }) } ?: Takeout.Details()

    fun run(importId: Long?, cancelled: () -> Boolean = { false }, progress: (ICloudSync.Progress, Int) -> Unit = { _, _ -> }): ICloudSync.Result {
        lib.pruneIcloudSynced(source.id, Takeout.PREFIX)
        val todo = takeout.items.filter { !lib.icloudSynced(it.id) }
        // copiate quando i dati di Google non c'erano ancora (archivio arrivato dopo): si aggiungono, senza ricopiarle
        for (i in takeout.items) {
            if (i.sidecar == null || !lib.icloudSynced(i.id) || !lib.icloudNeedsMeta(source.id, i.id)) continue
            if (cancelled()) break
            try { addDetails(i, details(i)) }
            catch (e: Exception) { log("Errore con i dati di ${i.name}: ${e.message}") }
        }
        val remote = Remote(todo)
        try {
            val r = ICloudSync(lib, source, remote, dest, layout, useExisting, Takeout.PREFIX, log).run(true, importId, cancelled) { progress(it, todo.size) }
            // gli elementi che non si sono potuti leggere sono errori: si ritentano al giro successivo
            return r.copy(errors = r.errors + remote.failed.size, messages = (remote.failed + r.messages).take(20))
        } finally {
            remote.drop()
        }
    }

    private fun addDetails(i: Takeout.Item, d: Takeout.Details) {
        val taken = d.taken ?: return
        val row = lib.icloudItem(source.id, i.id) ?: return
        lib.applyRemoteMeta(row, taken, d.lat, d.lon, d.caption)
        if (d.favorite) lib.setFavorite(listOf(row), true)
    }

    /** Una foto per pagina: i suoi dati si leggono solo quando tocca a lei. */
    private inner class Remote(private val todo: List<Takeout.Item>) : ICloudSync.Remote {
        val failed = mutableListOf<String>()
        private var stream: InputStream? = null

        fun drop() { try { stream?.close() } catch (e: IOException) {}; stream = null }

        override fun page(offset: Int): ICloudSync.Page {
            drop()
            val i = todo.getOrNull(offset) ?: return ICloudSync.Page(emptyList(), 0)
            return try { ICloudSync.Page(listOfNotNull(asset(i)), 1) } catch (e: ICloudSync.DestinationError) { throw e } catch (e: Exception) {
                log("Errore con ${i.name}: ${e.message ?: e.javaClass.simpleName}")
                failed += "${i.name}: ${(e.message ?: e.javaClass.simpleName).take(200)}"
                ICloudSync.Page(emptyList(), 1)
            }
        }

        private fun asset(i: Takeout.Item): ICloudAsset? {
            val d = details(i)
            if (d.trashed) return null                                        // nel cestino di Google
            val video = MediaInfo.isVideo(i.name)
            var exif: Double? = null
            val s = i.open()
            stream = s
            if (!video) {
                val head = ByteArray(minOf(i.size, HEAD.toLong()).toInt()); var n = 0
                while (n < head.size) { val r = s.read(head, n, head.size - n); if (r < 0) break; n += r }
                exif = exifDate(i.name, head)
                stream = SequenceInputStream(head.inputStream(0, n), s)
            }
            val (taken, guess) = Takeout.bestDate(i, d.taken, exif)
            val stem = i.name.substringBeforeLast('.', i.name); val title = d.title.substringBeforeLast('.', d.title)
            val name = if (stem.length >= 40 && title.length > stem.length && title.startsWith(stem)) title + i.name.removePrefix(stem) else i.name
            return ICloudAsset(id = i.id, filename = name, itemType = "", isVideo = video, size = i.size, url = "", width = 0, height = 0,
                assetDate = if (guess) null else taken, addedDate = taken, tzOffset = null, favorite = d.favorite, lat = d.lat, lon = d.lon,
                caption = d.caption, liveUrl = null, liveSize = null)
        }

        override fun open(url: String): InputStream = (stream ?: throw IOException("foto non aperta")).also { stream = null }
    }

    private companion object { const val HEAD = 1 shl 19 }
}
