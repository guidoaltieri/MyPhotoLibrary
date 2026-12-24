package io.github.guidoaltieri.myphotolibrary

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import io.github.guidoaltieri.myphotolibrary.data.CloudManager
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Collega un cloud lento con molte foto e lo legge; poi tools/prova-avvio.sh riapre l'app da spenta. */
@RunWith(AndroidJUnit4::class)
class ColdStartPrepare {
    @Test
    fun prepare() {
        val dav = InstrumentationRegistry.getArguments().getString("davlento")
        assumeTrue(dav != null)
        val repo = (InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as App).repo
        val a = repo.clouds.connect(Clouds.byId("webdav")!!, mapOf("url" to dav!!, "user" to "prova", "pass" to "segreta"), {}, { null })
        val src = repo.lib.addSource("folder", "Lento", CloudManager.tree(a.remote, "").toString(), CloudManager.AUTHORITY)
        val scan = repo.scan(listOf(src))
        val until = System.currentTimeMillis() + 90_000
        while (System.currentTimeMillis() < until && repo.lib.source(src)?.lastScan == null) Thread.sleep(200)
        assertTrue(repo.lib.media("source:$src").size >= 600)
        repo.updater.auto = false                              // l'avviso di una nuova versione coprirebbe le foto
        repo.settings.libraryLevel.value = "all"
        repo.settings.theme.value = "black"
        repo.settings.columns.value = 4
        scan.cancel()
        runBlocking { kotlinx.coroutines.delay(500) }          // le preferenze arrivano su disco
    }
}
