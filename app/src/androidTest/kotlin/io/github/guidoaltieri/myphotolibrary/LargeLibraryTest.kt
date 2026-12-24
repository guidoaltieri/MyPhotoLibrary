package io.github.guidoaltieri.myphotolibrary

import android.os.Bundle
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.guidoaltieri.myphotolibrary.core.Library
import io.github.guidoaltieri.myphotolibrary.data.AndroidDb
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Tempi con 62.000 foto sul vero SQLite di Android: riga per riga con una mappa (com'era) e con la lettura di adesso. */
@RunWith(AndroidJUnit4::class)
class LargeLibraryTest {
    private val ins = InstrumentationRegistry.getInstrumentation()

    private fun <T> timed(what: String, block: () -> T): Pair<T, Long> {
        val t = System.nanoTime()
        val r = block()
        val ms = (System.nanoTime() - t) / 1_000_000
        ins.sendStatus(0, Bundle().apply { putString("stream", "\nGRANDE $what: $ms ms") })
        return r to ms
    }

    @Test
    fun readsTheWholeLibraryQuickly() {
        val ctx = ins.targetContext
        ctx.deleteDatabase("grande.db")
        val lib = Library(AndroidDb(ctx, "grande.db"))
        val sid = lib.addSource("folder", "kDrive", "content://cloud/1")
        val exif = "x".repeat(700)
        lib.db.exec("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 62000) " +
            "INSERT INTO media(source_id, path, name, relpath, kind, taken, mtime, added, width, height, filesize, lat, lon, place, exif, flags) " +
            "SELECT $sid, 'content://com.infomaniak.drive.documents/tree/123456%2F789/document/123456%2F789%2F' || i, 'IMG_' || i || '.HEIC', '2014/04/IMG_' || i || '.HEIC', " +
            "'photo', 1000000000 + (i * 7919 % 62000) * 8000.0, 1.0, 1.0, 4032, 3024, 2000000, 41.9, 12.5, 'Roma, Lazio, Italia', '$exif', '' FROM n")
        val (old, before) = timed("lettura com'era") {
            lib.db.query("SELECT strftime('%Y-%m-%d', taken, 'unixepoch', 'localtime') AS g, ${Library.LIST_COLUMNS} FROM media ORDER BY taken, id").map { it["g"]; Library.toItem(it) }
        }
        val (first, soon) = timed("più recenti") { lib.latest(600) }
        val (all, after) = timed("lettura adesso") { lib.all() }
        timed("gruppi delle tre viste") { for (l in listOf("year", "month", "day")) Library.group(all, l) }
        assertEquals(old, all)
        assertEquals(all.takeLast(600), first)
        assertTrue("più recenti: $soon ms", soon < 1000)
        assertTrue("prima $before ms, adesso $after ms", after < before)
        ctx.deleteDatabase("grande.db")
    }
}
