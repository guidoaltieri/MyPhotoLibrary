package io.github.guidoaltieri.myphotolibrary.core

import kotlin.test.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.nio.file.Files
import java.time.Instant
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.random.Random
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Google Foto → cloud: archivi di Takeout sul telefono e su un cloud vero (rclone), dati e ripresa. */
class TakeoutTest {
    private val root = "Takeout/Google Foto/Foto da 2023"
    private fun utc(s: String) = Instant.parse(s).epochSecond
    private fun details(at: String, extra: String = "") =
        """{"title":"x.jpg","photoTakenTime":{"timestamp":"${utc(at)}"},"geoData":{"latitude":0.0,"longitude":0.0}$extra}""".toByteArray()
    private fun photo(seed: Int, size: Int = 3000) = Random(seed).nextBytes(size)

    private fun zip(f: File, vararg files: Pair<String, ByteArray>, stored: Boolean = false) = ZipOutputStream(f.outputStream()).use { z ->
        for ((n, b) in files) {
            z.putNextEntry(ZipEntry(n).apply { if (stored) { method = ZipEntry.STORED; size = b.size.toLong(); crc = CRC32().apply { update(b) }.value } })
            z.write(b); z.closeEntry()
        }
    }

    private class Local(val f: File) : Takeout.Archive {
        override val name = f.name
        override val size = f.length()
        override fun open(offset: Long, length: Long): InputStream = f.inputStream().also { it.skip(offset) }
    }

    private class Dest : ICloudSync.Destination {
        val files = linkedMapOf<String, ByteArray>()
        override fun listDirs(rel: String) = files.keys.filter { rel.isEmpty() || it.startsWith("$rel/") }
            .map { it.removePrefix(if (rel.isEmpty()) "" else "$rel/") }.filter { "/" in it }.map { it.substringBefore("/") }.distinct()
        override fun listFiles(rel: String) = files.filterKeys { dirname(it) == rel }.mapKeys { basename(it.key) }.mapValues { it.value.size.toLong() }
        override fun put(relFile: String, size: Long?, write: (OutputStream) -> Unit): ICloudSync.Written {
            val out = ByteArrayOutputStream().also(write)
            assertEquals(size, out.size().toLong())
            files[relFile] = out.toByteArray()
            return ICloudSync.Written("content://dest/$relFile", out.size().toLong(), 1000.0)
        }
        override fun existing(relFile: String) = files[relFile]?.let { ICloudSync.Written("content://dest/$relFile", it.size.toLong(), 1000.0) }
    }

    private val long = "Vacanze_al_mare_con_tutta_la_famiglia_a_Rimini_2023.jpg"

    private fun first(dir: File) {
        val short = long.take(47) + ".jpg"
        zip(File(dir, "takeout-20260601T000000Z-1-001.zip"),
            "$root/PXL_1.jpg" to photo(1),
            "$root/PXL_1.jpg.supplemental-metadata.json" to details("2023-07-01T14:00:00Z",
                ""","description":"Al parco","favorited":true,"geoDataExif":{"latitude":40.7,"longitude":-74.0}"""),
            "$root/$short" to photo(2),
            "$root/${(short + ".supplemental-metadata").take(46)}.json" to details("2023-08-05T12:00:00Z").decodeToString().replace("x.jpg", long).toByteArray(),
            "$root/cestino.jpg" to photo(3),
            "$root/cestino.jpg.json" to details("2023-09-06T12:00:00Z", ""","trashed":true"""),
            "Takeout/Google Foto/Mare/PXL_1.jpg" to photo(1),              // la stessa, in un album
            "Takeout/Drive/scansione.jpg" to photo(4),
            "$root/senza-dati.jpg" to photo(5),
            "$root/video.mp4" to photo(6, 1_500_000),
            "$root/video.mp4.supplemental-metadata.json" to details("2023-10-05T12:00:00Z"))
    }

    private fun second(dir: File) = zip(File(dir, "takeout-20260601T000000Z-1-002.zip"),
        "$root/senza-dati.jpg.supplemental-metadata.json" to details("2023-03-05T12:00:00Z"),
        "$root/nuova.jpg" to photo(7), "$root/nuova.jpg.supplemental-metadata.json" to details("2023-11-05T12:00:00Z"), stored = true)

    @Test
    fun sidecarNames() {
        fun hit(n: String, vararg s: String) = Takeout.findSidecar(n, s.associateWith { it })
        assertEquals("a.jpg", hit("a.jpg", "a.jpg"))
        assertEquals("a.jpg.supplem", hit("a.jpg", "a.jpg.supplem"))
        assertEquals("a.jpg(2)", hit("a(2).jpg", "a.jpg", "a.jpg(2)"))
        assertEquals("a.jpg.supplemental-metadata(2)", hit("a(2).jpg", "a.jpg.supplemental-metadata(2)"))
        assertEquals("a.jpg.supplemental-metadata", hit("a-modificato.jpg", "a.jpg.supplemental-metadata"))
        assertEquals("a.HEIC.supplemental-metadata", hit("a.MP4", "a.HEIC.supplemental-metadata"))
        assertNull(hit("ab.jpg", "a.jpg")); assertNull(hit("a.jpg", "a.jpgx", "ab.jpg"))
    }

