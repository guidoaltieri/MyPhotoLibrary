package io.github.guidoaltieri.myphotolibrary.data

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.ProxyFileDescriptorCallback
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import android.system.ErrnoException
import android.system.OsConstants
import androidx.exifinterface.media.ExifInterface
import io.github.guidoaltieri.myphotolibrary.App
import io.github.guidoaltieri.myphotolibrary.BuildConfig
import io.github.guidoaltieri.myphotolibrary.MainActivity
import io.github.guidoaltieri.myphotolibrary.R
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import io.github.guidoaltieri.myphotolibrary.core.HeicThumb
import io.github.guidoaltieri.myphotolibrary.core.ICloudSync
import io.github.guidoaltieri.myphotolibrary.core.Item
import io.github.guidoaltieri.myphotolibrary.core.MediaInfo
import io.github.guidoaltieri.myphotolibrary.core.Rclone
import io.github.guidoaltieri.myphotolibrary.core.basename
import io.github.guidoaltieri.myphotolibrary.core.dirname
import io.github.guidoaltieri.myphotolibrary.core.extension
import kotlinx.coroutines.flow.MutableStateFlow
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.OutputStream
import java.security.MessageDigest
import java.util.concurrent.ExecutorCompletionService
import java.util.concurrent.Executors
import kotlin.math.max

/**
 * Account dei cloud collegati direttamente (senza la loro app). Ogni file ha un indirizzo
 * «content://» del nostro [CloudProvider]: il resto dell'app lo usa come un file qualsiasi.
 */
class CloudManager(private val ctx: Context, private val log: (String) -> Unit) {
    data class Account(val remote: String, val provider: Clouds.Provider, val label: String)

    private val prefs = ctx.getSharedPreferences("clouds", Context.MODE_PRIVATE)
    private val secrets = Secrets(ctx, "cloud-config", "clouds")
    private val config = File(ctx.filesDir, "clouds/rclone.conf")

    /** Chiave che cifra gli accessi salvati: casuale, custodita dal Keystore del telefono. */
    private fun secret(): String = secrets.password ?: run {
        // chiave persa (es. ripristino su un altro telefono): il vecchio file non si può più aprire
        if (config.exists()) config.renameTo(File(config.path + ".illeggibile"))
        val b = ByteArray(32).also { java.security.SecureRandom().nextBytes(it) }
        android.util.Base64.encodeToString(b, android.util.Base64.NO_WRAP or android.util.Base64.URL_SAFE).also { secrets.password = it }
    }

    val rclone = Rclone(File(ctx.applicationInfo.nativeLibraryDir, "librclone.so").path, config, File(ctx.cacheDir, "clouds"), ::secret, log = log)

    val available: Boolean get() = File(ctx.applicationInfo.nativeLibraryDir, "librclone.so").exists()

    /** Cresce quando si collega o scollega un account. */
    val version = MutableStateFlow(0)

    /** Account collegati, senza avviare rclone (i nomi sono salvati a parte). */
    fun accounts(): List<Account> = prefs.all.mapNotNull { (k, v) ->
        if (!k.startsWith("label:")) return@mapNotNull null
        val remote = k.removePrefix("label:")
        Account(remote, Clouds.ofRemote(remote) ?: return@mapNotNull null, v as? String ?: remote)
    }.sortedBy { it.label.lowercase() }

    fun account(remote: String): Account? = accounts().firstOrNull { it.remote == remote }

    /** Collega un account (bloccante: può aspettare l'accesso nel browser). */
    fun connect(p: Clouds.Provider, values: Map<String, String>, openLink: (String) -> Unit, ask: (Rclone.Question) -> String?): Account {
        secret()
        val remote = Clouds.newRemote(p, accounts().map { it.remote } + rclone.remotes())
        log("Collegamento a ${p.name}")
        rclone.connect(p, remote, values, openLink, ask)
        // secondo account dello stesso servizio: si distingue con l'email o un numero
        val same = accounts().count { it.provider.id == p.id }
        val who = listOf("email", "user", "username").firstNotNullOfOrNull { values[it]?.trim()?.takeIf(String::isNotEmpty) }
        val label = if (same == 0) p.name else "${p.name} (${who ?: (same + 1).toString()})"
        prefs.edit().putString("label:$remote", label).apply()
        version.value++
        notifyRoots()
        return Account(remote, p, label)
    }

