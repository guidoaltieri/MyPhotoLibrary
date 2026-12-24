package io.github.guidoaltieri.myphotolibrary

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.doubleClick
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pinch
import androidx.compose.ui.test.swipe
import androidx.test.core.app.ApplicationProvider
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.asImage
import coil3.decode.DataSource
import coil3.fetch.FetchResult
import coil3.fetch.Fetcher
import coil3.fetch.ImageFetchResult
import coil3.request.Options
import com.github.takahirom.roborazzi.captureRoboImage
import io.github.guidoaltieri.myphotolibrary.core.MediaMeta
import io.github.guidoaltieri.myphotolibrary.data.FaceThumb
import io.github.guidoaltieri.myphotolibrary.data.Full
import io.github.guidoaltieri.myphotolibrary.data.Thumb
import io.github.guidoaltieri.myphotolibrary.ui.AppContent
import io.github.guidoaltieri.myphotolibrary.ui.LocalNav
import io.github.guidoaltieri.myphotolibrary.ui.LocalRepo
import io.github.guidoaltieri.myphotolibrary.ui.Nav
import io.github.guidoaltieri.myphotolibrary.ui.Screen
import io.github.guidoaltieri.myphotolibrary.ui.theme.AppTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File

/**
 * Le schermate principali nei tre temi, con una fototeca finta. Le immagini finiscono in
 * app/build/schermate; con SAMPLE_PHOTOS=cartella si usano foto vere al posto delle sfumature.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w411dp-h891dp-420dpi")
class ScreenshotTest {
    @get:Rule val compose = createAndroidComposeRule<androidx.activity.ComponentActivity>()

    private val app: App get() = ApplicationProvider.getApplicationContext()
    private val samples = System.getenv("SAMPLE_PHOTOS")?.let { File(it).listFiles()?.sorted() }.orEmpty()
    private val cache = HashMap<Int, Bitmap>()

    private fun picture(n: Int): Bitmap = cache.getOrPut(n % 24) {
        samples.getOrNull((n % 24) % maxOf(1, samples.size))?.let { return@getOrPut BitmapFactory.decodeFile(it.path) }
        Bitmap.createBitmap(600, 450, Bitmap.Config.ARGB_8888).also { b ->
            val hsv = { h: Float, v: Float -> android.graphics.Color.HSVToColor(floatArrayOf(h % 360, 0.55f, v)) }
            Canvas(b).drawPaint(Paint().apply { shader = LinearGradient(0f, 0f, 600f, 450f, hsv(n * 47f, 0.95f), hsv(n * 47f + 60, 0.5f), Shader.TileMode.CLAMP) })
        }
    }

    private inner class Fake<T : Any>(val n: (T) -> Int) : Fetcher.Factory<T> {
        override fun create(data: T, options: Options, imageLoader: ImageLoader) = object : Fetcher {
            override suspend fun fetch(): FetchResult = if (asleep) throw java.io.IOException("l'app del cloud dorme") else ImageFetchResult(picture(n(data)).asImage(), false, DataSource.MEMORY)
        }
    }

    @Volatile private var asleep = false
    private val nav = Nav()

    @Before
    fun library() {
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(app).components {
            add(Fake<Thumb> { it.item.id.toInt() }, Thumb::class)
            add(Fake<Full> { it.item.id.toInt() }, Full::class)
            add(Fake<FaceThumb> { it.face.id.toInt() }, FaceThumb::class)
        }.build())
        val lib = app.repo.lib
        val src = lib.sources().first().id
        val places = listOf("Roma" to (41.9 to 12.5), "Ostia" to (41.73 to 12.28), "Firenze" to (43.77 to 11.25), "Napoli" to (40.85 to 14.27))
        lib.db.transaction {
            for (i in 0 until 360) {
                val (place, at) = places[i / 30 % 4]
                val t = 1_640_000_000.0 + i / 6 * 7 * 86400.0 + i % 6 * 3000
                lib.upsert(src, "content://prova/$i", "IMG_$i.JPG", "DCIM/IMG_$i.JPG", MediaMeta(kind = if (i % 17 == 0) "video" else "photo", taken = t, mtime = t,
                    filesize = 1000, width = 4032, height = 3024, duration = if (i % 17 == 0) 34.0 else null, lat = at.first, lon = at.second, make = "Apple", model = "iPhone 15"), "1")
            }
            lib.db.exec("UPDATE media SET place = CASE WHEN lat > 43 THEN 'Firenze' WHEN lat < 41 THEN 'Napoli' WHEN lat < 41.8 THEN 'Ostia' ELSE 'Roma' END")
        }
        lib.toggleFavorite(listOf(360L, 355L, 340L, 200L, 120L))
        for ((n, r) in listOf("Vacanze al mare" to 100L..140L, "Compleanno" to 200L..215L, "Montagna" to 300L..330L)) lib.addToAlbum(lib.createAlbum(n), r.toList())
        lib.addSource("folder", "Foto · Infomaniak kDrive", io.github.guidoaltieri.myphotolibrary.data.CloudManager.tree("kdrive_1", "Foto").toString(), io.github.guidoaltieri.myphotolibrary.data.CloudManager.AUTHORITY)
    }

    private fun show(theme: String) {
        compose.setContent {
            AppTheme(theme) {
                CompositionLocalProvider(LocalRepo provides app.repo, LocalNav provides nav) {
                    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) { AppContent(true) {} }
                }
            }
        }
        settle()
    }

    /** I dati arrivano da altri thread: si aspetta che la schermata smetta di cambiare. */
    private fun settle() = repeat(6) { compose.waitForIdle(); Thread.sleep(120); org.robolectric.shadows.ShadowLooper.idleMainLooper() }

    private fun shot(name: String) { settle(); compose.onRoot().captureRoboImage("build/schermate/$name.png") }
    private fun tap(text: String) { compose.onNodeWithText(text).performClick(); settle() }
    private fun go(s: Screen) { compose.runOnUiThread { nav.go(s) }; settle() }
    private fun back() { compose.runOnUiThread { nav.back() }; settle() }

    private fun tour(theme: String) {
        app.repo.settings.libraryLevel.value = "all"
        show(theme)
        shot("$theme-1-tutte")
        tap("Mesi"); shot("$theme-2-mesi")
        tap("Per te"); shot("$theme-3-perte")
        tap("Raccolte"); shot("$theme-4-raccolte")
        tap("Cerca"); shot("$theme-5-cerca")
        go(Screen.Clouds); shot("$theme-6-cloud"); back()
        go(Screen.CloudLogin("proton")); shot("$theme-7-accesso"); back()
        go(Screen.Settings); shot("$theme-8-preferenze"); back()
        go(Screen.Viewer((1L..360L).toList(), 352)); shot("$theme-9-visore"); back()
    }

    @Test fun light() = tour("light")
    @Test fun dark() = tour("dark")
    @Test fun black() = tour("black")

    @Test fun otherScreens() {
        app.repo.settings.libraryLevel.value = "years"
        show("light")
        shot("altre-anni")
        tap("Giorni"); shot("altre-giorni")
        go(Screen.Sources); shot("altre-sorgenti"); back()
        go(Screen.ICloud); shot("altre-icloud"); back()
        go(Screen.GooglePhotos); shot("altre-google"); back()
        go(Screen.Import); shot("altre-importa"); back()
        go(Screen.Grid("favorites", "Preferiti")); shot("altre-preferiti"); back()
        go(Screen.Album(1)); shot("altre-album"); back()
        go(Screen.Editor(20)); shot("altre-editor"); back()
        go(Screen.CloudLogin("gdrive")); shot("altre-gdrive"); back()
    }

    /** Quanta parte dello schermo non è nera. */
    private fun lit(name: String, over: Int = 90): Double { settle(); return litNow(name, over) }

    private fun litNow(name: String, over: Int): Double {
        compose.onRoot().captureRoboImage("build/schermate/$name.png")
        val b = BitmapFactory.decodeFile("build/schermate/$name.png")
        var n = 0; var on = 0
        for (y in b.height / 4 until b.height * 3 / 4 step 12) for (x in 0 until b.width step 12) {
            val p = b.getPixel(x, y); n++
            if (android.graphics.Color.red(p) + android.graphics.Color.green(p) + android.graphics.Color.blue(p) > over) on++
        }
        return on.toDouble() / n
    }

    /** Ingrandendo con le dita (o con due tocchi) la foto resta visibile anche dopo averle alzate. */
    @Test fun zoomedPhotoStaysVisible() {
        show("black")
        go(Screen.Viewer((1L..360L).toList(), 352))
        val before = lit("zoom-1-prima")
        compose.onRoot().performTouchInput { pinch(center - Offset(40f, 0f), center - Offset(300f, 0f), center + Offset(40f, 0f), center + Offset(300f, 0f)) }
        val pinched = lit("zoom-2-pizzico")
        assertTrue("dopo il pizzico: $before -> $pinched", pinched > before + 0.1)
        compose.onRoot().performTouchInput { swipe(center, center + Offset(120f, 60f)) }
        assertTrue("dopo lo spostamento", lit("zoom-3-spostata") > before)
        compose.onRoot().performTouchInput { doubleClick() }
        assertEquals("dimensione normale", before, lit("zoom-4-normale"), 0.05)
        compose.onRoot().performTouchInput { doubleClick() }
        compose.onRoot().performTouchInput { swipe(center, center + Offset(60f, 0f)) }
        assertTrue("dopo due tocchi", lit("zoom-5-due-tocchi") > before + 0.1)
    }

    /** App di un cloud (come kDrive) che appena avviata non risponde: la prima richiesta va persa. */
    class SleepyCloud : android.content.ContentProvider() {
        var calls = 0
        override fun onCreate() = true
        override fun query(uri: android.net.Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): android.database.Cursor? =
            if (++calls < 2) null else android.database.MatrixCursor(p)
        override fun getType(uri: android.net.Uri): String? = null
        override fun insert(uri: android.net.Uri, v: android.content.ContentValues?): android.net.Uri? = null
        override fun delete(uri: android.net.Uri, s: String?, a: Array<String>?) = 0
        override fun update(uri: android.net.Uri, v: android.content.ContentValues?, s: String?, a: Array<String>?) = 0
    }

    /** Le miniature non arrivate perché l'app del cloud dormiva compaiono quando si sveglia, anche dopo aver finito i tentativi. */
    @Test fun missedThumbsComeBackWhenTheCloudWakes() {
        val cloud = org.robolectric.Robolectric.setupContentProvider(SleepyCloud::class.java, "prova.cloud.documents")
        val tree = android.provider.DocumentsContract.buildTreeDocumentUri("prova.cloud.documents", "radice")
        val lib = app.repo.lib
        val id = lib.addSource("folder", "kDrive", tree.toString())
        lib.db.exec("UPDATE sources SET last_scan=? WHERE id=?", listOf(io.github.guidoaltieri.myphotolibrary.core.Library.now(), id))
        app.repo.settings.libraryLevel.value = "all"
        asleep = true
        show("black")
        val before = lit("sveglia-1-prima", 180)
        repeat(5) { org.robolectric.shadows.ShadowLooper.idleMainLooper(70, java.util.concurrent.TimeUnit.SECONDS); compose.mainClock.advanceTimeBy(70_000); settle() }
        assertEquals("tentativi finiti", before, lit("sveglia-2-dorme", 180), 0.05)
        asleep = false
        app.repo.scanAtStart()
        val until = System.currentTimeMillis() + 20_000
        while (app.repo.awake.value == 0 && System.currentTimeMillis() < until) { Thread.sleep(100); org.robolectric.shadows.ShadowLooper.idleMainLooper() }
        assertTrue("l'app del cloud è stata svegliata", app.repo.awake.value > 0 && cloud.calls >= 2)
        settle()
        assertTrue("miniature visibili", lit("sveglia-3-dopo", 180) > before + 0.3)
    }

    /**
     * Con 60.000 foto e una scansione in corso (la fototeca cambia di continuo) l'elenco compare e, tornando da una
     * foto o cambiando vista, c'è subito: niente schermo vuoto mentre si rilegge.
     */
    @Test fun largeLibraryIsNeverBlank() {
        val lib = app.repo.lib
        lib.db.transaction {
            lib.db.exec("WITH RECURSIVE n(i) AS (SELECT 1000 UNION ALL SELECT i + 1 FROM n WHERE i < 61000) " +
                "INSERT INTO media(source_id, path, name, relpath, kind, taken, flags) " +
                "SELECT 1, 'content://grande/' || i, 'IMG_' || i || '.JPG', 'DCIM/IMG_' || i || '.JPG', 'photo', 1000000000 + i * 9000.0, '' FROM n")
        }
        app.repo.settings.libraryLevel.value = "all"
        val storm = Thread { try { while (true) { app.repo.changed(); Thread.sleep(100) } } catch (e: InterruptedException) {} }.apply { start() }
        try {
            val t = System.currentTimeMillis()
            show("black")
            fun wait(what: String, ok: () -> Boolean) {
                while (!ok() && System.currentTimeMillis() - t < 40_000) { Thread.sleep(50); org.robolectric.shadows.ShadowLooper.idleMainLooper() }
                assertTrue(what, ok()); println("$what: ${System.currentTimeMillis() - t} ms")
            }
            wait("prime foto") { app.repo.timeline.shown.value != null }
            assertTrue("prime foto visibili", lit("grande-1-prime", 180) > 0.5)
            wait("tutte le foto") { app.repo.timeline.shown.value?.complete == true }
            settle()
            val last = app.repo.timeline.shown.value!!.items
            assertEquals(60_361, last.size)
            assertTrue("tutte visibili", lit("grande-2-tutte", 180) > 0.5)
            go(Screen.Viewer(listOf(352L), 0))
            compose.runOnUiThread { nav.back() }
            fun now(name: String): Double { repeat(3) { compose.waitForIdle(); org.robolectric.shadows.ShadowLooper.idleMainLooper() }; return litNow(name, 180) }
            assertTrue("tornando da una foto", now("grande-3-ritorno") > 0.5)
            for (v in listOf("Giorni", "Mesi", "Anni", "Tutte")) {
                compose.onNodeWithText(v).performClick(); compose.mainClock.advanceTimeBy(400)
                assertTrue("vista $v", now("grande-4-$v") > 0.4)
            }
        } finally { storm.interrupt(); storm.join() }
    }

    /** Da una vista all'altra e tornando da una foto si resta sullo stesso periodo. */
    @Test fun navigationKeepsThePlace() {
        app.repo.settings.libraryLevel.value = "years"
        show("light")
        tap("2022"); compose.onNodeWithText("Gennaio 2022").assertExists()
        tap("Gennaio 2022")
        compose.onNodeWithText("Mostra tutte").assertDoesNotExist()
        val days = app.repo.settings.libraryLevel.value
        assertEquals("days", days)
        tap("Mesi"); compose.onNodeWithText("Gennaio 2022").assertExists()
        tap("Anni"); compose.onNodeWithText("2022").assertExists()
        // una foto nuova mentre si guarda il 2022 non deve spostare la vista
        app.repo.lib.upsert(1, "content://prova/nuova", "N.JPG", "DCIM/N.JPG", MediaMeta(kind = "photo", taken = 1_790_000_000.0, mtime = 1.0, filesize = 1, width = 1, height = 1), "1")
        app.repo.changed(); settle()
        compose.onNodeWithText("2022").assertExists()
        assertTrue(nav.stack.size == 1)
    }
}