    private fun sync(archives: () -> List<Takeout.Archive>, dir: File) {
        val lib = Library(JdbcDb())
        val src = lib.source(lib.addSource("folder", "kDrive", "content://dest"))!!
        val dest = Dest()
        fun row(n: String) = lib.db.one("SELECT * FROM media WHERE name=?", listOf(n))!!
        // PXL_1: scattata a New York alle 10; Google dà l'istante UTC, il file l'ora sull'orologio
        val exif = { _: String, head: ByteArray -> if (head.contentEquals(photo(1))) MediaInfo.ts(2023, 7, 1, 10) else null }
        fun go(cancel: () -> Boolean = { false }) = GoogleSync(lib, src, Takeout(archives()), dest, "{anno}/{mese}", true, {}, exif).run(null, cancel)
        first(dir)
        var asked = 0
        val stopped = go { ++asked > 4 }
        assertTrue(!stopped.complete && stopped.copied in 1..3, "$stopped")
        val r = go()
        assertEquals(4, stopped.copied + r.copied); assertEquals(0, r.errors, "${r.messages}"); assertTrue(r.complete)
        assertEquals(setOf("2023/07/PXL_1.jpg", "2023/08/$long", "2023/10/video.mp4"), dest.files.keys.filter { "senza" !in it }.toSet())
        assertTrue(dest.files["2023/07/PXL_1.jpg"].contentEquals(photo(1)) && dest.files["2023/10/video.mp4"].contentEquals(photo(6, 1_500_000)))
        val p = row("PXL_1.jpg")
        assertEquals(MediaInfo.ts(2023, 7, 1, 10), p.double("taken")); assertEquals(40.7, p.double("lat")); assertEquals("Al parco", p.str("caption"))
        assertEquals(1, lib.count("favorites").first)
        assertEquals(1L, row("senza-dati.jpg").long("taken_guess"))
        // iCloud e Google hanno conti separati
        assertEquals(0, lib.icloudSyncedCount()); assertEquals(4, lib.icloudSyncedCount(Takeout.PREFIX))
        lib.clearIcloudSynced(); lib.pruneIcloudSynced(999)
        assertEquals(0, go().copied)
        // arriva la seconda parte: i dati che mancavano e una foto nuova; la terza è ancora in caricamento
        second(dir)
        File(dir, "takeout-20260601T000000Z-1-003.zip").writeText("PK in caricamento")
        assertEquals(1, Takeout(archives()).problems.size)
        assertEquals(1, go().copied)
        val s = row("senza-dati.jpg")
        assertEquals(0L, s.long("taken_guess")); assertEquals(utc("2023-03-05T12:00:00Z").toDouble(), s.double("taken"))
        assertEquals(5, dest.files.size)
    }

    @Test
    fun localArchives() {
        val dir = Files.createTempDirectory("takeout").toFile()
        try { sync({ dir.listFiles()!!.map(::Local) }, dir) } finally { dir.deleteRecursively() }
    }

    @Test
    fun cloudArchives() {
        val bin = System.getenv("RCLONE_SERVE_BIN") ?: System.getenv("RCLONE_BIN")
        if (bin == null) return println("RCLONE_BIN assente: prova saltata")
        val tmp = Files.createTempDirectory("takeout").toFile()
        val dir = File(tmp, "drive/Takeout").apply { mkdirs() }
        val r = Rclone(bin, File(tmp, "rclone.conf"), File(tmp, "work"), { "segreto" })
        try {
            r.call("config/create", params = arrayOf("name" to "drive_1", "type" to "alias", "parameters" to mapOf("remote" to File(tmp, "drive").path)))
            sync({ r.archives("drive_1", "Takeout") }, dir)
        } finally { r.stop(); tmp.deleteRecursively() }
    }

    @Test
    fun hugeAndBrokenArchives() {
        val f = File.createTempFile("takeout", ".zip")
        try {
            // più di 65.535 file: indice zip64
            ZipOutputStream(f.outputStream()).use { z -> z.setLevel(0); repeat(66_000) { z.putNextEntry(ZipEntry("Takeout/Google Foto/a/$it.jpg")); z.write(it and 1); z.write(it shr 8); z.write(it); z.closeEntry() } }
            assertEquals(66_000, ZipIndex.read(Local(f)).size)
            assertNotNull(Takeout(listOf(Local(f))).items.last().open().use { it.readBytes() })
            // un byte cambiato: la foto non passa per buona
            zip(f, "Takeout/Google Foto/a/1.jpg" to photo(9), stored = true)
            java.io.RandomAccessFile(f, "rw").use { it.seek(1000); val b = it.read(); it.seek(1000); it.write(b xor 1) }
            assertFailsWith<java.io.IOException> { Takeout(listOf(Local(f))).items[0].open().use { it.readBytes() } }
        } finally { f.delete() }
    }
}