    fun disconnect(remote: String) {
        try { rclone.disconnect(remote) } catch (e: IOException) { log("Scollegamento: ${e.message}") }
        prefs.edit().remove("label:$remote").apply()
        version.value++
        notifyRoots()
    }

    private fun notifyRoots() = ctx.contentResolver.notifyChange(DocumentsContract.buildRootsUri(AUTHORITY), null)

    companion object {
        const val AUTHORITY = "${BuildConfig.APPLICATION_ID}.cloud"

        fun isOurs(uri: Uri) = uri.authority == AUTHORITY

        /** Documento «account:percorso». */
        fun docId(remote: String, path: String) = "$remote:$path"
        fun remote(docId: String) = docId.substringBefore(":")
        fun path(docId: String) = docId.substringAfter(":", "")

        fun tree(remote: String, path: String): Uri = DocumentsContract.buildTreeDocumentUri(AUTHORITY, docId(remote, path))
        fun file(tree: Uri, remote: String, path: String): Uri = DocumentsContract.buildDocumentUriUsingTree(tree, docId(remote, path))
        /** (account, percorso) di un file o di una cartella nostri. */
        fun parse(uri: Uri): Pair<String, String> {
            val id = if (DocumentsContract.isTreeUri(uri) && uri.pathSegments.size < 4) DocumentsContract.getTreeDocumentId(uri) else DocumentsContract.getDocumentId(uri)
            return remote(id) to path(id)
        }
    }

    // --- cartelle --------------------------------------------------------------------------------

    /**
     * Foto e video di una cartella e delle sottocartelle, leggendone più d'una alla volta. Stesso
     * contratto di [Storage.walkTree]: [onFolder] riceve i file di ogni cartella appena letta.
     */
    fun walk(tree: Uri, cancelled: () -> Boolean, trace: (String) -> Unit, onFolder: ((String, List<Storage.DocFile>) -> Unit)?): Storage.Listing {
        val (remote, root) = parse(tree)
        if (account(remote) == null) return Storage.Listing(emptyList(), 0, "l'account non è più collegato")
        val pool = Executors.newFixedThreadPool(LISTERS)
        val done = ExecutorCompletionService<Pair<String, Result<List<Rclone.Entry>>>>(pool)
        fun full(rel: String) = listOf(root, rel).filter { it.isNotEmpty() }.joinToString("/")
        fun submit(rel: String) = done.submit {
            var r = runCatching { rclone.list(remote, full(rel)) }
            if (r.isFailure && !cancelled()) { Thread.sleep(1500); r = runCatching { rclone.list(remote, full(rel)) } }
            rel to r
        }
        val out = ArrayList<Storage.DocFile>()
        var pending = 1; var failed = 0
        submit("")
        try {
            while (pending > 0) {
                if (cancelled()) return Storage.Listing(out, failed + pending, null)
                val f = done.poll(500, java.util.concurrent.TimeUnit.MILLISECONDS) ?: continue
                pending--
                val (rel, res) = f.get()
                val entries = res.getOrElse { e ->
                    trace("«${rel.ifEmpty { "/" }}»: ${e.message}")
                    if (rel.isEmpty()) return Storage.Listing(emptyList(), 0, e.message ?: "non risponde")
                    failed++
                    null
                } ?: continue
                val here = ArrayList<Storage.DocFile>()
                for (e in entries) {
                    if (e.name.startsWith(".") || e.name.startsWith("@") || e.name.startsWith("#")) continue
                    val childRel = if (rel.isEmpty()) e.name else "$rel/${e.name}"
                    if (e.isDir) { submit(childRel); pending++ }
                    else if (MediaInfo.isMedia(e.name)) here += Storage.DocFile(file(tree, remote, e.path), e.name, childRel, e.size, e.mtime)
                }
                if (onFolder != null) onFolder(rel, here) else out += here
            }
        } finally {
            pool.shutdownNow()
        }
        return Storage.Listing(out, failed, null)
    }

