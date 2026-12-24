package io.github.guidoaltieri.myphotolibrary.data

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.provider.MediaStore
import coil3.ImageLoader
import coil3.asImage
import coil3.decode.DataSource
import coil3.fetch.FetchResult
import coil3.fetch.Fetcher
import coil3.fetch.ImageFetchResult
import coil3.key.Keyer
import coil3.request.Options
import io.github.guidoaltieri.myphotolibrary.core.Face
import io.github.guidoaltieri.myphotolibrary.core.Item
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.io.IOException

/** Miniatura di un elemento (con le modifiche applicate, se ce ne sono). */
data class Thumb(val item: Item, val size: Int = 256) {
    companion object {
        /** Dimensione della miniatura per una cella di [cellPx] pixel fisici. */
        fun sizeFor(cellPx: Int) = if (cellPx <= 320) 256 else 512
    }
}

/** Immagine per il visore con lato lungo ≤ [maxSide] (0 = piena risoluzione), modifiche comprese. */
data class Full(val item: Item, val maxSide: Int, val applyEdits: Boolean = true)

/** Volto ritagliato (copertine delle persone). */
data class FaceThumb(val face: Face, val item: Item, val size: Int = 256)

/**
 * Le immagini sullo schermo hanno la precedenza sul cloud: i lavori di sottofondo che scaricano
 * (duplicati, dati delle foto, volti) aspettano qui che siano arrivate.
 */
object OnScreen {
    private val loading = java.util.concurrent.atomic.AtomicInteger()
    @Volatile private var last = 0L

    suspend fun <T> load(block: suspend () -> T): T {
        loading.incrementAndGet()
        try { return block() } finally { last = System.currentTimeMillis(); loading.decrementAndGet() }
    }

    /** Aspetta che non si stia caricando niente da [QUIET] ms; non più di [max] ms, se il cloud non risponde. */
    suspend fun idle(max: Long = 120_000) {
        val end = System.currentTimeMillis() + max
        while (System.currentTimeMillis().let { it < end && (loading.get() > 0 || it - last < QUIET) }) delay(150)
    }

    private const val QUIET = 800L
}

/** La foto si legge dalla rete (cloud collegato o app di un cloud), non dalla memoria del telefono. */
fun Item.isRemote(): Boolean = Uri.parse(path).let { it.authority != MediaStore.AUTHORITY && Storage.isCloud(it) }

/** Recupero delle immagini per Coil. */
class MediaFetcher(private val limiter: Semaphore, private val load: () -> Bitmap?) : Fetcher {
    override suspend fun fetch(): FetchResult {
        val b = OnScreen.load { limiter.withPermit { withContext(Dispatchers.IO) { load() } } } ?: throw IOException("Immagine non leggibile")
        return ImageFetchResult(image = b.asImage(), isSampled = true, dataSource = DataSource.DISK)
    }

    companion object {
        // poche alla volta: scorrendo veloce non si accumula lavoro inutile. File separate, così un cloud
        // lento non blocca le foto del telefono e la foto aperta non aspetta le miniature
        private val local = Semaphore(4)
        private val remote = Semaphore(6)
        private val full = Semaphore(3)
        fun thumbs(i: Item) = if (i.isRemote()) remote else local
    }

    class ThumbFactory(private val ctx: Context) : Fetcher.Factory<Thumb> {
        override fun create(data: Thumb, options: Options, imageLoader: ImageLoader): Fetcher = MediaFetcher(thumbs(data.item)) {
            val b = Images.thumbnail(ctx, data.item, data.size)
            if (b != null && data.item.isRemote()) (ctx.applicationContext as io.github.guidoaltieri.myphotolibrary.App).repo.lib.fillDhash(data.item.id) { Images.dhash(b) }
            if (b != null && !data.item.edits.isNullOrEmpty()) Images.render(b, data.item.edits) else b
        }
    }

    class FullFactory(private val ctx: Context) : Fetcher.Factory<Full> {
        override fun create(data: Full, options: Options, imageLoader: ImageLoader): Fetcher = MediaFetcher(full) {
            val b = Images.open(ctx, data.item, data.maxSide)
            if (b != null && data.applyEdits && !data.item.edits.isNullOrEmpty()) Images.render(b, data.item.edits) else b
        }
    }

    class FaceFactory(private val ctx: Context) : Fetcher.Factory<FaceThumb> {
        override fun create(data: FaceThumb, options: Options, imageLoader: ImageLoader): Fetcher = MediaFetcher(thumbs(data.item)) {
            Images.faceCrop(ctx, data.item, data.face.x, data.face.y, data.face.w, data.face.h, data.size)
        }
    }
}

class ThumbKeyer : Keyer<Thumb> {
    override fun key(data: Thumb, options: Options) = "t:${data.item.path}:${data.size}:${data.item.mtime}:${data.item.edits?.hashCode()}"
}

class FullKeyer : Keyer<Full> {
    override fun key(data: Full, options: Options) =
        "f:${data.item.path}:${data.maxSide}:${data.item.mtime}:${if (data.applyEdits) data.item.edits?.hashCode() else 0}"
}

class FaceKeyer : Keyer<FaceThumb> {
    override fun key(data: FaceThumb, options: Options) = "v:${data.face.id}:${data.size}"
}
