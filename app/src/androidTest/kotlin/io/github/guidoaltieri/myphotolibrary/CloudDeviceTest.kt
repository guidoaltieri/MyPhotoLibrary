package io.github.guidoaltieri.myphotolibrary

import android.media.ExifInterface
import android.net.Uri
import android.provider.DocumentsContract
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import io.github.guidoaltieri.myphotolibrary.data.CloudManager
import io.github.guidoaltieri.myphotolibrary.data.Images
import io.github.guidoaltieri.myphotolibrary.data.Storage
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Un cloud vero (un server WebDAV sul computer che ospita l'emulatore, indirizzo in «dav») usato
 * dall'app su Android: accesso, lettura della cartella, dati e miniature, scrittura, eliminazione.
 */
@RunWith(AndroidJUnit4::class)
class CloudDeviceTest {
    private val app get() = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as App

    @Test
    fun wholeRound() {
        val dav = InstrumentationRegistry.getArguments().getString("dav")
        assumeTrue(dav != null)
        val repo = app.repo
        val clouds = repo.clouds
        assertTrue("rclone manca dall'app", clouds.available)
        val a = clouds.connect(Clouds.byId("webdav")!!, mapOf("url" to dav!!, "user" to "prova", "pass" to "segreta"), {}, { null })
        assertEquals(listOf(a.remote), clouds.accounts().map { it.remote })
        // accessi cifrati su disco
        assertTrue(File(app.filesDir, "clouds/rclone.conf").readText().contains("RCLONE_ENCRYPT_V0"))

        val tree = CloudManager.tree(a.remote, "")
        val src = repo.lib.addSource("folder", "Prova", tree.toString(), CloudManager.AUTHORITY)
        runBlocking { repo.scan(listOf(src)).join() }
        val items = repo.lib.media("source:$src").associateBy { it.name }
        assertEquals(setOf("a.heic", "b.jpg"), items.keys)

        // dati letti scaricando solo l'inizio del file
        val jpg = items.getValue("b.jpg")
        val until = System.currentTimeMillis() + 60_000
        while (System.currentTimeMillis() < until && repo.lib.detail(jpg.id)?.i("taken_guess") != 0) Thread.sleep(300)
        val d = repo.lib.detail(jpg.id)!!
        assertEquals(0, d.i("taken_guess"))
        assertEquals("2019-07-14", io.github.guidoaltieri.myphotolibrary.core.Fmt.dt(d.item.taken).toLocalDate().toString())
        assertEquals(41.9, d.item.lat!!, 0.01)

        // miniature, anche quella incorporata nell'HEIC
        val heic = clouds.thumbnail(items.getValue("a.heic"), 256, download = false)
        assertNotNull("miniatura HEIC", heic)
        assertEquals(320, heic!!.width)
        assertNotNull(Images.thumbnail(app, jpg, 512))
        assertNotNull("foto intera", Images.decode(app, Uri.parse(jpg.path), jpg.name, 2048))

        // modifica dell'EXIF e scrittura
        clouds.edit(Uri.parse(jpg.path)) { f -> ExifInterface(f.path).apply { setAttribute(ExifInterface.TAG_DATETIME_ORIGINAL, "2020:01:02 03:04:05"); saveAttributes() } }
        app.contentResolver.openFileDescriptor(Uri.parse(jpg.path), "r")!!.use {
            assertEquals("2020:01:02 03:04:05", ExifInterface(it.fileDescriptor).getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL))
        }
        val data = ByteArray(3_000_000) { (it * 31).toByte() }
        val w = Storage.target(app, tree).put("2024/07 - Luglio/nuova è.jpg", data.size.toLong()) { it.write(data) }
        assertEquals(data.size.toLong(), w.size)
        assertArrayEquals(data, app.contentResolver.openInputStream(Uri.parse(w.path))!!.use { it.readBytes() })
        DocumentsContract.deleteDocument(app.contentResolver, Uri.parse(w.path))
        assertNull(clouds.rclone.stat(a.remote, "2024/07 - Luglio/nuova è.jpg"))

        clouds.disconnect(a.remote)
        assertTrue(clouds.accounts().isEmpty())
    }
}