    /** La sorgente che è già questa stessa cartella, collegata tramite l'app del servizio: i file a campione coincidono. */
    fun sameFolder(remote: String, path: String): io.github.guidoaltieri.myphotolibrary.core.Source? {
        val lib = (ctx.applicationContext as App).repo.lib
        return lib.sources().firstOrNull { s ->
            if (s.kind != "folder" || s.provider == AUTHORITY || !Storage.isCloud(Uri.parse(s.path))) return@firstOrNull false
            val files = lib.sampleFiles(s.id, 6)
            files.size >= 3 && files.count { (rel, size) ->
                try { rclone.stat(remote, listOf(path, rel).filter { it.isNotEmpty() }.joinToString("/"))?.size == size } catch (e: IOException) { false }
            } >= files.size - 1
        }
    }

    /** Fa passare [s] al collegamento diretto, senza perdere niente di ciò che la fototeca ne sa. */
    fun takeOver(s: io.github.guidoaltieri.myphotolibrary.core.Source, remote: String, path: String, name: String) {
        val repo = (ctx.applicationContext as App).repo
        val tree = tree(remote, path)
        repo.icloud.stop(); repo.google.stop()
        repo.lib.moveSource(s.id, name, tree.toString(), AUTHORITY) { rel -> file(tree, remote, listOf(path, rel).filter { it.isNotEmpty() }.joinToString("/")).toString() }
        try { ctx.contentResolver.releasePersistableUriPermission(Uri.parse(s.path), Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION) } catch (e: Exception) {}
        repo.icloud.schedule(); repo.google.schedule()
    }

    /** Un account come destinazione di importazioni e copie da iCloud: i dati passano senza file sul telefono. */
    inner class Target(private val tree: Uri, private val trace: (String) -> Unit) : ICloudSync.Destination {
        private val remote = parse(tree).first
        private val root = parse(tree).second
        private val listings = HashMap<String, MutableMap<String, Rclone.Entry>>()

        private fun full(rel: String) = listOf(root, rel).filter { it.isNotEmpty() }.joinToString("/")

        private fun children(rel: String): MutableMap<String, Rclone.Entry> = listings.getOrPut(rel) {
            // una cartella che ancora non esiste è vuota; ogni altro errore ferma la copia
            if (rel.isNotEmpty() && children(dirname(rel))[basename(rel)]?.isDir != true) return@getOrPut HashMap()
            try { rclone.list(remote, full(rel)).associateByTo(HashMap()) { it.name } }
            catch (e: IOException) { throw ICloudSync.DestinationError("Cartella «${rel.ifEmpty { "/" }}» non leggibile: ${e.message}") }
        }

        override fun listDirs(rel: String) = children(rel).values.filter { it.isDir }.map { it.name }
        override fun listFiles(rel: String) = children(rel).values.filter { !it.isDir }.associate { it.name to it.size }

        override fun existing(relFile: String): ICloudSync.Written? =
            children(dirname(relFile))[basename(relFile)]?.takeIf { !it.isDir }?.let(::written)

        private fun written(e: Rclone.Entry) = ICloudSync.Written(file(tree, remote, e.path).toString(), e.size, e.mtime)

        override fun put(relFile: String, size: Long?, write: (OutputStream) -> Unit): ICloudSync.Written {
            val t0 = System.currentTimeMillis()
            val e = rclone.put(remote, full(relFile), size, write)
            // le cartelle appena create entrano negli elenchi già letti
            var dir = dirname(relFile)
            children(dir)[e.name] = e
            while (dir.isNotEmpty()) {
                val parent = dirname(dir)
                children(parent).getOrPut(basename(dir)) { Rclone.Entry(full(dir), basename(dir), 0, e.mtime, true) }
                dir = parent
            }
            (System.currentTimeMillis() - t0).let { if (it > 15_000) trace("Scrittura di «$relFile»: ${it / 1000} s") }
            return written(e)
        }
    }

