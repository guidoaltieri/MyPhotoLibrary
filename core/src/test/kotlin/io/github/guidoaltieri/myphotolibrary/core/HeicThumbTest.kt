package io.github.guidoaltieri.myphotolibrary.core

import java.io.File
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class HeicThumbTest {
    private fun file(name: String) = javaClass.getResourceAsStream("/$name")!!.use { it.readBytes() }

    @Test
    fun extractsEmbeddedThumbnail() {
        val f = file("con_miniatura.heic")
        var bytes = 0
        val t = assertNotNull(HeicThumb.extract { p, n -> f.copyOfRange(p.toInt().coerceAtMost(f.size), (p.toInt() + n).coerceAtMost(f.size)).also { bytes += it.size } })
        assertTrue(t.size < 40_000, "${t.size}")
        System.getenv("HEIC_OUT")?.let { File(it).writeBytes(t) }     // per aprirlo con un altro programma
        assertNull(HeicThumb.extract { p, n -> file("senza_miniatura.heic").let { it.copyOfRange(p.toInt().coerceAtMost(it.size), (p.toInt() + n).coerceAtMost(it.size)) } })
    }

    @Test
    fun damagedFilesGiveNothing() {
        val f = file("con_miniatura.heic")
        val rnd = Random(3)
        repeat(3000) {
            val b = f.copyOf()
            repeat(4) { b[rnd.nextInt(700)] = rnd.nextInt(256).toByte() }
            HeicThumb.extract { p, n -> if (p < 0 || p > b.size) ByteArray(0) else b.copyOfRange(p.toInt(), minOf(b.size.toLong(), p + n).toInt()) }
        }
        assertNull(HeicThumb.extract { _, _ -> ByteArray(0) })
    }
}