    // --- lettura a pezzi -------------------------------------------------------------------------

    /**
     * Descrittore di un file sul cloud che scarica solo i pezzi letti: basta per EXIF, miniature e
     * video, senza copiare il file sul telefono.
     */
    fun openForReading(uri: Uri): ParcelFileDescriptor {
        val (remote, path) = parse(uri)
        val size = (ctx.applicationContext as App).repo.lib.itemByPath(uri.toString())?.filesize?.takeIf { it > 0 }
            ?: try { rclone.stat(remote, path)?.size } catch (e: IOException) { throw FileNotFoundException(e.message) }
            ?: throw FileNotFoundException(path)
        val thread = HandlerThread("cloud-file").apply { start() }
        val callback = object : ProxyFileDescriptorCallback() {
            private val blocks = object : LinkedHashMap<Long, ByteArray>(16, 0.75f, true) {
                override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Long, ByteArray>) = this.size > MAX_BLOCKS
            }
            private var next = -1L                    // blocco che continuerebbe la lettura precedente
            private var ahead = 1

            override fun onGetSize() = size

            private fun block(n: Long): ByteArray = blocks[n] ?: run {
                // lettura in sequenza (foto intera, video): si chiedono pezzi via via più grandi
                ahead = if (n == next) (ahead * 2).coerceAtMost(MAX_BLOCKS / 2) else 1
                val data = try { rclone.read(remote, path, n * BLOCK, minOf(ahead * BLOCK.toLong(), size - n * BLOCK).toInt()) }
                catch (e: Exception) { throw ErrnoException("read", OsConstants.EIO, e) }
                var i = 0
                while (i * BLOCK < data.size) {
                    blocks[n + i] = data.copyOfRange(i * BLOCK, minOf(data.size, (i + 1) * BLOCK)); i++
                }
                next = n + i
                blocks[n] ?: throw ErrnoException("read", OsConstants.EIO)
            }

            override fun onRead(offset: Long, count: Int, data: ByteArray): Int {
                var done = 0
                while (done < count && offset + done < size) {
                    val p = offset + done
                    val b = block(p / BLOCK)
                    val from = (p % BLOCK).toInt()
                    val n = minOf(count - done, b.size - from)
                    if (n <= 0) break
                    System.arraycopy(b, from, data, done, n)
                    done += n
                }
                return done
            }

            override fun onRelease() { thread.quitSafely() }
        }
        return ctx.getSystemService(StorageManager::class.java)
            .openProxyFileDescriptor(ParcelFileDescriptor.MODE_READ_ONLY, callback, Handler(thread.looper))
    }

    /** Modifica un file sul cloud: si scarica, [edit] lo cambia e si ricarica. L'originale resta finché il nuovo non è arrivato. */
    fun edit(uri: Uri, edit: (File) -> Unit) {
        val (remote, path) = parse(uri)
        val tmp = File.createTempFile("modifica", "." + extension(path), File(ctx.cacheDir, "clouds").apply { mkdirs() })
        try {
            rclone.open(remote, path).use { input -> tmp.outputStream().use { input.copyTo(it, 1 shl 16) } }
            val expected = rclone.stat(remote, path)?.size ?: 0
            if (expected > 0 && tmp.length() != expected) throw IOException("Download incompleto: il file non è stato toccato")
            edit(tmp)
            val e = rclone.put(remote, path, tmp.length()) { out -> tmp.inputStream().use { it.copyTo(out, 1 shl 16) } }
            // la dimensione salvata serve alle letture a pezzi: deve essere subito quella nuova
            (ctx.applicationContext as App).repo.db.exec("UPDATE media SET filesize=?, mtime=? WHERE path=?", listOf(e.size, e.mtime, uri.toString()))
        } finally {
            tmp.delete()
        }
    }

    // --- miniature -------------------------------------------------------------------------------
    private val thumbs = File(ctx.cacheDir, "cloud-thumbs")

    private fun thumbFile(item: Item, size: Int): File {
        val key = MessageDigest.getInstance("SHA-1").digest("${item.path}|${item.filesize}".toByteArray()).joinToString("") { "%02x".format(it) }
        return File(thumbs, "${key.take(2)}/$key-$size.webp")
    }

    /**
     * Miniatura di una foto sul cloud: salvata la prima volta, poi immediata e disponibile anche
     * senza rete. Per le celle normali basta quella incorporata nel file (pochi KB da scaricare).
     */
    fun thumbnail(item: Item, size: Int, download: Boolean): Bitmap? {
        val bucket = if (size <= 256) 256 else if (size <= 512) 512 else 1024
        for (s in listOf(256, 512, 1024).filter { it >= bucket }) {
            val f = thumbFile(item, s)
            if (f.exists()) BitmapFactory.decodeFile(f.path)?.let { return it }
        }
        val uri = Uri.parse(item.path)
        // per le celle grandi vale solo un'incorporata abbastanza nitida (iPhone: 320 px), non i 160 px di molte fotocamere
        val b = (if (bucket <= 512 && !item.isVideo) embedded(uri, item.name)?.takeIf { bucket == 256 || max(it.width, it.height) >= 300 } else null)
            ?: (if (!download) null else if (item.isVideo) Images.videoFrame(ctx, uri, item.duration, bucket) else Images.decode(ctx, uri, item.name, bucket))
            ?: return null
        try {
            val f = thumbFile(item, bucket)
            f.parentFile?.mkdirs()
            val tmp = File.createTempFile("t", ".tmp", f.parentFile)
            @Suppress("DEPRECATION")
            val format = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP
            tmp.outputStream().use { b.compress(format, 82, it) }
            tmp.renameTo(f)
        } catch (e: Exception) {
            // memoria piena: la miniatura si mostra lo stesso
        }
        return b
    }

    /** Null se il file non ha una miniatura; se è la rete a non rispondere l'errore passa (inutile chiedere il file intero). */
    private fun embedded(uri: Uri, name: String): Bitmap? {
        val (remote, path) = parse(uri)
        var offline: IOException? = null
        fun read(p: Long, n: Int): ByteArray = try { rclone.read(remote, path, p, n) } catch (e: IOException) { offline = e; throw e }
        return try { when (extension(name)) {
            "heic", "heif", "hif" -> HeicThumb.extract (::read)?.let { bytes ->
                ImageDecoder.decodeBitmap(ImageDecoder.createSource(java.nio.ByteBuffer.wrap(bytes))) { d, _, _ -> d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE }
            }
            "jpg", "jpeg", "jpe" -> {
                // l'EXIF sta nei primi 64 KB
                val ex = ExifInterface(read(0, 68 * 1024).inputStream())
                ex.thumbnailBitmap?.takeIf { max(it.width, it.height) >= 150 }?.let { t ->
                    val w = ex.getAttributeInt(ExifInterface.TAG_PIXEL_X_DIMENSION, 0); val h = ex.getAttributeInt(ExifInterface.TAG_PIXEL_Y_DIMENSION, 0)
                    Images.orient(unletterbox(t, w, h), ex.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1))
                }
            }
            else -> null
        } } catch (e: Exception) {
            offline?.let { throw it }
            null
        }
    }

    /** Le miniature delle fotocamere sono 160×120 anche per foto 3:2 o 16:9, con bande nere da togliere. */
    private fun unletterbox(b: Bitmap, w: Int, h: Int): Bitmap {
        if (w <= 0 || h <= 0) return b
        val ratio = w.toDouble() / h; val own = b.width.toDouble() / b.height
        return when {
            ratio > own * 1.03 -> (b.width / ratio).toInt().coerceIn(1, b.height).let { nh -> Bitmap.createBitmap(b, 0, (b.height - nh) / 2, b.width, nh) }
            ratio < own / 1.03 -> (b.height * ratio).toInt().coerceIn(1, b.width).let { nw -> Bitmap.createBitmap(b, (b.width - nw) / 2, 0, nw, b.height) }
            else -> b
        }
    }

    /** Spazio occupato dalle miniature; oltre [MAX_THUMBS] si tolgono le più vecchie. */
    fun trimThumbs() {
        val files = thumbs.walkTopDown().filter { it.isFile }.toList()
        var total = files.sumOf { it.length() }
        if (total <= MAX_THUMBS) return
        for (f in files.sortedBy { it.lastModified() }) {
            total -= f.length(); f.delete()
            if (total <= MAX_THUMBS * 8 / 10) break
        }
    }

    fun clearThumbs() { thumbs.deleteRecursively() }
}

private const val LISTERS = 6
private const val BLOCK = 256 * 1024
private const val MAX_BLOCKS = 16
private const val MAX_THUMBS = 600L * 1024 * 1024

/** I cloud collegati come cartelle di Android: li usano la nostra app e, dal selettore di sistema, anche le altre. */
class CloudProvider : DocumentsProvider() {
    private val clouds get() = (context!!.applicationContext as App).repo.clouds

    override fun onCreate() = true

    private inline fun <T> io(block: () -> T): T = try { block() } catch (e: IOException) { throw FileNotFoundException(e.message) }

    override fun queryRoots(projection: Array<out String>?): Cursor {
        val c = MatrixCursor(projection ?: arrayOf(Root.COLUMN_ROOT_ID, Root.COLUMN_DOCUMENT_ID, Root.COLUMN_TITLE, Root.COLUMN_SUMMARY, Root.COLUMN_FLAGS, Root.COLUMN_ICON))
        c.setNotificationUri(context!!.contentResolver, DocumentsContract.buildRootsUri(CloudManager.AUTHORITY))
        for (a in clouds.accounts()) c.newRow().add(Root.COLUMN_ROOT_ID, a.remote).add(Root.COLUMN_DOCUMENT_ID, CloudManager.docId(a.remote, ""))
            .add(Root.COLUMN_TITLE, a.label).add(Root.COLUMN_SUMMARY, "MyPhotoLibrary")
            .add(Root.COLUMN_FLAGS, Root.FLAG_SUPPORTS_CREATE or Root.FLAG_SUPPORTS_IS_CHILD).add(Root.COLUMN_ICON, R.mipmap.ic_launcher)
        return c
    }

    private fun cursor(projection: Array<out String>?) = MatrixCursor(projection ?: arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED, Document.COLUMN_FLAGS))

    private fun MatrixCursor.add(remote: String, e: Rclone.Entry, name: String = e.name) {
        val flags = if (e.isDir) Document.FLAG_DIR_SUPPORTS_CREATE
        else Document.FLAG_SUPPORTS_DELETE or Document.FLAG_SUPPORTS_WRITE or if (MediaInfo.isMedia(e.name)) Document.FLAG_SUPPORTS_THUMBNAIL else 0
        newRow().add(Document.COLUMN_DOCUMENT_ID, CloudManager.docId(remote, e.path)).add(Document.COLUMN_DISPLAY_NAME, name)
            .add(Document.COLUMN_MIME_TYPE, if (e.isDir) Document.MIME_TYPE_DIR else MediaInfo.mimeType(e.name))
            .add(Document.COLUMN_SIZE, if (e.isDir) null else e.size).add(Document.COLUMN_LAST_MODIFIED, (e.mtime * 1000).toLong()).add(Document.COLUMN_FLAGS, flags)
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor = io {
        val remote = CloudManager.remote(documentId); val path = CloudManager.path(documentId)
        val account = clouds.account(remote) ?: throw FileNotFoundException("Account non collegato")
        cursor(projection).apply {
            if (path.isEmpty()) add(remote, Rclone.Entry("", "", 0, 0.0, true), account.label)
            else add(remote, clouds.rclone.stat(remote, path) ?: throw FileNotFoundException(path))
        }
    }

    override fun queryChildDocuments(parentDocumentId: String, projection: Array<out String>?, sortOrder: String?): Cursor = io {
        val remote = CloudManager.remote(parentDocumentId)
        cursor(projection).apply { clouds.rclone.list(remote, CloudManager.path(parentDocumentId)).forEach { add(remote, it) } }
    }

    override fun isChildDocument(parentDocumentId: String, documentId: String): Boolean {
        val parent = CloudManager.path(parentDocumentId)
        if (CloudManager.remote(parentDocumentId) != CloudManager.remote(documentId)) return false
        val path = CloudManager.path(documentId)
        // «..» non deve far uscire dalla cartella concessa a un'altra app
        return ".." !in path.split("/") && (parent.isEmpty() || path == parent || path.startsWith("$parent/"))
    }

    override fun createDocument(parentDocumentId: String, mimeType: String, displayName: String): String = io {
        val remote = CloudManager.remote(parentDocumentId)
        val name = displayName.replace('/', '_')
        if (name == "." || name == "..") throw FileNotFoundException("Nome non valido")
        val path = listOf(CloudManager.path(parentDocumentId), name).filter { it.isNotEmpty() }.joinToString("/")
        // il file nasce con il primo salvataggio: molti servizi non accettano file vuoti
        if (mimeType == Document.MIME_TYPE_DIR) clouds.rclone.mkdir(remote, path)
        CloudManager.docId(remote, path)
    }

    override fun deleteDocument(documentId: String) = io { clouds.rclone.delete(CloudManager.remote(documentId), CloudManager.path(documentId)) }

    override fun openDocument(documentId: String, mode: String, signal: CancellationSignal?): ParcelFileDescriptor = io {
        val uri = DocumentsContract.buildDocumentUri(CloudManager.AUTHORITY, documentId)
        if (mode == "r") return clouds.openForReading(uri)
        val remote = CloudManager.remote(documentId); val path = CloudManager.path(documentId)
        val tmp = File.createTempFile("scrittura", ".tmp", File(context!!.cacheDir, "clouds").apply { mkdirs() })
        if ("t" !in mode && mode != "w") clouds.rclone.open(remote, path).use { input -> tmp.outputStream().use { input.copyTo(it) } }
        val thread = HandlerThread("cloud-write").apply { start() }
        ParcelFileDescriptor.open(tmp, ParcelFileDescriptor.parseMode(mode), Handler(thread.looper)) { error ->
            try {
                if (error == null && tmp.length() > 0) clouds.rclone.put(remote, path, tmp.length()) { out -> tmp.inputStream().use { it.copyTo(out) } }
            } catch (e: IOException) {
                (context!!.applicationContext as App).repo.say("${basename(path)}: ${e.message}")
            } finally {
                tmp.delete(); thread.quitSafely()
            }
        }
    }
}

/**
 * Tiene viva l'app mentre l'utente accede nel browser: il servizio, finito l'accesso, torna a un
 * indirizzo del telefono dove aspetta rclone, e Android congelerebbe un'app in secondo piano.
 */
class CloudLoginService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "Accesso ai cloud", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        val n = Notification.Builder(this, CHANNEL).setSmallIcon(android.R.drawable.stat_sys_download).setContentTitle("Accesso a ${intent?.getStringExtra("name") ?: "cloud"}")
            .setContentText("Completa l'accesso nel browser, poi torna qui").setContentIntent(open).build()
        startForeground(7102, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        return START_NOT_STICKY
    }

    companion object {
        private const val CHANNEL = "login"
        fun start(ctx: Context, name: String) = try {
            ctx.startForegroundService(Intent(ctx, CloudLoginService::class.java).putExtra("name", name)); Unit
        } catch (e: Exception) {
            // senza il servizio l'accesso funziona lo stesso, se il browser non resta aperto a lungo
        }
        fun stop(ctx: Context) { ctx.stopService(Intent(ctx, CloudLoginService::class.java)) }
    }
}
